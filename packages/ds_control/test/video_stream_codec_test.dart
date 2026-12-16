import 'dart:async';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('视频帧编解码', () {
    test('编码后解出往返一致：序号 / 时间戳 / 编码 / 关键帧 / 载荷', () {
      const payload = [1, 2, 3, 4, 5, 6, 7, 8];
      final bytes = encodeVideoFrame(
        seq: 2468,
        timestampMs: 1700000000456,
        codec: VideoEncoding.h265,
        keyFrame: true,
        payload: Uint8List.fromList(payload),
      );

      final decoder = VideoFrameDecoder();
      final frames = decoder.addChunk(bytes);

      expect(frames.length, 1);
      final frame = frames.single;
      expect(frame.seq, 2468);
      expect(frame.timestampMs, 1700000000456);
      expect(frame.codec, VideoEncoding.h265);
      expect(frame.keyFrame, true);
      expect(frame.payload, Uint8List.fromList(payload));
      expect(decoder.drainedFrames, 1);
    });

    test('非关键帧标记往返为 false', () {
      final bytes = encodeVideoFrame(
        seq: 3,
        timestampMs: 1000,
        codec: VideoEncoding.h264,
        keyFrame: false,
        payload: Uint8List.fromList([9, 9]),
      );
      final frames = VideoFrameDecoder().addChunk(bytes);
      expect(frames.single.keyFrame, false);
    });

    test('粘包两帧一次性到达，拆出两条完整帧', () {
      final a = encodeVideoFrame(
        seq: 1,
        timestampMs: 1000,
        codec: VideoEncoding.h264,
        keyFrame: true,
        payload: Uint8List.fromList([10, 20]),
      );
      final b = encodeVideoFrame(
        seq: 2,
        timestampMs: 2000,
        codec: VideoEncoding.h264,
        keyFrame: false,
        payload: Uint8List.fromList([30, 40, 50]),
      );
      final merged = Uint8List(a.length + b.length);
      merged.setRange(0, a.length, a);
      merged.setRange(a.length, merged.length, b);

      final frames = VideoFrameDecoder().addChunk(merged);
      expect(frames.map((f) => f.seq), [1, 2]);
      expect(frames[1].payload, Uint8List.fromList([30, 40, 50]));
      expect(frames[0].keyFrame, true);
      expect(frames[1].keyFrame, false);
    });

    test('半包分两次到达，补齐后才解出完整帧', () {
      final frame = encodeVideoFrame(
        seq: 9,
        timestampMs: 3000,
        codec: VideoEncoding.rawYuv,
        keyFrame: false,
        payload: Uint8List.fromList(List.generate(40, (i) => i)),
      );
      final decoder = VideoFrameDecoder();

      final first = decoder.addChunk(Uint8List.sublistView(frame, 0, 25));
      expect(first, isEmpty);

      final second = decoder.addChunk(Uint8List.sublistView(frame, 25));
      expect(second.length, 1);
      expect(second.single.seq, 9);
      expect(second.single.payload.length, 40);
    });

    test('魔数不符字节被跳过并计数，不卡死缓冲', () {
      final decoder = VideoFrameDecoder();
      final dirty = Uint8List.fromList([0x00, 0xFF, 0x11, 0x22]);
      final frames = decoder.addChunk(dirty);
      expect(frames, isEmpty);
      expect(decoder.badMagic, greaterThan(0));
    });

    test('不兼容版本帧头被丢弃并计数，不进入帧流', () {
      final good = encodeVideoFrame(
        seq: 5,
        timestampMs: 1000,
        codec: VideoEncoding.h264,
        keyFrame: true,
        payload: Uint8List.fromList([1, 2, 3, 4]),
      );
      final bad = Uint8List.fromList(good)..[2] = 2; // 帧版本改为不兼容的 2

      final decoder = VideoFrameDecoder();
      final frames = decoder.addChunk(bad);
      expect(frames, isEmpty);
      expect(decoder.badVersion, 1);
      expect(decoder.drainedFrames, 0);
    });

    test('超长载荷判脏并计数，不进入帧流', () {
      final decoder = VideoFrameDecoder();
      final bytes = Uint8List.fromList(List<int>.filled(21, 0)
        ..[0] = 0x44
        ..[1] = 0x4D
        ..[2] = 1);
      final bd = ByteData.sublistView(bytes);
      bd.setUint32(17, maxVideoPayloadBytes + 1, Endian.big);

      final frames = decoder.addChunk(bytes);
      expect(frames, isEmpty);
      expect(decoder.oversized, 1);
    });

    test('载荷超上限时编码直接抛 ArgumentError', () {
      expect(
        () => encodeVideoFrame(
          seq: 1,
          timestampMs: 1,
          codec: VideoEncoding.h264,
          keyFrame: true,
          payload: Uint8List(maxVideoPayloadBytes + 1),
        ),
        throwsArgumentError,
      );
    });

    test('未知编码索引回落 h264，不抛异常', () {
      final bytes = encodeVideoFrame(
        seq: 1,
        timestampMs: 1,
        codec: VideoEncoding.h264,
        keyFrame: true,
        payload: Uint8List.fromList([1]),
      );
      final bd = ByteData.sublistView(bytes);
      bd.setUint8(4, 99); // 越界编码索引

      final frames = VideoFrameDecoder().addChunk(bytes);
      expect(frames.single.codec, VideoEncoding.h264);
    });
  });

  group('视频流通道', () {
    test('入站帧包带出编码 / 关键帧 / 时间戳 / 序号', () async {
      final inbound = StreamController<List<int>>();
      final frame = encodeVideoFrame(
        seq: 7,
        timestampMs: 1700,
        codec: VideoEncoding.h264,
        keyFrame: true,
        payload: Uint8List.fromList([5, 6, 7]),
      );

      final channel = BinaryStreamChannel(
        kind: StreamFrameKind.video,
        inbound: inbound.stream,
      );
      await channel.open();
      final packets = <StreamFramePacket>[];
      channel.inboundPackets.listen(packets.add);

      inbound.add(List.of(frame));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(packets.length, 1);
      expect(packets.single.seq, 7);
      expect(packets.single.videoCodec, VideoEncoding.h264);
      expect(packets.single.keyFrame, true);
      expect(packets.single.timestampMs, 1700);
      expect(packets.single.payload, Uint8List.fromList([5, 6, 7]));

      await channel.close();
      await inbound.close();
    });
  });
}
