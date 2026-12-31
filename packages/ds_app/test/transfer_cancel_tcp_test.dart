import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id, {String address = '127.0.0.1:37022'}) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.from(
          <Permission>[Permission.viewTelemetry, Permission.fileCopy]),
      channel: ChannelMode.lan,
      address: address,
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

Future<void> _waitUntil(bool Function() ready,
    {Duration limit = const Duration(seconds: 8)}) async {
  final deadline = DateTime.now().add(limit);
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempRoot;
  late ServerSocket server;
  final accepted = <Socket>[];

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_tcp_cancel_test');
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    // 只接受连接、不读数据：让发送端把 socket 缓冲区灌满后阻塞在写上，
    // 这正是「3 GB 传到一半想取消」时真实发生的状态。
    server.listen((socket) {
      accepted.add(socket);
    });
  });

  tearDown(() async {
    for (final socket in accepted) {
      socket.destroy();
    }
    accepted.clear();
    await server.close();
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  test('直连 TCP 上传中途取消：立刻断链、任务落 canceled 而不是 failed', () async {
    final channel = _StubChannel();
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      status: ConnectionStatus.connected,
    ));

    final source = File('${tempRoot.path}/huge.bin');
    await source.writeAsBytes(Uint8List(8 * 1024 * 1024));

    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => channel.sent.any((e) => e['kind'] == MeshMessageKind.fileProbe));
    final taskId = (channel.sent.first['payload'] as Map)['taskId'] as String;

    // 假对端：我这里啥也没收到，但文件端口开着，可以直连过来。
    repo.handleFileProgress('p1', {
      'taskId': taskId,
      'receivedBytes': 0,
      'tcpPort': server.port,
    });

    await _waitUntil(
        () => repo.transfers.single.carrier == TransferCarrier.directTcp);
    // 给发送端一点时间把缓冲区灌满并阻塞在 socket 写上。
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final startedAt = DateTime.now();
    expect(repo.cancelTransfer(taskId), isTrue);
    final done = await sending;
    final elapsed = DateTime.now().difference(startedAt);

    expect(done, isNotNull);
    expect(done!.status, TransferStatus.canceled);
    expect(done.error, isNull, reason: '取消不是故障，不该带错误文案');
    expect(elapsed.inMilliseconds, lessThan(2000), reason: '取消要立刻生效，不能等当前帧写完');
    repo.dispose();
  });
}
