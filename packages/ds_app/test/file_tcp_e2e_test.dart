import 'dart:io';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 双向桥接通道：把两台「仓库」当成两个真实节点，信令在这一层互相投递。
///
/// [localId] 是本节点身份——信令里的 `from` 必须是发送方自己，不能拿目标 ID 顶替。
class _BridgeChannel extends ControlChannel {
  _BridgeChannel(this.localId);

  /// 本节点身份：投给对端时，`from` 就是它。
  final String localId;

  /// 对端仓库：本节点发出的每一条信令都投到它对应的处理入口。
  MeshRepository? peer;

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
    final map =
        payload is Map ? payload.cast<String, dynamic>() : <String, dynamic>{};
    sent.add({'peerId': peerId, 'kind': kind, 'payload': map});
    final target = peer;
    switch (kind) {
      case MeshMessageKind.fileProbe:
        await target?.handleFileProbe(localId, map);
      case MeshMessageKind.fileProgress:
        target?.handleFileProgress(localId, map);
      case MeshMessageKind.fileChunk:
        await target?.handleInboundFileChunk(localId, map);
    }
  }
}

PeerDevice _peer(String id, {String? address}) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      address: address,
      online: true,
      permissions:
          PermissionSet.from([Permission.viewTelemetry, Permission.fileCopy]),
      channel: ChannelMode.lan,
    );

PeerSession _session(String id, {String? address}) => PeerSession(
      device: _peer(id, address: address),
      status: ConnectionStatus.connected,
    );

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_tcp_e2e');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  test('TCP 直连：64 KiB 分片走独立链路，文件一字不差落到对端收件箱', () async {
    final inbox = Directory('${tempRoot.path}/inboxB');

    // 接收端 B：文件监听绑随机端口（真机是 37024），收件箱在临时目录。
    final bChannel = _BridgeChannel('b');
    final b = MeshRepository(
      localDeviceId: 'b',
      channel: bChannel,
      fileServerBinder: (_) =>
          ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    );
    b.configureTransferInbox(inbox.path);
    b.upsertPeer(_session('a'));

    // 发送端 A：探测直接投给 B，B 的回执经同一条桥回到 A。
    late MeshRepository a;
    final aChannel = _BridgeChannel('a');
    a = MeshRepository(localDeviceId: 'a', channel: aChannel);
    aChannel.peer = b;
    bChannel.peer = a;
    a.upsertPeer(_session('b', address: '127.0.0.1:37024'));

    // 600 KiB：跨 9 个 64 KiB 分片，能验证分片边界与末片处理。
    final payload =
        List<int>.generate(600 * 1024 + 7, (i) => (i * 17 + 3) & 0xFF);
    final source = File('${tempRoot.path}/big.bin');
    await source.writeAsBytes(payload);

    final task = await a
        .sendFileToPeer('b', source.path)
        .timeout(const Duration(seconds: 30));

    // ignore: avoid_print
    expect(task, isNotNull);
    expect(task!.status, TransferStatus.done, reason: '对端确认收齐才算完成');
    expect(task.totalBytes, payload.length);
    expect(task.transferredBytes, payload.length);

    // ignore: avoid_print
    // ignore: avoid_print
    final arrived = File('${inbox.path}/big.bin');
    expect(await arrived.exists(), isTrue);
    expect(await File('${inbox.path}/big.bin.part').exists(), isFalse);
    expect(await arrived.readAsBytes(), payload);

    // 走的确实是 TCP：信令通道里没有 base64 分片帧。
    expect(
      aChannel.sent.where((m) => m['kind'] == MeshMessageKind.fileChunk),
      isEmpty,
    );

    a.dispose();
    b.dispose();
  });

  test('对端没起文件监听：回落信令 base64 分片，照样传到', () async {
    final inbox = Directory('${tempRoot.path}/inboxC');

    // B 监听起不来 → 探测回执里没有 tcpPort，A 只能走信令分片。
    final bChannel = _BridgeChannel('b');
    final b = MeshRepository(
      localDeviceId: 'b',
      channel: bChannel,
      fileServerBinder: (_) => throw const SocketException('监听被对端策略拒绝'),
    );
    b.configureTransferInbox(inbox.path);
    b.upsertPeer(_session('a'));

    late MeshRepository a;
    final aChannel = _BridgeChannel('a');
    a = MeshRepository(localDeviceId: 'a', channel: aChannel);
    aChannel.peer = b;
    bChannel.peer = a;
    a.upsertPeer(_session('b', address: '127.0.0.1:37024'));

    final payload = List<int>.generate(20 * 1024, (i) => (i * 5 + 1) & 0xFF);
    final source = File('${tempRoot.path}/small.bin');
    await source.writeAsBytes(payload);

    final task = await a.sendFileToPeer('b', source.path);
    expect(task!.status, TransferStatus.done);
    // 信令通道确实被用上（每片 base64）。
    expect(
      aChannel.sent.where((m) => m['kind'] == MeshMessageKind.fileChunk),
      isNotEmpty,
    );

    final arrived = File('${inbox.path}/small.bin');
    expect(await arrived.exists(), isTrue);
    expect(await arrived.readAsBytes(), payload);

    a.dispose();
    b.dispose();
  });
}
