import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// AAC 链路在 Dart 侧的落点：能力声明、协商选档、编码调用、审计去重。
///
/// 真正的编解码在原生（Windows Media Foundation / Android MediaCodec），
/// 这里只验证「Dart 有没有把该调的方法按正确参数调对、失败有没有留痕」。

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
  final List<Uint8List> sent = <Uint8List>[];

  @override
  bool get isOpen => true;

  @override
  Stream<Uint8List> get inbound => const Stream<Uint8List>.empty();

  @override
  Stream<StreamFramePacket> get inboundPackets =>
      const Stream<StreamFramePacket>.empty();

  @override
  Future<void> open() async {}

  @override
  Future<void> send(Uint8List frame) async {
    sent.add(frame);
  }

  @override
  Future<void> close() async {}
}

/// 按方法名回不同载荷的平台桥桩，同时记录每次调用与参数。
class _ScriptedMessenger implements BinaryMessenger {
  _ScriptedMessenger(this.responder);

  final Object? Function(MethodCall call) responder;
  final List<MethodCall> calls = <MethodCall>[];

  List<MethodCall> callsTo(String method) =>
      calls.where((c) => c.method == method).toList();

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call);
    try {
      return const StandardMethodCodec().encodeSuccessEnvelope(responder(call));
    } catch (error) {
      return const StandardMethodCodec()
          .encodeErrorEnvelope(code: 'stub', message: 'stub error');
    }
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}

MeshRepository _repoWith(_ScriptedMessenger messenger) {
  final bridge = MethodChannel(
    'com.devicemesh/control',
    const StandardMethodCodec(),
    messenger,
  );
  const capability = DeviceCapability(
    supportedAudioEncodings: [
      AudioEncoding.pcm16,
      AudioEncoding.imaAdpcm,
      AudioEncoding.aac,
    ],
  );
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: _StubControlChannel(),
    capability: capability,
    platformBridge: bridge,
  );
  repo.upsertPeer(
    PeerSession(
      device: _peer('p1'),
      capability: const DeviceCapability(
        supportedAudioEncodings: [
          AudioEncoding.pcm16,
          AudioEncoding.imaAdpcm,
          AudioEncoding.aac,
        ],
      ),
      status: ConnectionStatus.connected,
    ),
  );
  return repo;
}

