import 'package:flutter/services.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 本机原生视频编解码能力的探测结果。
///
/// 收发是两件事：能编不代表能解。侧车只有真的建得起编码器 / 解码器时才回报
/// true，Dart 侧据此决定往能力声明里放什么——宁可少声明，也不放「点了没反应」
/// 的假开关。
class VideoCodecSupport {
  const VideoCodecSupport({
    this.encodeH264 = false,
    this.decodeH264 = false,
    this.detail = '',
    this.captureH264Active = false,
    this.captureH264Status = '',
  });

  /// 本机能否原生编码 H.264（Windows：Media Foundation MFT）。
  final bool encodeH264;

  /// 本机能否原生解码 H.264（Android：MediaCodec + ImageReader）。
  final bool decodeH264;

  /// 一句话说明（进诊断日志；不可用时是原因）。
  final String detail;

  /// 投屏当前是否真的在走 H.264（采集已启动时才有意义）。
  final bool captureH264Active;

  /// 采集侧 H.264 的一句话状态。
  final String captureH264Status;

  static const none = VideoCodecSupport();

  /// 从侧车回执解析；未实现该方法（null / 异常）时回落「都不支持」。
  static VideoCodecSupport fromMap(Object? raw) {
    if (raw is! Map) return none;
    final map = raw.cast<Object?, Object?>();
    final encode = map['encodeH264'];
    final decode = map['decodeH264'];
    final detail = map['detail'];
    final active = map['captureH264Active'];
    final status = map['captureH264Status'];
    return VideoCodecSupport(
      encodeH264: encode == true,
      decodeH264: decode == true,
      detail: detail is String ? detail : '',
      captureH264Active: active == true,
      captureH264Status: status is String ? status : '',
    );
  }

  /// 本机可编码的视频编码集合（基线 + 探测到 H.264 时追加）。
  Set<VideoEncoding> get encodableVideoEncodings => {
        ...baselineVideoEncodings,
        if (encodeH264) VideoEncoding.h264,
      };

  /// 本机可解码显示的视频编码集合（基线 + 探测到 H.264 时追加）。
  Set<VideoEncoding> get decodableVideoEncodings => {
        ...baselineVideoEncodings,
        if (decodeH264) VideoEncoding.h264,
      };
}

/// 向侧车查询原生视频编解码能力；通道缺失 / 方法未实现时返回 [VideoCodecSupport.none]。
Future<VideoCodecSupport> probeVideoCodecSupport(
  MethodChannel? channel,
) async {
  if (channel == null) return VideoCodecSupport.none;
  try {
    final raw = await channel.invokeMethod<Object?>('videoCodecSupport');
    return VideoCodecSupport.fromMap(raw);
  } on PlatformException {
    return VideoCodecSupport.none;
  } on MissingPluginException {
    return VideoCodecSupport.none;
  }
}
