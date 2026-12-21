import 'dart:async';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('音频帧编解码', () {
    test('编码后解出往返一致：序号 / 时间戳 / 编码 / 载荷', () {
      const payload = [1, 2, 3, 4, 5, 6, 7, 8];
      final bytes = encodeAudioFrame(
        seq: 12345,
        timestampMs: 1700000000123,
        codec: AudioEncoding.opus,
        payload: Uint8List.fromList(payload),
      );

      final decoder = AudioFrameDecoder();
      final frames = decoder.addChunk(bytes);

      expect(frames.length, 1);
      final frame = frames.single;
      expect(frame.seq, 12345);
      expect(frame.timestampMs, 1700000000123);
      expect(frame.codec, AudioEncoding.opus);
      expect(frame.payload, Uint8List.fromList(payload));
      expect(decoder.drainedFrames, 1);
    });

    test('粘包两帧一次性到达，拆出两条完整帧', () {
      final a = encodeAudioFrame(
        seq: 1,
        timestampMs: 1000,
        codec: AudioEncoding.pcm16,
        payload: Uint8List.fromList([10, 20]),
      );
      final b = encodeAudioFrame(
        seq: 2,
        timestampMs: 2000,
        codec: AudioEncoding.pcm16,
        payload: Uint8List.fromList([30, 40, 50]),
      );
      final merged = Uint8List(a.length + b.length);
      merged.setRange(0, a.length, a);
      merged.setRange(a.length, merged.length, b);

      final frames = AudioFrameDecoder().addChunk(merged);
      expect(frames.map((f) => f.seq), [1, 2]);
      expect(frames[1].payload, Uint8List.fromList([30, 40, 50]));
    });

    test('半包分两次到达，补齐后才解出完整帧', () {
      final frame = encodeAudioFrame(
        seq: 7,
        timestampMs: 3000,
        codec: AudioEncoding.aac,
        payload: Uint8List.fromList(List.generate(40, (i) => i)),
      );
      final decoder = AudioFrameDecoder();

      final first = decoder.addChunk(Uint8List.sublistView(frame, 0, 25));
      expect(first, isEmpty);

      final second = decoder.addChunk(Uint8List.sublistView(frame, 25));
      expect(second.length, 1);
      expect(second.single.seq, 7);
      expect(second.single.payload.length, 40);
    });

    test('魔数不符字节被跳过并计数，不卡死缓冲', () {
      final decoder = AudioFrameDecoder();
      final dirty = Uint8List.fromList([0x00, 0xFF, 0x11, 0x22]);
      final frames = decoder.addChunk(dirty);
      expect(frames, isEmpty);
      expect(decoder.badMagic, greaterThan(0));
    });

    test('不兼容版本帧头被丢弃并计数，不进入帧流', () {
      final good = encodeAudioFrame(
        seq: 5,
        timestampMs: 1000,
        codec: AudioEncoding.pcm16,
        payload: Uint8List.fromList([1, 2, 3, 4]),
      );
      final bad = Uint8List.fromList(good)..[2] = 2; // 帧版本改为不兼容的 2

      final decoder = AudioFrameDecoder();
      final frames = decoder.addChunk(bad);
      expect(frames, isEmpty);
      expect(decoder.badVersion, 1);
      expect(decoder.drainedFrames, 0);
    });

    test('超长载荷判脏并计数，不进入帧流', () {
      final decoder = AudioFrameDecoder();
      final bytes = Uint8List.fromList(List<int>.filled(21, 0)
        ..[0] = 0x44
        ..[1] = 0x4D
        ..[2] = 1);
      final bd = ByteData.sublistView(bytes);
      bd.setUint32(17, maxAudioPayloadBytes + 1, Endian.big);

      final frames = decoder.addChunk(bytes);
      expect(frames, isEmpty);
      expect(decoder.oversized, 1);
    });

    test('载荷超上限时编码直接抛 ArgumentError', () {
      expect(
        () => encodeAudioFrame(
          seq: 1,
          timestampMs: 1,
          codec: AudioEncoding.pcm16,
          payload: Uint8List(maxAudioPayloadBytes + 1),
        ),
        throwsArgumentError,
      );
    });

    test('未知编码索引回落 pcm16，不抛异常', () {
      final bytes = encodeAudioFrame(
        seq: 1,
        timestampMs: 1,
        codec: AudioEncoding.opus,
        payload: Uint8List.fromList([1]),
      );
      final bd = ByteData.sublistView(bytes);
      bd.setUint8(4, 99); // 越界编码索引

      final frames = AudioFrameDecoder().addChunk(bytes);
      expect(frames.single.codec, AudioEncoding.pcm16);
    });
  });

  group('BinaryStreamChannel', () {
    test('未打开时出站静默丢弃，不抛异常', () async {
      var written = 0;
      final channel = BinaryStreamChannel(
        writer: (_) => written++,
      );
      await channel.send(Uint8List.fromList([9, 9]));
      expect(written, 0);
      expect(channel.isOpen, false);
      await channel.close();
    });

    test('出站编码成帧写入，入站拆包后载荷流出', () async {
      final received = <Uint8List>[];
      final inbound = StreamController<List<int>>();
      final written = <int>[];

      final channel = BinaryStreamChannel(
        codec: AudioEncoding.pcm16,
        inbound: inbound.stream,
        writer: (bytes) => written.addAll(bytes),
      );
      await channel.open();
      expect(channel.isOpen, true);

      channel.inbound.listen(received.add);

      // 出站：两块音频分别成帧。
      await channel.send(Uint8List.fromList([1, 2]));
      await channel.send(Uint8List.fromList([3, 4, 5]));
      expect(written, isNotEmpty);

      // 入站：把写回的字节喂回通道，应拆出对应载荷。
      inbound.add(List.of(written));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(received.length, 2);
      expect(received[0], Uint8List.fromList([1, 2]));
      expect(received[1], Uint8List.fromList([3, 4, 5]));

      await channel.close();
      await inbound.close();
    });

    test('入站帧包带出信封序号', () async {
      final inbound = StreamController<List<int>>();
      final written = <int>[];
      final packets = <StreamFramePacket>[];

      final channel = BinaryStreamChannel(
        inbound: inbound.stream,
        writer: (bytes) => written.addAll(bytes),
      );
      await channel.open();
      channel.inboundPackets.listen(packets.add);

      await channel.send(Uint8List.fromList([1, 2]));
      await channel.send(Uint8List.fromList([3, 4]));
      inbound.add(List.of(written));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(packets.length, 2);
      expect(packets[0].seq, 0);
      expect(packets[1].seq, 1);
      expect(packets[0].payload, Uint8List.fromList([1, 2]));

      await channel.close();
      await inbound.close();
    });

    test('空载荷出站直接丢弃', () async {
      var written = 0;
      final channel = BinaryStreamChannel(writer: (_) => written++);
      await channel.open();
      await channel.send(Uint8List(0));
      expect(written, 0);
      await channel.close();
    });

    test('已打开但未注入写出口时出站静默丢弃，不抛异常', () async {
      final channel = BinaryStreamChannel();
      await channel.open();
      expect(channel.isOpen, true);
      expect(() => channel.send(Uint8List.fromList([1, 2])), returnsNormally);
      await channel.close();
    });

    test('视频通道：出站包视频信封，入站拆出视频载荷', () async {
      final received = <Uint8List>[];
      final inbound = StreamController<List<int>>();
      final written = <int>[];

      final channel = BinaryStreamChannel(
        kind: StreamFrameKind.video,
        videoCodec: VideoEncoding.h265,
        inbound: inbound.stream,
        writer: (bytes) => written.addAll(bytes),
      );
      await channel.open();
      channel.inbound.listen(received.add);

      await channel.send(Uint8List.fromList([1, 2, 3]));
      expect(written, isNotEmpty);

      inbound.add(List.of(written));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(received.length, 1);
      expect(received[0], Uint8List.fromList([1, 2, 3]));

      await channel.close();
      await inbound.close();
    });

    test('视频通道关键帧回调透传到信封 flags 位', () async {
      var key = true;
      var written = <int>[];
      final channel = BinaryStreamChannel(
        kind: StreamFrameKind.video,
        videoCodec: VideoEncoding.h264,
        writer: (bytes) => written.addAll(bytes),
        keyFrame: () => key,
      );
      await channel.open();

      await channel.send(Uint8List.fromList([7]));
      expect(written[3], 0x01); // flags 偏移 3，位 0 = 关键帧

      key = false;
      written = [];
      await channel.send(Uint8List.fromList([8]));
      expect(written[3], 0x00);

      await channel.close();
    });

    test('角色映射到正确信封类型', () {
      expect(
          frameKindForRole(PeripheralRole.microphone), StreamFrameKind.audio);
      expect(frameKindForRole(PeripheralRole.speaker), StreamFrameKind.audio);
      expect(frameKindForRole(PeripheralRole.radio), StreamFrameKind.audio);
      expect(frameKindForRole(PeripheralRole.camera), StreamFrameKind.video);
      expect(frameKindForRole(PeripheralRole.extendedScreen),
          StreamFrameKind.video);
    });

    test('open 重复调用幂等，不二次订阅，仍处于打开态', () async {
      final inbound = StreamController<List<int>>();
      final channel = BinaryStreamChannel(inbound: inbound.stream);
      await channel.open();
      await channel.open();
      expect(channel.isOpen, true);
      await channel.close();
      await inbound.close();
    });

    test('attachInbound 晚到接入：打开后接入源不抛错并保持打开态', () async {
      final inbound = StreamController<List<int>>();
      final channel = BinaryStreamChannel();
      await channel.open();
      channel.inbound.listen((_) {});

      expect(() => channel.attachInbound(inbound.stream), returnsNormally);
      expect(channel.isOpen, true);

      await channel.close();
      await inbound.close();
    });

    test('关闭后出站静默丢弃，不再写出口', () async {
      var written = 0;
      final channel = BinaryStreamChannel(writer: (_) => written++);
      await channel.open();
      await channel.close();
      await channel.send(Uint8List.fromList([1, 2]));
      expect(written, 0);
    });

    test('入站流错误转发到 inbound 与 inboundPackets，不中断通道', () async {
      final inbound = StreamController<List<int>>();
      final channel = BinaryStreamChannel(inbound: inbound.stream);
      await channel.open();

      Object? inboundError;
      Object? packetError;
      channel.inbound.listen((_) {}, onError: (e) => inboundError = e);
      channel.inboundPackets.listen((_) {}, onError: (e) => packetError = e);

      inbound.addError(StateError('入站断开'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(inboundError, isA<StateError>());
      expect(packetError, isA<StateError>());

      await channel.close();
      await inbound.close();
    });
  });
}