void main() {
  group('原生 AAC 能力探测', () {
    test('能编能解才算可用，单边能力不声明 AAC', () {
      const both = AudioCodecSupport(encodeAac: true, decodeAac: true);
      expect(both.usable, true);
      expect(both.encodableAudioEncodings, contains(AudioEncoding.aac));

      const encodeOnly = AudioCodecSupport(encodeAac: true);
      expect(encodeOnly.usable, false);
      expect(
        encodeOnly.encodableAudioEncodings,
        isNot(contains(AudioEncoding.aac)),
      );

      const decodeOnly = AudioCodecSupport(decodeAac: true);
      expect(
        decodeOnly.decodableAudioEncodings,
        isNot(contains(AudioEncoding.aac)),
      );

      expect(AudioCodecSupport.none.encodableAudioEncodings,
          baselineAudioEncodings);
    });

    test('回执解析：缺字段 / 非 Map 一律按不支持处理', () {
      expect(AudioCodecSupport.fromMap(null).encodeAac, false);
      expect(AudioCodecSupport.fromMap('junk').decodeAac, false);
      final parsed = AudioCodecSupport.fromMap({
        'encodeAac': true,
        'decodeAac': true,
        'detail': 'MF 可用',
      });
      expect(parsed.usable, true);
      expect(parsed.detail, 'MF 可用');
    });

    test('侧车没实现该方法时回落 none，不误声明', () async {
      final messenger = _ScriptedMessenger((_) => null);
      final channel = MethodChannel(
        'com.devicemesh/control',
        const StandardMethodCodec(),
        messenger,
      );
      final support = await probeAudioCodecSupport(channel);
      expect(support.usable, false);
      expect(messenger.callsTo('audioAacSupport'), hasLength(1));
    });

    test('通道缺失时直接 none，不抛异常', () async {
      expect((await probeAudioCodecSupport(null)).usable, false);
    });
  });

  group('协商选档', () {
    test('两端都声明 AAC 时协商出 aac（优先于 ADPCM / PCM）', () async {
      final repo = _repoWith(_ScriptedMessenger((_) => null));
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      expect(repo.peripheralSession?.spec?.encoding, AudioEncoding.aac);
      repo.dispose();
    });

    test('只有一端声明 AAC 时不选 aac，改为共同支持的 ADPCM', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
        capability: const DeviceCapability(
          supportedAudioEncodings: [
            AudioEncoding.pcm16,
            AudioEncoding.imaAdpcm,
            AudioEncoding.aac,
          ],
        ),
      );
      repo.upsertPeer(
        PeerSession(
          device: _peer('p1'),
          capability: const DeviceCapability(
            supportedAudioEncodings: [
              AudioEncoding.pcm16,
              AudioEncoding.imaAdpcm,
            ],
          ),
          status: ConnectionStatus.connected,
        ),
      );
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      expect(repo.peripheralSession?.spec?.encoding, AudioEncoding.imaAdpcm);
      repo.dispose();
    });
  });

  group('上行编码', () {
    test('AAC 会话把 PCM 交给原生编码，拿到 ADTS 才发', () async {
      final adts =
          Uint8List.fromList(<int>[0xFF, 0xF1, 0x50, 0x80, 0x01, 0x7F, 0xFC]);
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'audioAacEncode') return adts;
        return null;
      });
      final repo = _repoWith(messenger);
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      final channel = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.microphone, channel);

      repo.handleNativeAudioFrame(Uint8List(4096));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final encodeCalls = messenger.callsTo('audioAacEncode');
      expect(encodeCalls, hasLength(1));
      final args =
          (encodeCalls.single.arguments as Map).cast<Object?, Object?>();
      expect(args['sampleRate'], 44100);
      expect(args['channels'], 1);
      expect(args['bitrate'], 64000);
      expect(channel.sent.single, adts);
      repo.dispose();
    });

    test('码率按声道与采样率换算：立体声 128k、低采样率减半', () {
      final repo = _repoWith(_ScriptedMessenger((_) => null));
      expect(repo.aacBitrateFor(const AudioStreamSpec()), 64000);
      expect(repo.aacBitrateFor(const AudioStreamSpec(channels: 2)), 128000);
      expect(
        repo.aacBitrateFor(
            const AudioStreamSpec(sampleRate: 16000, channels: 2)),
        64000,
      );
      repo.dispose();
    });

    test('编码器返回空（还没凑满一帧）时不发空帧', () async {
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'audioAacEncode') return Uint8List(0);
        return null;
      });
      final repo = _repoWith(messenger);
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      final channel = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.microphone, channel);

      repo.handleNativeAudioFrame(Uint8List(512));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(messenger.callsTo('audioAacEncode'), hasLength(1));
      expect(channel.sent, isEmpty);
      repo.dispose();
    });

    test('编码失败只留一条审计，不按帧刷屏', () async {
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'audioAacEncode') throw StateError('MFT 挂了');
        return null;
      });
      final repo = _repoWith(messenger);
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      repo.attachStreamChannel(
        'p1',
        PeripheralRole.microphone,
        _StubStreamChannel(),
      );

      repo.handleNativeAudioFrame(Uint8List(256));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      repo.handleNativeAudioFrame(Uint8List(256));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final failed = repo.audits.where((a) => a.action == 'audioAacEncode');
      expect(failed, hasLength(1));
      expect(failed.single.result, AuditResult.failed);
      repo.dispose();
    });

    test('ADPCM 会话不碰原生编码器（仍在 Dart 里压）', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
        capability: const DeviceCapability(
          supportedAudioEncodings: [
            AudioEncoding.pcm16,
            AudioEncoding.imaAdpcm,
          ],
        ),
      );
      final messenger = _ScriptedMessenger((_) => null);
      repo.upsertPeer(
        PeerSession(
          device: _peer('p1'),
          capability: const DeviceCapability(
            supportedAudioEncodings: [
              AudioEncoding.pcm16,
              AudioEncoding.imaAdpcm,
            ],
          ),
          status: ConnectionStatus.connected,
        ),
      );
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      final channel = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.microphone, channel);
      repo.handleNativeAudioFrame(Uint8List(1024));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(messenger.callsTo('audioAacEncode'), isEmpty);
      expect(channel.sent, isNotEmpty);
      repo.dispose();
    });
  });

  group('Dart 侧不假装能解 AAC', () {
    test('decodeSinkAudio 对 AAC 原样返回，交给原生解码', () {
      final repo = _repoWith(_ScriptedMessenger((_) => null));
      final payload = Uint8List.fromList(<int>[0xFF, 0xF1, 0x50, 0x80]);
      final spec = const AudioStreamSpec(encoding: AudioEncoding.aac);
      final (pcm, nativeSpec) =
          repo.decodeSinkAudio(spec, spec.toJson(), payload);
      expect(pcm, payload);
      expect(nativeSpec?['encoding'], 'aac');
      repo.dispose();
    });

    test('会话停止时复位原生编解码器，不留残帧', () async {
      final messenger = _ScriptedMessenger((_) => null);
      final repo = _repoWith(messenger);
      await repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        spec: const AudioStreamSpec(),
        peerId: 'p1',
      );
      await repo.stopPeripheral();
      expect(messenger.callsTo('audioAacEncodeReset'), isNotEmpty);
      expect(messenger.callsTo('audioAacDecodeReset'), isNotEmpty);
      repo.dispose();
    });
  });
}
