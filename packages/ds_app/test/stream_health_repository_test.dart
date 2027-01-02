import 'dart:async';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

class _StubControlChannel extends ControlChannel {
  _StubControlChannel(this.reply);

  final CommandReceipt Function() reply;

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
      reply();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

class _StubStreamChannel implements StreamChannel {
  final StreamController<StreamFramePacket> _packets =
      StreamController<StreamFramePacket>.broadcast();
  bool closed = false;

  @override
  bool get isOpen => !closed;

  @override
  Stream<Uint8List> get inbound => _packets.stream.map((p) => p.payload);

  @override
  Stream<StreamFramePacket> get inboundPackets => _packets.stream;

  void emit(Uint8List frame, {int? seq}) => _packets.add(
        StreamFramePacket(payload: frame, seq: seq),
      );

  @override
  Future<void> open() async {}

  @override
  Future<void> send(Uint8List frame) async {}

  @override
  Future<void> close() async {
    closed = true;
    await _packets.close();
  }
}

Future<MeshRepository> _activeSinkRepo() async {
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: _StubControlChannel(() => CommandReceipt.ok()),
  );
  repo.upsertPeer(
      PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
  await repo.startPeripheral(
    role: PeripheralRole.speaker,
    direction: PeripheralStreamDirection.sink,
    peerId: 'p1',
  );
  return repo;
}

void main() {
  test('没有会话时健康判定为 null（界面不显示任何提示）', () {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.streamHealthOf('p1', PeripheralRole.speaker), isNull);
    repo.dispose();
  });

  test('刚激活还没来帧：宽限期内是「等首帧」', () async {
    final repo = await _activeSinkRepo();
    final health = repo.streamHealthOf('p1', PeripheralRole.speaker);
    expect(health, isNotNull);
    expect(health!.state, StreamHealthState.waitingFirstFrame);
    repo.dispose();
  });

  test('首帧到达后转为「在流」，静默时长回落到帧间隔量级', () async {
    final repo = await _activeSinkRepo();
    final channel = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, channel);

    channel.emit(Uint8List.fromList(List<int>.filled(640, 1)), seq: 1);
    await Future<void>.delayed(Duration.zero);

    final health = repo.streamHealthOf('p1', PeripheralRole.speaker)!;
    expect(health.state, StreamHealthState.flowing);
    expect(health.silentMs, lessThan(streamSilenceThresholdMs));
    repo.dispose();
  });

  test('会话停掉后判定回到 null，不留「一直沉默」的假告警', () async {
    final repo = await _activeSinkRepo();
    await repo.stopPeripheral();
    expect(repo.streamHealthOf('p1', PeripheralRole.speaker), isNull);
    repo.dispose();
  });

  test('诊断运行时该段带出静默时长与帧率', () async {
    final repo = await _activeSinkRepo();
    final channel = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, channel);
    channel.emit(Uint8List.fromList(List<int>.filled(320, 2)), seq: 1);
    await Future<void>.delayed(Duration.zero);

    final snapshot = await DiagnosticCollector(repo).collect();
    expect(snapshot.streamRuntime, hasLength(1));
    final line = snapshot.streamRuntime.single;
    expect(line['silentMs'], isA<int>());
    expect(line['fps'], isA<double>());
    repo.dispose();
  });

  test('dispose 后心跳定时器不再跑（无挂起计时器）', () async {
    final repo = await _activeSinkRepo();
    repo.dispose();
    // 若心跳未取消，测试框架会在收尾时报 pending timer。
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });
}
