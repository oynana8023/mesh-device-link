import 'dart:async';
import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回放时钟对齐在仓库层的接线：迟到太多的帧不该再进原生播放队列。
///
/// 只验证「丢 / 不丢」与计数，不验证听感——听感要真机。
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
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

class _StubStreamChannel implements StreamChannel {
  final _packets = StreamController<StreamFramePacket>.broadcast();

  @override
  bool get isOpen => true;

  @override
  Stream<Uint8List> get inbound => _packets.stream.map((p) => p.payload);

  @override
  Stream<StreamFramePacket> get inboundPackets => _packets.stream;

  void emit(Uint8List frame, {int? seq, int? timestampMs}) => _packets.add(
        StreamFramePacket(payload: frame, seq: seq, timestampMs: timestampMs),
      );

  @override
  Future<void> open() async {}

  @override
  Future<void> send(Uint8List frame) async {}

  @override
  Future<void> close() async {}
}

class _CountingMessenger implements BinaryMessenger {
  final List<MethodCall> calls = <MethodCall>[];

  int callsTo(String method) => calls.where((c) => c.method == method).length;

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    callback?.call(data);
  }

  @override
  Future<ByteData?> send(String channel, ByteData? message) async {
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call);
    return const StandardMethodCodec().encodeSuccessEnvelope(true);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}

Future<(MeshRepository, _StubStreamChannel, _CountingMessenger)>
    _openSink() async {
  final messenger = _CountingMessenger();
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: _StubControlChannel(),
    platformBridge: MethodChannel(
        'devicemesh/audio-clock', const StandardMethodCodec(), messenger),
  );
  repo.upsertPeer(
    PeerSession(device: _peer('p1'), status: ConnectionStatus.connected),
  );
  await repo.startPeripheral(
    role: PeripheralRole.speaker,
    direction: PeripheralStreamDirection.sink,
    peerId: 'p1',
  );
  final channel = _StubStreamChannel();
  repo.attachStreamChannel('p1', PeripheralRole.speaker, channel);
  await Future<void>.delayed(Duration.zero);
  return (repo, channel, messenger);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('准时的帧照常交付给原生播放', () async {
    final (repo, channel, messenger) = await _openSink();
    repo.playbackAlignerFactory = () => PlaybackClockAligner();

    final now = DateTime.now().millisecondsSinceEpoch;
    channel.emit(Uint8List.fromList(List.filled(192, 1)),
        seq: 0, timestampMs: now - 100);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    channel.emit(Uint8List.fromList(List.filled(192, 2)),
        seq: 1, timestampMs: now - 80);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    expect(messenger.callsTo('playAudioFrame'), 2);
    expect(repo.lateAudioDropsOf('p1', PeripheralRole.speaker), 0);
    repo.dispose();
  });

  test('迟到超过上限的帧被丢掉，不进原生播放队列', () async {
    final (repo, channel, messenger) = await _openSink();
    // 收紧上限，让测试不必真的等一秒半。
    repo.playbackAlignerFactory = () => PlaybackClockAligner(maxLatenessMs: 80);

    final now = DateTime.now().millisecondsSinceEpoch;
    channel.emit(Uint8List.fromList(List.filled(192, 1)),
        seq: 0, timestampMs: now);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(messenger.callsTo('playAudioFrame'), 1);

    // 采集时间只前进 5ms，但真实过去 150ms → 迟到 145ms > 80ms。
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final late = DateTime.now().millisecondsSinceEpoch;
    channel.emit(Uint8List.fromList(List.filled(192, 2)),
        seq: 1, timestampMs: now + 5);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    expect(late, greaterThan(now));
    expect(messenger.callsTo('playAudioFrame'), 1);
    expect(repo.lateAudioDropsOf('p1', PeripheralRole.speaker), 1);
    repo.dispose();
  });

  test('缺时间戳的帧一律放行（没有依据就不猜）', () async {
    final (repo, channel, messenger) = await _openSink();
    repo.playbackAlignerFactory = () => PlaybackClockAligner(maxLatenessMs: 1);

    channel.emit(Uint8List.fromList(List.filled(192, 1)), seq: 0);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    channel.emit(Uint8List.fromList(List.filled(192, 2)), seq: 1);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    expect(messenger.callsTo('playAudioFrame'), 2);
    expect(repo.lateAudioDropsOf('p1', PeripheralRole.speaker), 0);
    repo.dispose();
  });

  test('会话停止后对齐器一并清掉，重连重新锚定', () async {
    final (repo, channel, messenger) = await _openSink();
    repo.playbackAlignerFactory = () => PlaybackClockAligner(maxLatenessMs: 80);

    final now = DateTime.now().millisecondsSinceEpoch;
    channel.emit(Uint8List.fromList(List.filled(192, 1)),
        seq: 0, timestampMs: now);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await repo.stopPeripheral(
      role: PeripheralRole.speaker,
      peerId: 'p1',
    );
    await Future<void>.delayed(Duration.zero);

    expect(repo.lateAudioDropsOf('p1', PeripheralRole.speaker), 0);
    expect(messenger.callsTo('playAudioFrame'), 1);
    repo.dispose();
  });

  test('链路时延取自对齐器：收到带时间戳帧后才有值，没帧时为 null', () async {
    final (repo, channel, _) = await _openSink();
    expect(repo.audioLinkLatencyMsOf('p1', PeripheralRole.speaker), isNull);

    final now = DateTime.now().millisecondsSinceEpoch;
    channel.emit(Uint8List.fromList(List.filled(192, 1)),
        seq: 0, timestampMs: now - 120);
    await Future<void>.delayed(const Duration(milliseconds: 5));

    final latency = repo.audioLinkLatencyMsOf('p1', PeripheralRole.speaker);
    expect(latency, isNotNull);
    // 采集发生在 120ms 前，估计值应落在合理范围（不要求精确等于 120）。
    expect(latency!, greaterThanOrEqualTo(100));
    expect(latency, lessThan(4000));
    repo.dispose();
  });
}
