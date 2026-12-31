import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: PermissionSet.from(
          <Permission>[Permission.viewTelemetry, Permission.fileCopy]),
      channel: ChannelMode.lan,
    );

/// 每片拖 6ms 的通道：让「对端叫停」有机会落在两片之间。
class _SlowChannel extends ControlChannel {
  final List<Map<String, dynamic>> sent = [];

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'peerId': peerId, 'kind': kind, 'payload': payload});
    await Future<void>.delayed(const Duration(milliseconds: 6));
  }
}

MeshRepository _repo(ControlChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

Future<void> _waitUntil(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

String _frame({
  required String taskId,
  required int offset,
  required int total,
  required List<int> payload,
  bool first = false,
  bool last = false,
}) =>
    base64Encode(encodeFileChunk(
      taskId: taskId,
      offset: offset,
      totalSize: total,
      first: first,
      last: last,
      payload: Uint8List.fromList(payload),
    ));

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_dl_cancel_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  test('下载中取消：本地落 canceled、回发 fileCancel、晚到的分片不复活任务', () async {
    final channel = _SlowChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox');

    const total = 64;
    final firstHalf = List<int>.generate(32, (i) => i);
    final secondHalf = List<int>.generate(32, (i) => i + 32);

    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dl-1',
      'name': 'movie.bin',
      'totalBytes': total,
      'data': _frame(
          taskId: 'dl-1',
          offset: 0,
          total: total,
          payload: firstHalf,
          first: true),
    });

    final task = repo.transfers.firstWhere((t) => t.taskId == 'dl-1');
    expect(task.direction, TransferDirection.download);
    expect(task.status, TransferStatus.transferring);
    expect(task.transferredBytes, 32);

    expect(repo.cancelTransfer('dl-1'), isTrue);
    final canceled = repo.transfers.firstWhere((t) => t.taskId == 'dl-1');
    expect(canceled.status, TransferStatus.canceled);
    // 已收字节保留：.part 仍在那儿，重发就能续传。
    expect(canceled.transferredBytes, 32);

    final cancelFrame = channel.sent.firstWhere(
        (e) => e['kind'] == MeshMessageKind.fileCancel,
        orElse: () => <String, dynamic>{});
    expect(cancelFrame, isNotEmpty);
    expect(cancelFrame['peerId'], 'p1');
    expect((cancelFrame['payload'] as Map)['taskId'], 'dl-1');

    // 对端可能还在路上：再来一片，任务不能被拉回 transferring。
    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dl-1',
      'name': 'movie.bin',
      'totalBytes': total,
      'data': _frame(
          taskId: 'dl-1',
          offset: 32,
          total: total,
          payload: secondHalf,
          last: true),
    });
    final still = repo.transfers.firstWhere((t) => t.taskId == 'dl-1');
    expect(still.status, TransferStatus.canceled);
    expect(still.transferredBytes, 32);
    expect(File('${tempRoot.path}/inbox/movie.bin').existsSync(), isFalse);
    expect(File('${tempRoot.path}/inbox/movie.bin.part').existsSync(), isTrue);
    repo.dispose();
  });

  test('对端叫停（发送侧）：收到 fileCancel 后在分片边界停手，任务落 canceled', () async {
    final source = File('${tempRoot.path}/big.bin');
    await source.writeAsBytes(Uint8List(160 * 1024));

    final channel = _SlowChannel();
    final repo = _repo(channel);
    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.where((e) => e['kind'] == 'fileChunk').length >= 3);
    final taskId = repo.transfers.single.taskId;

    // 模拟接收端发来 fileCancel（真实链路走收件箱同一入口）。
    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileCancel,
      'payload': {'taskId': taskId},
    });

    final done = await sending;
    expect(done, isNotNull);
    expect(done!.status, TransferStatus.canceled);
    expect(done.transferredBytes, greaterThan(0));
    expect(done.transferredBytes, lessThan(done.totalBytes));
    repo.dispose();
  });

  test('已结束的下载不能取消', () async {
    final channel = _SlowChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox2');

    final payload = List<int>.generate(8, (i) => i);
    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dl-done',
      'name': 'ok.bin',
      'totalBytes': 8,
      'data': _frame(
          taskId: 'dl-done',
          offset: 0,
          total: 8,
          payload: payload,
          first: true,
          last: true),
    });
    expect(repo.transfers.single.status, TransferStatus.done);
    expect(repo.cancelTransfer('dl-done'), isFalse);
    repo.dispose();
  });

  test('取消一条不存在的任务返回 false，不抛异常', () {
    final repo = _repo(_SlowChannel());
    expect(repo.cancelTransfer('查无此任务'), isFalse);
    repo.dispose();
  });
}
