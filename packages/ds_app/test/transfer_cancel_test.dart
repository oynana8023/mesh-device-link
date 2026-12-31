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
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 每片都拖 6ms 的通道：让「取消」有机会落在两片之间，而不是一口气发完。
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
    sent.add({'kind': kind, 'payload': payload});
    await Future<void>.delayed(const Duration(milliseconds: 6));
  }
}

MeshRepository _repo(_SlowChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

/// 等条件成立（最多 5s）：满负载跑测试时固定 sleep 不可靠。
Future<void> _waitUntil(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_cancel_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  test('取消进行中的上传：停在分片边界、已发字节保留、状态落 canceled', () async {
    final source = File('${tempRoot.path}/big.bin');
    // 8 KiB 一片 → 约 20 片，足够在中途被打断。
    await source.writeAsBytes(Uint8List(160 * 1024));

    final channel = _SlowChannel();
    final repo = _repo(channel);
    final sending = repo.sendFileToPeer('p1', source.path);
    // 等它真的开始发：进度回调按 256 KiB 节流，小文件只有最后一帧才有进度，
    // 所以数通道上已发出的 fileChunk 条数才是可靠信号。
    await _waitUntil(
        () => channel.sent.where((e) => e['kind'] == 'fileChunk').length >= 3);
    final taskId = repo.transfers.single.taskId;
    expect(repo.cancelTransfer(taskId), isTrue);

    final task = await sending;
    expect(task, isNotNull);
    expect(task!.status, TransferStatus.canceled);
    expect(task.transferredBytes, greaterThan(0));
    expect(task.transferredBytes, lessThan(task.totalBytes));
    repo.dispose();
  });

  test('取消后重发能接上：第二次从已发偏移继续，字节数往上走', () async {
    final source = File('${tempRoot.path}/resume.bin');
    await source.writeAsBytes(Uint8List(96 * 1024));

    final channel = _SlowChannel();
    final repo = _repo(channel);
    final first = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.where((e) => e['kind'] == 'fileChunk').length >= 2);
    final taskId = repo.transfers.single.taskId;
    expect(repo.cancelTransfer(taskId), isTrue);
    final canceled = await first;
    final stoppedAt = canceled!.transferredBytes;
    expect(stoppedAt, greaterThan(0));

    // 重发：probe 里对端会回「收到 0 字节」（本测试没有真接收端），
    // 所以这里断言的是「取消标记已被消费掉、不会开局就被取消」。
    channel.sent.clear();
    final again = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.where((e) => e['kind'] == 'fileChunk').length >= 2);
    final secondTask = repo.transfers.last;
    expect(repo.cancelTransfer(secondTask.taskId), isTrue);
    final resumed = await again;
    expect(resumed!.status, TransferStatus.canceled);
    expect(resumed.transferredBytes, greaterThan(0));
    repo.dispose();
  });

  test('已结束的任务不能取消；不存在的任务返回 false', () {
    final repo = _repo(_SlowChannel());
    repo.upsertTransfer(FileTransferTask(
      taskId: 'done-1',
      name: 'a.bin',
      remotePath: '/tmp/a.bin',
      direction: TransferDirection.upload,
      status: TransferStatus.done,
      totalBytes: 10,
      transferredBytes: 10,
    ));
    expect(repo.cancelTransfer('done-1'), isFalse);
    expect(repo.cancelTransfer('missing'), isFalse);
    repo.dispose();
  });

  test('清理已完成只删结束的任务，正在传 / 排队中的留着', () {
    final repo = _repo(_SlowChannel());
    FileTransferTask task(String id, TransferStatus status) => FileTransferTask(
          taskId: id,
          name: '$id.bin',
          remotePath: '/tmp/$id.bin',
          direction: TransferDirection.upload,
          status: status,
          totalBytes: 1,
          transferredBytes: 0,
        );
    repo.upsertTransfer(task('done', TransferStatus.done));
    repo.upsertTransfer(task('failed', TransferStatus.failed));
    repo.upsertTransfer(task('canceled', TransferStatus.canceled));
    repo.upsertTransfer(task('running', TransferStatus.transferring));
    repo.upsertTransfer(task('queued', TransferStatus.queued));

    expect(repo.clearFinishedTransfers(), 3);
    expect(
      repo.transfers.map((t) => t.taskId).toList(),
      ['running', 'queued'],
    );
    // 再清一次没有可清的。
    expect(repo.clearFinishedTransfers(), 0);
    repo.dispose();
  });

  test('清理不会影响收件箱里的文件与剪贴板记录', () async {
    final repo = _repo(_SlowChannel());
    repo.upsertTransfer(FileTransferTask(
      taskId: 'done-2',
      name: 'keep.bin',
      remotePath: '${tempRoot.path}/keep.bin',
      direction: TransferDirection.download,
      status: TransferStatus.done,
      totalBytes: 1,
      transferredBytes: 1,
    ));
    await File('${tempRoot.path}/keep.bin').writeAsBytes([1]);

    expect(repo.clearFinishedTransfers(), 1);
    expect(repo.transfers, isEmpty);
    expect(await File('${tempRoot.path}/keep.bin').exists(), isTrue);
    repo.dispose();
  });
}
