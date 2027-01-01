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

class _StubChannel extends ControlChannel {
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
  }
}

/// 每片拖 6ms：让「对端叫停」一定落在分片循环中途，而不是文件已经发完。
class _SlowChannel extends _StubChannel {
  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    await super.sendTo(peerId, kind, payload);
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

Future<void> _waitUntil(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_write_fail_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  test('接收端写不进去：任务如实报失败、回发 writeFailed、后续分片不再重建会话', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);
    final inbox = Directory('${tempRoot.path}/inbox');
    await inbox.create(recursive: true);
    repo.configureTransferInbox(inbox.path);

    // 把 `.part` 的位置占成一个目录：打开写句柄必然失败，等价于磁盘满 / 权限不足。
    await Directory('${inbox.path}/blocked.bin.part').create();

    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dl-x',
      'name': 'blocked.bin',
      'totalBytes': 8,
      'data': _frame(
          taskId: 'dl-x',
          offset: 0,
          total: 8,
          payload: [1, 2, 3, 4],
          first: true),
    });

    final task = repo.transfers.firstWhere((t) => t.taskId == 'dl-x');
    expect(task.status, TransferStatus.failed);
    expect(task.error, isNotNull);
    expect(task.error, isNotEmpty);

    final cancelFrame = channel.sent.firstWhere(
        (e) => e['kind'] == MeshMessageKind.fileCancel,
        orElse: () => <String, dynamic>{});
    expect(cancelFrame, isNotEmpty);
    expect(cancelFrame['peerId'], 'p1');
    final payload = (cancelFrame['payload'] as Map).cast<String, Object?>();
    expect(payload['taskId'], 'dl-x');
    expect(payload['reason'], 'writeFailed');
    // 归类码随帧一起发：对端据此显示同一句原因。
    expect(payload['detail'], isA<String>());

    // 再来一片：不能被当成新会话重试，也不能抛未处理异常。
    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dl-x',
      'name': 'blocked.bin',
      'totalBytes': 8,
      'data': _frame(
          taskId: 'dl-x',
          offset: 4,
          total: 8,
          payload: [5, 6, 7, 8],
          last: true),
    });
    expect(repo.transfers.length, 1);
    expect(repo.transfers.single.status, TransferStatus.failed);
    repo.dispose();
  });

  test('收件目录没有写权限（EACCES）：报「没权限」并回传 noPermission', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);
    final inbox = Directory('${tempRoot.path}/inbox-ro');
    await inbox.create(recursive: true);
    repo.configureTransferInbox(inbox.path);
    // 去掉写权限：容器里若以 root 运行，权限位不起作用，这时跳过断言不硬判。
    await Process.run('chmod', ['500', inbox.path]);
    final probe = File('${inbox.path}/probe.tmp');
    var writable = true;
    try {
      await probe.writeAsBytes([1]);
      writable = true;
    } on FileSystemException {
      writable = false;
    }
    if (!writable) {
      await repo.handleInboundFileChunk('p1', {
        'taskId': 'dl-ro',
        'name': 'ro.bin',
        'totalBytes': 8,
        'data': _frame(
            taskId: 'dl-ro',
            offset: 0,
            total: 8,
            payload: [1, 2, 3, 4],
            first: true),
      });
      final task = repo.transfers.firstWhere((t) => t.taskId == 'dl-ro');
      expect(task.status, TransferStatus.failed);
      expect(task.error, contains('写入权限'));
      final cancelFrame = channel.sent.firstWhere(
          (e) => e['kind'] == MeshMessageKind.fileCancel,
          orElse: () => <String, dynamic>{});
      expect((cancelFrame['payload'] as Map)['detail'], 'noPermission');
    }
    await Process.run('chmod', ['700', inbox.path]);
    repo.dispose();
  });

  test('发送端收到 writeFailed：本机任务报失败并说明原因，而不是「已取消」', () async {
    final channel = _SlowChannel();
    final repo = _repo(channel);

    final source = File('${tempRoot.path}/src.bin');
    await source.writeAsBytes(
        Uint8List.fromList(List<int>.generate(160 * 1024, (i) => i % 251)));

    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.any((e) => e['kind'] == MeshMessageKind.fileProbe));
    final taskId = (channel.sent.first['payload'] as Map)['taskId'] as String;

    // 假对端：offset 0 都没收到，却先说「我写不进去」。
    repo.handleFileProgress('p1', {'taskId': taskId, 'receivedBytes': 0});
    await _waitUntil(
        () => repo.transfers.single.status == TransferStatus.transferring);
    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileCancel,
      'payload': {'taskId': taskId, 'reason': 'writeFailed'},
    });

    final done = await sending;
    expect(done, isNotNull);
    expect(done!.status, TransferStatus.failed);
    expect(done.error, contains('对端写入失败'));
    repo.dispose();
  });

  test('普通取消（没有 reason）仍然落 canceled，不误报失败', () async {
    final channel = _SlowChannel();
    final repo = _repo(channel);

    final source = File('${tempRoot.path}/src2.bin');
    await source.writeAsBytes(
        Uint8List.fromList(List<int>.generate(160 * 1024, (i) => i % 173)));

    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.any((e) => e['kind'] == MeshMessageKind.fileProbe));
    final taskId = (channel.sent.first['payload'] as Map)['taskId'] as String;

    repo.handleFileProgress('p1', {'taskId': taskId, 'receivedBytes': 0});
    await _waitUntil(
        () => repo.transfers.single.status == TransferStatus.transferring);
    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileCancel,
      'payload': {'taskId': taskId},
    });

    final done = await sending;
    expect(done!.status, TransferStatus.canceled);
    expect(done.error, isNull);
    repo.dispose();
  });
}
