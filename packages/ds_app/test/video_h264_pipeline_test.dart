import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// H.264 链路在 Dart 侧的落点：能力声明、按方向协商、入站解码、出站编码标签。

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
  ) async {
    sent.add({'command': command.name, ...args});
    return CommandReceipt.ok();
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'kind': kind, 'payload': payload});
  }
}

class _StubStreamChannel implements StreamChannel {
  int sentCount = 0;
  final StreamController<StreamFramePacket> _packets =
      StreamController<StreamFramePacket>.broadcast();

  @override
  bool get isOpen => true;

  @override
  Stream<Uint8List> get inbound => _packets.stream.map((p) => p.payload);

  @override
  Stream<StreamFramePacket> get inboundPackets => _packets.stream;

  void emit(Uint8List frame, {VideoEncoding? codec}) => _packets.add(
        StreamFramePacket(payload: frame, videoCodec: codec),
      );

  @override
  Future<void> open() async {}

  @override
  Future<void> send(Uint8List frame) async {
    sentCount++;
  }

  @override
  Future<void> close() async {
    await _packets.close();
  }
}

void main() {
  group('能力声明：编解两个方向分开声明', () {
    test('只声明一份列表的旧版本，解码按编码列表回落', () {
      const cap = DeviceCapability(
        supportedVideoEncodings: [VideoEncoding.mjpeg, VideoEncoding.h264],
      );
      expect(cap.decodableVideoEncodings,
          containsAll([VideoEncoding.mjpeg, VideoEncoding.h264]));
      expect(cap.supportedVideoDecodeEncodings, isEmpty);
    });

    test('显式声明解码列表时以解码列表为准', () {
      const cap = DeviceCapability(
        supportedVideoEncodings: [VideoEncoding.h264],
        supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
      );
      expect(cap.decodableVideoEncodings, [VideoEncoding.mjpeg]);
    });

    test('JSON 往返保留解码列表', () {
      const cap = DeviceCapability(
        supportedVideoEncodings: [VideoEncoding.h264, VideoEncoding.mjpeg],
        supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
      );
      final restored = DeviceCapability.fromJson(cap.toJson());
      expect(restored.supportedVideoEncodings,
          [VideoEncoding.h264, VideoEncoding.mjpeg]);
      expect(restored.supportedVideoDecodeEncodings, [VideoEncoding.mjpeg]);
    });

    test('VideoCodecSupport 把探测结果折成编码集合', () {
      const support = VideoCodecSupport(encodeH264: true);
      expect(support.encodableVideoEncodings, contains(VideoEncoding.h264));
      expect(
          support.decodableVideoEncodings, isNot(contains(VideoEncoding.h264)));

      const decoderOnly = VideoCodecSupport(decodeH264: true);
      expect(decoderOnly.encodableVideoEncodings,
          isNot(contains(VideoEncoding.h264)));
      expect(decoderOnly.decodableVideoEncodings, contains(VideoEncoding.h264));

      expect(VideoCodecSupport.none.encodableVideoEncodings,
          baselineVideoEncodings);
    });

    test('探测回执解析：缺字段 / 非 Map 一律按不支持处理', () {
      expect(VideoCodecSupport.fromMap(null).encodeH264, false);
      expect(VideoCodecSupport.fromMap('junk').decodeH264, false);
      final parsed = VideoCodecSupport.fromMap({
        'encodeH264': true,
        'decodeH264': false,
        'detail': 'ok',
      });
      expect(parsed.encodeH264, true);
      expect(parsed.decodeH264, false);
      expect(parsed.detail, 'ok');
    });
  });

  group('按方向的编码协商', () {
    test('本机能编 H.264、对端只能解 JPEG 时选 JPEG', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: channel,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg, VideoEncoding.h264],
          supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
        ),
      );
      repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        status: ConnectionStatus.connected,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg],
          supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
        ),
      ));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.source,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      expect(repo.peripheralSession?.videoSpec?.encoding, VideoEncoding.mjpeg);
      repo.dispose();
    });

    test('对端声明能解 H.264 且本机能编时选 H.264', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: channel,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg, VideoEncoding.h264],
          supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
        ),
      );
      repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        status: ConnectionStatus.connected,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg],
          supportedVideoDecodeEncodings: [
            VideoEncoding.mjpeg,
            VideoEncoding.h264,
          ],
        ),
      ));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.source,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      expect(repo.peripheralSession?.videoSpec?.encoding, VideoEncoding.h264);
      repo.dispose();
    });

    test('本机是接收方：本机能解 + 对端能编 H.264 时选 H.264', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: channel,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg, VideoEncoding.h264],
          supportedVideoDecodeEncodings: [
            VideoEncoding.mjpeg,
            VideoEncoding.h264,
          ],
        ),
      );
      repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        status: ConnectionStatus.connected,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.h264],
          supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
        ),
      ));
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      // 对端只会编 H.264（例如 Android 只有硬编），本机能解，就该走 H.264；
      // 对端不解 H.264 也不影响——这是它收，不是它发。
      expect(repo.peripheralSession?.videoSpec?.encoding, VideoEncoding.h264);
      repo.dispose();
    });

    test('本机只声明解码器时不会主动选 H.264 发出去', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: channel,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg],
          supportedVideoDecodeEncodings: [
            VideoEncoding.mjpeg,
            VideoEncoding.h264,
          ],
        ),
      );
      repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        status: ConnectionStatus.connected,
        capability: const DeviceCapability(
          supportedVideoEncodings: [VideoEncoding.mjpeg],
          supportedVideoDecodeEncodings: [VideoEncoding.mjpeg],
        ),
      ));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.source,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      expect(repo.peripheralSession?.videoSpec?.encoding, VideoEncoding.mjpeg);
      repo.dispose();
    });
  });

  group('入站 H.264 解码', () {
    test('解码成功：预览槽换成解码出的 JPEG', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
      );
      final decoded = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      repo.h264FrameDecoder = (frame) async => decoded;
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);

      stream.emit(Uint8List.fromList([9, 9, 9]), codec: VideoEncoding.h264);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
          decoded);
      expect(repo.h264DecodeDisabledFor('p1', PeripheralRole.extendedScreen),
          false);
      repo.dispose();
    });

    test('连续解码失败到阈值后停止尝试并落审计', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
      );
      var calls = 0;
      repo.h264FrameDecoder = (frame) async {
        calls++;
        return null;
      };
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);

      for (var i = 0; i < 8; i++) {
        stream.emit(Uint8List.fromList([1, 2, 3]), codec: VideoEncoding.h264);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      // 阈值 5：第 5 次失败后不再调用解码器，因此总调用数停在 5。
      expect(calls, 5);
      expect(repo.h264DecodeDisabledFor('p1', PeripheralRole.extendedScreen),
          true);
      expect(
        repo.audits.any((e) =>
            e.action == 'video:h264Decode' &&
            e.errorCode == 'decodeUnsupported'),
        true,
      );
      repo.dispose();
    });

    test('解码偶发失败不放弃：成功一次就把失败计数清零', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
      );
      var attempt = 0;
      repo.h264FrameDecoder = (frame) async {
        attempt++;
        // 前 4 次失败（未到阈值），第 5 次成功。
        return attempt >= 5 ? Uint8List.fromList([7, 7]) : null;
      };
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);

      for (var i = 0; i < 5; i++) {
        stream.emit(Uint8List.fromList([1]), codec: VideoEncoding.h264);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }

      expect(repo.h264DecodeDisabledFor('p1', PeripheralRole.extendedScreen),
          false);
      expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
          Uint8List.fromList([7, 7]));
      repo.dispose();
    });
  });

  group('出站编码标签', () {
    test('原生每帧的编码标签会改写出站通道的编码', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
      );
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.source,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final channel = BinaryStreamChannel(
        kind: StreamFrameKind.video,
        videoCodec: VideoEncoding.h264,
      );
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, channel);

      repo.handleNativeVideoFrame(
        Uint8List.fromList([1, 2, 3]),
        codec: VideoEncoding.mjpeg,
      );
      expect(channel.videoCodec, VideoEncoding.mjpeg);

      repo.handleNativeVideoFrame(
        Uint8List.fromList([4, 5, 6]),
        codec: VideoEncoding.h264,
      );
      expect(channel.videoCodec, VideoEncoding.h264);
      repo.dispose();
    });

    test('H.264 帧不覆盖自预览槽（Dart 解不了，不能花屏）', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubControlChannel(),
      );
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.source,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      repo.attachStreamChannel(
        'p1',
        PeripheralRole.extendedScreen,
        BinaryStreamChannel(kind: StreamFrameKind.video),
      );

      final jpeg = Uint8List.fromList([0xFF, 0xD8, 1, 2]);
      repo.handleNativeVideoFrame(jpeg, codec: VideoEncoding.mjpeg);
      expect(
          repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen), jpeg);

      repo.handleNativeVideoFrame(
        Uint8List.fromList([3, 3, 3]),
        codec: VideoEncoding.h264,
      );
      // 仍是上一张可解码的 JPEG，而不是被 H.264 原始码流覆盖。
      expect(
          repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen), jpeg);
      repo.dispose();
    });
  });

  group('解码失败补救：向对端求关键帧', () {
    /// 对端是本机 Windows 的对端：声明能编 H.264，且支持画质热调（关键帧请求
    /// 复用这条命令的参数，不新增协议位）。
    PeerSession _peerWithQuality() => PeerSession(
          device: _peer('p1'),
          status: ConnectionStatus.connected,
          capability: const DeviceCapability(
            supportedVideoEncodings: [VideoEncoding.h264, VideoEncoding.mjpeg],
            supportedCommands: [DeviceCommand.videoQualitySet],
          ),
        );

    test('连续失败时求关键帧，且最多求两次', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      repo.h264FrameDecoder = (frame) async => null;
      repo.upsertPeer(_peerWithQuality());
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);

      for (var i = 0; i < 8; i++) {
        stream.emit(Uint8List.fromList([1, 2, 3]), codec: VideoEncoding.h264);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);

      // 只数「只求关键帧」的那几条（画质自适应走同一命令，但不是这件事）。
      final requests = channel.sent
          .where((m) =>
              m['command'] == DeviceCommand.videoQualitySet.name &&
              m['forceKeyFrame'] == true)
          .toList();
      expect(requests.length, 2);
      for (final request in requests) {
        expect(request['forceKeyFrame'], true);
        // 只求关键帧，不顺带改画质（否则会把对端画质降到 0 帧）。
        expect(request.containsKey('quality'), false);
        expect(request.containsKey('maxFps'), false);
      }
      repo.dispose();
    });

    test('对端没声明画质命令时不发无谓的往返', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      repo.h264FrameDecoder = (frame) async => null;
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);
      for (var i = 0; i < 4; i++) {
        stream.emit(Uint8List.fromList([1]), codec: VideoEncoding.h264);
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
      // 会话启动本身会发 peripheralStart，这里只关心有没有多发画质命令。
      expect(
        channel.sent
            .where((m) => m['command'] == DeviceCommand.videoQualitySet.name),
        isEmpty,
      );
      repo.dispose();
    });

    test('解码成功后重新获得求关键帧的机会', () async {
      final channel = _StubControlChannel();
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      var attempt = 0;
      repo.h264FrameDecoder = (frame) async {
        attempt++;
        // 第 1、2 次失败（各求一次关键帧），第 3 次成功，之后又失败两次。
        return attempt == 3 ? Uint8List.fromList([0xFF, 0xD8]) : null;
      };
      repo.upsertPeer(_peerWithQuality());
      await repo.startPeripheral(
        role: PeripheralRole.extendedScreen,
        direction: PeripheralStreamDirection.sink,
        videoSpec: const VideoStreamSpec(width: 960, height: 540),
        peerId: 'p1',
      );
      final stream = _StubStreamChannel();
      repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, stream);
      for (var i = 0; i < 6; i++) {
        stream.emit(Uint8List.fromList([5]), codec: VideoEncoding.h264);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration.zero);
      final requests = channel.sent
          .where((m) =>
              m['command'] == DeviceCommand.videoQualitySet.name &&
              m['forceKeyFrame'] == true)
          .length;
      // 第一次掉帧阶段求 1 次（第 2 帧失败时）；成功一次后计数清零，
      // 第二段连续失败又能再求（上限仍是每段 2 次），所以总共 3 次。
      expect(requests, 3);
      repo.dispose();
    });
  });
}
