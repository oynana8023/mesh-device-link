import 'package:flutter/services.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 本机原生音频编解码能力的探测结果。
///
/// 与视频同一条原则：能编、能解是两件事，只有侧车真的建得起编码器 / 解码器
/// 才回报 true。云端没有播放/录音设备时编码器照样能建（只是空转），所以
/// 这里判的是「接口在不在」，能不能出声留给会话错误态去说。
class AudioCodecSupport {
  const AudioCodecSupport({
    this.encodeAac = false,
    this.decodeAac = false,
    this.detail = '',
  });

  /// 本机能否原生编码 AAC-LC（Windows：Media Foundation AAC MFT）。
  final bool encodeAac;

  /// 本机能否原生解码 AAC-LC。
  final bool decodeAac;

  /// 一句话说明（进诊断日志；不可用时是原因）。
  final String detail;

  static const none = AudioCodecSupport();

  /// 从侧车回执解析；未实现该方法（null / 异常）时回落「都不支持」。
  static AudioCodecSupport fromMap(Object? raw) {
    if (raw is! Map) return none;
    final map = raw.cast<Object?, Object?>();
    final encode = map['encodeAac'];
    final decode = map['decodeAac'];
    final detail = map['detail'];
    return AudioCodecSupport(
      encodeAac: encode == true,
      decodeAac: decode == true,
      detail: detail is String ? detail : '',
    );
  }

  /// 只有「能编也能解」才把 AAC 放进能力声明：
  /// 单边能编会让对端选了个自己放不出来的编码，声音直接消失。
  bool get usable => encodeAac && decodeAac;

  /// 本机可编码的音频编码集合（基线 + 探测到 AAC 时追加）。
  Set<AudioEncoding> get encodableAudioEncodings => {
        ...baselineAudioEncodings,
        if (usable) AudioEncoding.aac,
      };

  /// 本机可解码的音频编码集合（基线 + 探测到 AAC 时追加）。
  Set<AudioEncoding> get decodableAudioEncodings => {
        ...baselineAudioEncodings,
        if (usable) AudioEncoding.aac,
      };
}

/// 向侧车查询原生音频编解码能力；通道缺失 / 方法未实现时返回 [AudioCodecSupport.none]。
Future<AudioCodecSupport> probeAudioCodecSupport(MethodChannel? channel) async {
  if (channel == null) return AudioCodecSupport.none;
  try {
    final raw = await channel.invokeMethod<Object?>('audioAacSupport');
    return AudioCodecSupport.fromMap(raw);
  } on PlatformException {
    return AudioCodecSupport.none;
  } on MissingPluginException {
    return AudioCodecSupport.none;
  }
}
