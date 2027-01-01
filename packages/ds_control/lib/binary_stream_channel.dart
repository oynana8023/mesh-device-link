import 'dart:async';
import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

import 'audio_stream_codec.dart';
import 'peripheral_stream.dart';
import 'video_stream_codec.dart';

/// 码流帧信封类型：音频 / 视频分别使用各自的帧头与编码空间，避免视频帧
/// 被错包成音频帧头、编码索引错位。
enum StreamFrameKind { audio, video }

/// 按外设角色推断应使用的帧信封类型；音频角色走音频信封，视频角色走视频信封。
/// 供装配媒体通道时按角色选择，避免硬编码错配。
StreamFrameKind frameKindForRole(PeripheralRole role) {
  switch (role) {
    case PeripheralRole.microphone:
    case PeripheralRole.speaker:
    case PeripheralRole.radio:
      return StreamFrameKind.audio;
    case PeripheralRole.camera:
    case PeripheralRole.extendedScreen:
      return StreamFrameKind.video;
  }
}

/// 出站视频编码可在运行期切换的通道。
///
/// 原生编码器可能中途失败（例如 Windows 的 H.264 MFT 建不起来），此时发送
/// 端这一帧已经是 JPEG 了，若还沿用建会话时约定的 h264 标签，对端必然解错。
/// 由仓库在每帧发送前按帧真实编码回填。
abstract class VideoCodecTunable {
  void setOutboundVideoCodec(VideoEncoding codec);
}

/// 基于二进制帧的真实码流通道。
///
/// 与 JSON 信令通道分离：出站把原生采集 / 编码得到的数据块按 [kind] 加
/// 对应帧头写出；入站按二进制帧拆包后把载荷流出，交给对端原生解码回放。
/// 底层字节源与写出口可注入（测试桩）；真机装配时接 `Socket` 的数据流与
/// sink。
///
/// 本类只负责成帧 / 拆帧 / 转发，不做采集、编码、解码与播放——这些由平台
/// 侧车承接，通道层不伪造可运行媒体管线。
class BinaryStreamChannel implements StreamChannel, VideoCodecTunable {
  BinaryStreamChannel({
    this.kind = StreamFrameKind.audio,
    this.codec = AudioEncoding.pcm16,
    this.videoCodec = VideoEncoding.h264,
    Stream<List<int>>? inbound,
    this.writer,
    this.keyFrame,
  }) : _inboundSourceRef = inbound;

  /// 信封类型：音频帧 / 视频帧。
  final StreamFrameKind kind;

  /// 出站音频载荷的编码格式；仅 [kind] 为 audio 时使用。
  final AudioEncoding codec;

  /// 出站视频载荷的编码格式；仅 [kind] 为 video 时使用。
  /// 运行期可经 [setOutboundVideoCodec] 切换（编码器回落时用）。
  VideoEncoding videoCodec;

  @override
  void setOutboundVideoCodec(VideoEncoding codec) {
    videoCodec = codec;
  }

  /// 视频帧是否关键帧（I 帧）的取值回调；缺省非关键帧。原生编码器落地后
  /// 由侧车按 GOP 节奏回填。
  final bool Function()? keyFrame;

  /// 二进制写出口；真机为 socket sink，未注入时出站静默丢弃。
  final void Function(Uint8List bytes)? writer;

  Stream<List<int>>? _inboundSourceRef;
  StreamSubscription<List<int>>? _sub;
  final StreamController<Uint8List> _inbound =
      StreamController<Uint8List>.broadcast();
  final StreamController<StreamFramePacket> _packets =
      StreamController<StreamFramePacket>.broadcast();
  final AudioFrameDecoder _audioDecoder = AudioFrameDecoder();
  final VideoFrameDecoder _videoDecoder = VideoFrameDecoder();
  int _seq = 0;
  bool _open = false;

  @override
  bool get isOpen => _open;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  @override
  Stream<StreamFramePacket> get inboundPackets => _packets.stream;

  @override
  Future<void> open() async {
    if (_open) return;
    _open = true;
    final source = _inboundSourceRef;
    if (source == null) return;
    _sub = _bindSource(source);
  }

  /// 晚到的入站源接入：socket 异步到达后调用；已打开时立即订阅。
  void attachInbound(Stream<List<int>> source) {
    _sub?.cancel();
    _inboundSourceRef = source;
    if (_open) _sub = _bindSource(source);
  }

  StreamSubscription<List<int>> _bindSource(Stream<List<int>> source) {
    return source.listen(
      (chunk) {
        final packets = kind == StreamFrameKind.audio
            ? _audioDecoder
                .addChunk(chunk)
                .map((f) => StreamFramePacket(payload: f.payload, seq: f.seq))
            : _videoDecoder.addChunk(chunk).map((f) => StreamFramePacket(
                  payload: f.payload,
                  seq: f.seq,
                  videoCodec: f.codec,
                  keyFrame: f.keyFrame,
                  timestampMs: f.timestampMs,
                ));
        for (final packet in packets) {
          if (!_inbound.isClosed) _inbound.add(packet.payload);
          if (!_packets.isClosed) _packets.add(packet);
        }
      },
      onError: (Object e) {
        if (!_inbound.isClosed) _inbound.addError(e);
        if (!_packets.isClosed) _packets.addError(e);
      },
    );
  }

  /// 把一帧本机码流按音视频信封编码；供外部通道复用写出。
  Uint8List encodeForSend(Uint8List frame) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return kind == StreamFrameKind.audio
        ? encodeAudioFrame(
            seq: _seq++,
            timestampMs: now,
            codec: codec,
            payload: frame,
          )
        : encodeVideoFrame(
            seq: _seq++,
            timestampMs: now,
            codec: videoCodec,
            keyFrame: keyFrame?.call() ?? false,
            payload: frame,
          );
  }

  @override
  Future<void> send(Uint8List frame) async {
    if (!_open || writer == null || frame.isEmpty) return;
    writer!(encodeForSend(frame));
  }

  @override
  Future<void> close() async {
    _open = false;
    await _sub?.cancel();
    if (!_inbound.isClosed) await _inbound.close();
    if (!_packets.isClosed) await _packets.close();
  }
}
