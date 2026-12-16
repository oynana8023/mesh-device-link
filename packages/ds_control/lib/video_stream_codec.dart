import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

/// 单条视频帧载荷上限（256 KiB）；关键帧体积较大，超出视为脏帧丢弃，
/// 避免异常大帧撑内存。
const int maxVideoPayloadBytes = 256 * 1024;

/// 帧头魔数 `DM`（DeviceMesh）。
const int _magic0 = 0x44;
const int _magic1 = 0x4D;

/// 当前帧格式版本。
const int _version = 1;

/// 固定帧头长度：magic(2) + version(1) + flags(1) + codec(1) +
/// seq(4) + timestampMs(8) + payloadLen(4)。
const int _headerBytes = 21;

/// flags 位 0：当前帧为关键帧（I 帧 / 同步帧）。
const int _flagKeyFrame = 0x01;

/// 一条解码后的视频帧（编码后载荷，不含信令）。
class VideoFrame {
  /// 单调递增序号，用于丢包 / 乱序判断。
  final int seq;

  /// 采集时间戳（Unix 毫秒）。
  final int timestampMs;

  /// 载荷编码格式。
  final VideoEncoding codec;

  /// 是否为关键帧（可独立解码的同步帧）。
  final bool keyFrame;

  /// 编码后的视频数据。
  final Uint8List payload;

  const VideoFrame({
    required this.seq,
    required this.timestampMs,
    required this.codec,
    required this.keyFrame,
    required this.payload,
  });
}

/// 编码一帧二进制视频流。
///
/// 帧布局（大端）：
/// `magic(2) | version(1) | flags(1) | codec(1) | seq(4) | ts(8) | len(4) | payload(len)`
Uint8List encodeVideoFrame({
  required int seq,
  required int timestampMs,
  required VideoEncoding codec,
  required bool keyFrame,
  required Uint8List payload,
}) {
  if (payload.length > maxVideoPayloadBytes) {
    throw ArgumentError('视频帧载荷超出 ${maxVideoPayloadBytes} 字节上限');
  }
  final out = Uint8List(_headerBytes + payload.length);
  final bd = ByteData.sublistView(out);
  var offset = 0;
  out[offset++] = _magic0;
  out[offset++] = _magic1;
  out[offset++] = _version;
  out[offset++] = keyFrame ? _flagKeyFrame : 0;
  out[offset++] = codec.index;
  bd.setUint32(offset, seq, Endian.big);
  offset += 4;
  bd.setInt64(offset, timestampMs, Endian.big);
  offset += 8;
  bd.setUint32(offset, payload.length, Endian.big);
  offset += 4;
  out.setRange(offset, offset + payload.length, payload);
  return out;
}

/// 流式视频帧拆帧器：把多次到达的二进制块按帧头切分为完整帧。
///
/// 粘包 / 半包自动处理；魔数不符、超长载荷均计脏并丢弃，不抛异常。
class VideoFrameDecoder {
  Uint8List _buffer = Uint8List(0);

  /// 魔数不符被丢弃的字节数。
  int badMagic = 0;

  /// 帧格式版本不兼容被丢弃的帧数。
  int badVersion = 0;

  /// 超长载荷被丢弃的帧数。
  int oversized = 0;

  /// 累计已解出的完整帧数。
  int drainedFrames = 0;

  /// 追加一块收到的二进制数据，返回本次解出的完整帧。
  List<VideoFrame> addChunk(List<int> chunk) {
    final merged = Uint8List(_buffer.length + chunk.length);
    merged.setRange(0, _buffer.length, _buffer);
    merged.setRange(_buffer.length, merged.length, chunk);
    _replaceBuffer(merged);

    final frames = <VideoFrame>[];
    var pos = 0;
    final data = _buffer;
    while (true) {
      // 前 2 字节即可判断魔数；不足 2 字节保留等待补齐。
      if (data.length - pos < 2) break;

      // 魔数校验：不符则推进 1 字节重新同步，避免坏数据卡死缓冲。
      if (data[pos] != _magic0 || data[pos + 1] != _magic1) {
        badMagic++;
        pos++;
        continue;
      }

      // 魔数匹配但完整帧头尚未到齐，保留等待补齐。
      if (data.length - pos < _headerBytes) break;

      final bd = ByteData.sublistView(data, pos, pos + _headerBytes);
      final version = bd.getUint8(2);
      if (version != _version) {
        // 不兼容版本：不按当前帧格式解析，推进 1 字节重同步。
        badVersion++;
        pos++;
        continue;
      }
      final codecIndex = bd.getUint8(4);
      final flags = bd.getUint8(3);
      final seq = bd.getUint32(5, Endian.big);
      final ts = bd.getInt64(9, Endian.big);
      final payloadLen = bd.getUint32(17, Endian.big);

      if (payloadLen > maxVideoPayloadBytes) {
        oversized++;
        pos += _headerBytes;
        continue;
      }

      final frameEnd = pos + _headerBytes + payloadLen;
      if (data.length < frameEnd) break; // 半包，等待补齐

      final codec = codecIndex < VideoEncoding.values.length
          ? VideoEncoding.values[codecIndex]
          : VideoEncoding.h264;
      frames.add(
        VideoFrame(
          seq: seq,
          timestampMs: ts,
          codec: codec,
          keyFrame: (flags & _flagKeyFrame) != 0,
          payload: Uint8List.sublistView(data, pos + _headerBytes, frameEnd),
        ),
      );
      drainedFrames++;
      pos = frameEnd;
    }

    _replaceBuffer(Uint8List.sublistView(data, pos));
    return frames;
  }

  void _replaceBuffer(Uint8List next) {
    final copy = Uint8List(next.length);
    copy.setRange(0, next.length, next);
    _buffer = copy;
  }
}
