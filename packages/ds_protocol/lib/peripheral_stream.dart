import 'enum_decode.dart';
import 'peripheral.dart';

/// copyWith 区分"未传入"与"显式置空"的私有占位。
const Object _absent = Object();

/// 串流方向：某一端在会话中是采集推流方，还是播放接收方。
///
/// 扬声器场景：电脑为 [source]（采集系统回放并推流），手机为 [sink]（解码外放）。
enum PeripheralStreamDirection {
  /// 采集 / 推流方：本机采集音视频并编码推给对端。
  source,

  /// 播放 / 接收方：本机接收对端码流并解码播放 / 挂载。
  sink,
}

/// 角色在会话中的默认方向：喇叭 / 副屏为本机接收（sink），其余为本机采集（source）。
///
/// 作为仓库与 UI 的单一来源，避免两处各自维护角色 → 方向映射导致漏改。
PeripheralStreamDirection defaultDirectionFor(PeripheralRole role) =>
    role == PeripheralRole.speaker || role == PeripheralRole.extendedScreen
        ? PeripheralStreamDirection.sink
        : PeripheralStreamDirection.source;

/// 音频编码格式。
enum AudioEncoding {
  /// 16-bit PCM 裸流，未压缩，延迟最低但码率高。
  pcm16,

  /// Opus，低延迟压缩，实时语音 / 音乐首选。
  opus,

  /// AAC，兼容性好。
  aac,
}

/// 视频编码格式。
enum VideoEncoding {
  /// H.264，兼容性最好，实时预览首选。
  h264,

  /// H.265，同画质码率更低，解码端需支持。
  h265,

  /// 未压缩 YUV 帧，仅用于调试 / 本地预览，码率极高。
  rawYuv,
}

/// 外设串流会话状态机。
///
/// 合法流转：[idle] → [negotiating] → [active]；[active] 断线可进入
/// [reconnecting]，链路恢复后回到 [active]；任一阶段可进入
/// [stopped] 或 [error]；[stopped] / [error] 为终态，重新发起会新建会话。
enum PeripheralStreamState {
  idle,
  negotiating,
  active,

  /// 曾在线，链路断线后正在等待 / 尝试重连恢复。
  reconnecting,
  stopped,
  error,
}

/// 入站外设会话的接纳决策状态。
///
/// 出站（本机发起）会话默认为 [accepted]；入站（对端调用本机外设）会话
/// 先置 [pending]，经本地同意 / 拒绝后迁移到 [accepted] / [rejected]。
enum PeripheralConsent {
  /// 等待本地决策。
  pending,

  /// 已同意，允许采集 / 播放（真实管线由侧车承接）。
  accepted,

  /// 已拒绝。
  rejected,
}

/// 一条外设串流会话的参数与状态。
///
/// 与旧版 [PeripheralSession]（能力声明 / 简单会话）并存：本模型承载真实
/// 音视频串流的方向、编码规范与会话状态；采集、编码、播放与虚拟设备挂载
/// 由平台侧车实现，协议层不伪造可运行管线。
class PeripheralStreamSession {
  /// 会话 ID。
  final String sessionId;

  /// 复用的外设角色（摄像头 / 麦克风 / 喇叭 / 收音机）。
  final PeripheralRole role;

  /// 本机在该会话中的方向。
  final PeripheralStreamDirection direction;

  /// 会话状态。
  final PeripheralStreamState state;

  /// 入站接纳决策状态；出站会话默认为 accepted。
  final PeripheralConsent consent;

  /// 音频规范（视频角色可在后续版本补充视频规范）。
  final AudioStreamSpec? spec;

  /// 视频规范（摄像头预览 / 副屏扩展使用；音频角色为 null）。
  final VideoStreamSpec? videoSpec;

  /// 最近一次链路质量采样；未采样或非实时会话为 null。
  final StreamQualityStats? quality;

  /// 断线后累计重连尝试次数（成功恢复后归零由控制器重置）。
  final int reconnectAttempts;

  /// 最近一次断线时间（Unix 毫秒）；未断线为 null。
  final int? lastDisconnectedAt;

  /// 使用方（对端）设备 ID。
  final String? peerId;

  /// 进入错误 / 终止态时的可读原因。
  final String? errorMessage;

  /// 开始时间（Unix 毫秒）。
  final int? startedAt;

  const PeripheralStreamSession({
    required this.sessionId,
    required this.role,
    required this.direction,
    this.state = PeripheralStreamState.idle,
    this.consent = PeripheralConsent.accepted,
    this.spec,
    this.videoSpec,
    this.quality,
    this.reconnectAttempts = 0,
    this.lastDisconnectedAt,
    this.peerId,
    this.errorMessage,
    this.startedAt,
  });

  bool get isActive => state == PeripheralStreamState.active;

  bool get isPending => consent == PeripheralConsent.pending;

  /// 复制会话；[quality] / [lastDisconnectedAt] 传入 [_absent] 占位时表示
  /// 显式置空，区别于"未传入保留原值"。
  PeripheralStreamSession copyWith({
    PeripheralStreamState? state,
    PeripheralConsent? consent,
    AudioStreamSpec? spec,
    VideoStreamSpec? videoSpec,
    Object? quality = _absent,
    int? reconnectAttempts,
    Object? lastDisconnectedAt = _absent,
    String? peerId,
    String? errorMessage,
    int? startedAt,
  }) =>
      PeripheralStreamSession(
        sessionId: sessionId,
        role: role,
        direction: direction,
        state: state ?? this.state,
        consent: consent ?? this.consent,
        spec: spec ?? this.spec,
        videoSpec: videoSpec ?? this.videoSpec,
        quality:
            quality == _absent ? this.quality : quality as StreamQualityStats?,
        reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
        lastDisconnectedAt: lastDisconnectedAt == _absent
            ? this.lastDisconnectedAt
            : lastDisconnectedAt as int?,
        peerId: peerId ?? this.peerId,
        errorMessage: errorMessage ?? this.errorMessage,
        startedAt: startedAt ?? this.startedAt,
      );

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'role': role.name,
        'direction': direction.name,
        'state': state.name,
        'consent': consent.name,
        'spec': spec?.toJson(),
        'videoSpec': videoSpec?.toJson(),
        'quality': quality?.toJson(),
        'reconnectAttempts': reconnectAttempts,
        'lastDisconnectedAt': lastDisconnectedAt,
        'peerId': peerId,
        'errorMessage': errorMessage,
        'startedAt': startedAt,
      };

  factory PeripheralStreamSession.fromJson(Map<String, dynamic> json) =>
      PeripheralStreamSession(
        sessionId: asStringOrNull(json['sessionId']) ?? '',
        role: decodeEnum(
          PeripheralRole.values,
          asStringOrNull(json['role']),
          PeripheralRole.speaker,
        ),
        direction: decodeEnum(
          PeripheralStreamDirection.values,
          asStringOrNull(json['direction']),
          PeripheralStreamDirection.sink,
        ),
        state: decodeEnum(
          PeripheralStreamState.values,
          asStringOrNull(json['state']),
          PeripheralStreamState.idle,
        ),
        consent: decodeEnum(
          PeripheralConsent.values,
          asStringOrNull(json['consent']),
          PeripheralConsent.accepted,
        ),
        spec: json['spec'] is Map<String, dynamic>
            ? AudioStreamSpec.fromJson(json['spec'] as Map<String, dynamic>)
            : null,
        videoSpec: json['videoSpec'] is Map<String, dynamic>
            ? VideoStreamSpec.fromJson(
                json['videoSpec'] as Map<String, dynamic>)
            : null,
        quality: json['quality'] is Map<String, dynamic>
            ? StreamQualityStats.fromJson(
                json['quality'] as Map<String, dynamic>)
            : null,
        reconnectAttempts:
            asNumOr(json['reconnectAttempts'], 0).toInt().clamp(0, 100000),
        lastDisconnectedAt: json['lastDisconnectedAt'] is num
            ? (json['lastDisconnectedAt'] as num).toInt()
            : null,
        peerId: asStringOrNull(json['peerId']),
        errorMessage: asStringOrNull(json['errorMessage']),
        startedAt: json['startedAt'] is num
            ? (json['startedAt'] as num).toInt()
            : null,
      );
}

/// 音频流编码规范：采样率、声道、位宽、编码格式与目标缓冲时长。
///
/// 读不到或字段脏数据时回落保守默认值，不抛异常。
class AudioStreamSpec {
  /// 采样率（Hz），如 44100 / 48000。
  final int sampleRate;

  /// 声道数：1 单声道，2 立体声。
  final int channels;

  /// 采样位宽（位），实时音频通常 16。
  final int bitDepth;

  /// 编码格式。
  final AudioEncoding encoding;

  /// 接收端目标缓冲时长（毫秒），用于抵消网络抖动。
  final int targetBufferMs;

  /// 编码是否为双方无交集后回落的基线档位（true 表示已降级，供 UI 提示）。
  final bool isFallback;

  const AudioStreamSpec({
    this.sampleRate = 44100,
    this.channels = 1,
    this.bitDepth = 16,
    this.encoding = AudioEncoding.pcm16,
    this.targetBufferMs = 120,
    this.isFallback = false,
  });

  /// 每声道单样本字节数。
  int get bytesPerSample => bitDepth ~/ 8;

  AudioStreamSpec copyWith({
    int? sampleRate,
    int? channels,
    int? bitDepth,
    AudioEncoding? encoding,
    int? targetBufferMs,
    bool? isFallback,
  }) =>
      AudioStreamSpec(
        sampleRate: sampleRate ?? this.sampleRate,
        channels: channels ?? this.channels,
        bitDepth: bitDepth ?? this.bitDepth,
        encoding: encoding ?? this.encoding,
        targetBufferMs: targetBufferMs ?? this.targetBufferMs,
        isFallback: isFallback ?? this.isFallback,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioStreamSpec &&
          other.sampleRate == sampleRate &&
          other.channels == channels &&
          other.bitDepth == bitDepth &&
          other.encoding == encoding &&
          other.targetBufferMs == targetBufferMs &&
          other.isFallback == isFallback;

  @override
  int get hashCode => Object.hash(
      sampleRate, channels, bitDepth, encoding, targetBufferMs, isFallback);

  Map<String, dynamic> toJson() => {
        'sampleRate': sampleRate,
        'channels': channels,
        'bitDepth': bitDepth,
        'encoding': encoding.name,
        'targetBufferMs': targetBufferMs,
        'isFallback': isFallback,
      };

  factory AudioStreamSpec.fromJson(Map<String, dynamic> json) {
    final sampleRate = (json['sampleRate'] is num
            ? (json['sampleRate'] as num).toInt()
            : 44100)
        .clamp(8000, 192000);
    final channels =
        (json['channels'] is num ? (json['channels'] as num).toInt() : 1)
            .clamp(1, 2);
    final bitDepth =
        (json['bitDepth'] is num ? (json['bitDepth'] as num).toInt() : 16)
            .clamp(8, 32);
    final targetBufferMs = (json['targetBufferMs'] is num
            ? (json['targetBufferMs'] as num).toInt()
            : 120)
        .clamp(20, 1000);
    return AudioStreamSpec(
      sampleRate: sampleRate,
      channels: channels,
      bitDepth: bitDepth,
      encoding: decodeEnum(
        AudioEncoding.values,
        asStringOrNull(json['encoding']),
        AudioEncoding.pcm16,
      ),
      targetBufferMs: targetBufferMs,
      isFallback: json['isFallback'] == true,
    );
  }
}

/// 视频流编码规范：分辨率、帧率、编码格式与目标码率。
///
/// 用于摄像头预览回传与副屏扩展；读不到或字段脏数据时回落保守默认值，
/// 不抛异常。真实采集、编码与渲染由平台侧车实现。
class VideoStreamSpec {
  /// 画面宽度（像素）。
  final int width;

  /// 画面高度（像素）。
  final int height;

  /// 帧率（fps）。
  final int fps;

  /// 编码格式。
  final VideoEncoding encoding;

  /// 目标码率（kbps）。
  final int bitrateKbps;

  /// 编码是否为双方无交集后回落的基线档位（true 表示已降级，供 UI 提示）。
  final bool isFallback;

  const VideoStreamSpec({
    this.width = 1280,
    this.height = 720,
    this.fps = 30,
    this.encoding = VideoEncoding.h264,
    this.bitrateKbps = 2000,
    this.isFallback = false,
  });

  /// 总像素量（用于按分辨率选码率 / 估算开销）。
  int get pixels => width * height;

  VideoStreamSpec copyWith({
    int? width,
    int? height,
    int? fps,
    VideoEncoding? encoding,
    int? bitrateKbps,
    bool? isFallback,
  }) =>
      VideoStreamSpec(
        width: width ?? this.width,
        height: height ?? this.height,
        fps: fps ?? this.fps,
        encoding: encoding ?? this.encoding,
        bitrateKbps: bitrateKbps ?? this.bitrateKbps,
        isFallback: isFallback ?? this.isFallback,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VideoStreamSpec &&
          other.width == width &&
          other.height == height &&
          other.fps == fps &&
          other.encoding == encoding &&
          other.bitrateKbps == bitrateKbps &&
          other.isFallback == isFallback;

  @override
  int get hashCode =>
      Object.hash(width, height, fps, encoding, bitrateKbps, isFallback);

  Map<String, dynamic> toJson() => {
        'width': width,
        'height': height,
        'fps': fps,
        'encoding': encoding.name,
        'bitrateKbps': bitrateKbps,
        'isFallback': isFallback,
      };

  factory VideoStreamSpec.fromJson(Map<String, dynamic> json) {
    final width = (json['width'] is num ? (json['width'] as num).toInt() : 1280)
        .clamp(16, 4096);
    final height =
        (json['height'] is num ? (json['height'] as num).toInt() : 720)
            .clamp(16, 4096);
    final fps =
        (json['fps'] is num ? (json['fps'] as num).toInt() : 30).clamp(1, 120);
    final bitrateKbps = (json['bitrateKbps'] is num
            ? (json['bitrateKbps'] as num).toInt()
            : 2000)
        .clamp(64, 20000);
    return VideoStreamSpec(
      width: width,
      height: height,
      fps: fps,
      encoding: decodeEnum(
        VideoEncoding.values,
        asStringOrNull(json['encoding']),
        VideoEncoding.h264,
      ),
      bitrateKbps: bitrateKbps,
      isFallback: json['isFallback'] == true,
    );
  }
}

/// 一条外设串流会话的最近链路质量采样。
///
/// 字段缺失或脏数据时回落保守默认值，不抛异常；真实采样由采集 / 渲染侧车
/// 周期回填，协议层只承载模型与序列化。
class StreamQualityStats {
  /// 实时帧率（音频帧 / 视频帧每秒）；无法统计为 0。
  final double fps;

  /// 估算每秒字节数（入站 + 出站合计）。
  final int bytesPerSec;

  /// 抖动（相邻帧间隔标准差，毫秒）。
  final double jitterMs;

  /// 丢包率，取值 0..1；无丢包为 0。
  final double packetLoss;

  /// 往返延迟（毫秒）；不可测为 null。
  final int? rttMs;

  /// 接收端缓冲深度（毫秒），用于抵消网络抖动。
  final int bufferDepthMs;

  /// 本机电量百分比（0..100）；不可读为 null。
  final int? batteryPct;

  /// 本次采样时间（Unix 毫秒）。
  final int updatedAt;

  const StreamQualityStats({
    this.fps = 0,
    this.bytesPerSec = 0,
    this.jitterMs = 0,
    this.packetLoss = 0,
    this.rttMs,
    this.bufferDepthMs = 0,
    this.batteryPct,
    this.updatedAt = 0,
  });

  /// 链路观感分级：good / fair / poor，供 UI 着色。
  String get grade {
    if (packetLoss >= 0.05 || jitterMs >= 80) return 'poor';
    if (packetLoss >= 0.01 || jitterMs >= 40) return 'fair';
    return 'good';
  }

  Map<String, dynamic> toJson() => {
        'fps': fps,
        'bytesPerSec': bytesPerSec,
        'jitterMs': jitterMs,
        'packetLoss': packetLoss,
        'rttMs': rttMs,
        'bufferDepthMs': bufferDepthMs,
        'batteryPct': batteryPct,
        'updatedAt': updatedAt,
      };

  factory StreamQualityStats.fromJson(Map<String, dynamic> json) {
    final clamp01 = (num v) => v.toDouble().clamp(0, 1).toDouble();
    return StreamQualityStats(
      fps: asNumOr(json['fps'], 0).toDouble().clamp(0, 1000).toDouble(),
      bytesPerSec: asNumOr(json['bytesPerSec'], 0).toInt().clamp(0, 1 << 30),
      jitterMs:
          asNumOr(json['jitterMs'], 0).toDouble().clamp(0, 10000).toDouble(),
      packetLoss: clamp01(asNumOr(json['packetLoss'], 0)),
      rttMs: json['rttMs'] is num ? (json['rttMs'] as num).toInt() : null,
      bufferDepthMs: asNumOr(json['bufferDepthMs'], 0).toInt().clamp(0, 5000),
      batteryPct: json['batteryPct'] is num
          ? (json['batteryPct'] as num).toInt().clamp(0, 100)
          : null,
      updatedAt: asNumOr(json['updatedAt'], 0).toInt(),
    );
  }
}

const List<AudioEncoding> _audioEncodingPreference = [
  AudioEncoding.opus,
  AudioEncoding.aac,
  AudioEncoding.pcm16,
];

const List<VideoEncoding> _videoEncodingPreference = [
  VideoEncoding.h264,
  VideoEncoding.h265,
  VideoEncoding.rawYuv,
];

/// 两端音频编码取交集；按 [_audioEncodingPreference] 优先级挑首个共同支持项。
/// 无交集时回落 [AudioEncoding.pcm16]（兼容性最好，延迟最低）。
AudioEncoding commonAudioEncoding(
  Set<AudioEncoding> local,
  Set<AudioEncoding> remote,
) {
  for (final enc in _audioEncodingPreference) {
    if (local.contains(enc) && remote.contains(enc)) return enc;
  }
  return AudioEncoding.pcm16;
}

/// 协商一条双方都能兼容的音频规范：编码取交集，采样率 / 声道 / 位宽取保守
/// 下限，缓冲时长取上限。任一端未提供规范时保留已声明的一端；两端都缺省
/// 才回落默认安全规格——能力未知时不臆造对端只支持最低档位。
///
/// 传入两端支持的编码集合时，按集合交集选编码；集合缺省（空）时回落单条
/// 偏好规格的编码做交集，保持旧行为兼容。
AudioStreamSpec negotiateAudioSpec(
  AudioStreamSpec? local,
  AudioStreamSpec? remote, {
  Set<AudioEncoding>? localCodecs,
  Set<AudioEncoding>? remoteCodecs,
}) {
  final lc = localCodecs;
  final rc = remoteCodecs;
  final useCodecSets =
      lc != null && lc.isNotEmpty && rc != null && rc.isNotEmpty;

  final AudioEncoding encoding;
  final bool isFallback;
  if (useCodecSets) {
    isFallback = lc.intersection(rc).isEmpty;
    encoding = commonAudioEncoding(lc, rc);
  } else if (local == null || remote == null) {
    encoding = (local ?? remote)?.encoding ?? AudioEncoding.pcm16;
    isFallback = false;
  } else {
    isFallback = {local.encoding}.intersection({remote.encoding}).isEmpty;
    encoding = commonAudioEncoding({local.encoding}, {remote.encoding});
  }

  if (local == null) {
    return (remote ?? const AudioStreamSpec())
        .copyWith(encoding: encoding, isFallback: isFallback);
  }
  if (remote == null) {
    return local.copyWith(encoding: encoding, isFallback: isFallback);
  }
  return AudioStreamSpec(
    sampleRate: [local.sampleRate, remote.sampleRate]
        .reduce((x, y) => x < y ? x : y)
        .clamp(8000, 192000),
    channels: [local.channels, remote.channels].reduce((x, y) => x < y ? x : y),
    bitDepth: [local.bitDepth, remote.bitDepth].reduce((x, y) => x < y ? x : y),
    encoding: encoding,
    targetBufferMs: [local.targetBufferMs, remote.targetBufferMs]
        .reduce((x, y) => x > y ? x : y)
        .clamp(20, 1000),
    isFallback: isFallback,
  );
}

/// 两端视频编码取交集；按 [_videoEncodingPreference] 优先级挑首个共同支持项。
VideoEncoding commonVideoEncoding(
  Set<VideoEncoding> local,
  Set<VideoEncoding> remote,
) {
  for (final enc in _videoEncodingPreference) {
    if (local.contains(enc) && remote.contains(enc)) return enc;
  }
  return VideoEncoding.h264;
}

/// 协商一条双方都能兼容的视频规范：分辨率 / 帧率 / 码率取保守下限，
/// 编码取交集。任一端未提供规范时保留已声明的一端；两端都缺省才回落默认。
///
/// 传入两端支持的编码集合时，按集合交集选编码；集合缺省（空）时回落单条
/// 偏好规格的编码做交集，保持旧行为兼容。
VideoStreamSpec negotiateVideoSpec(
  VideoStreamSpec? local,
  VideoStreamSpec? remote, {
  Set<VideoEncoding>? localCodecs,
  Set<VideoEncoding>? remoteCodecs,
}) {
  final lc = localCodecs;
  final rc = remoteCodecs;
  final useCodecSets =
      lc != null && lc.isNotEmpty && rc != null && rc.isNotEmpty;

  final VideoEncoding encoding;
  final bool isFallback;
  if (useCodecSets) {
    isFallback = lc.intersection(rc).isEmpty;
    encoding = commonVideoEncoding(lc, rc);
  } else if (local == null || remote == null) {
    encoding = (local ?? remote)?.encoding ?? VideoEncoding.h264;
    isFallback = false;
  } else {
    isFallback = {local.encoding}.intersection({remote.encoding}).isEmpty;
    encoding = commonVideoEncoding({local.encoding}, {remote.encoding});
  }

  if (local == null) {
    return (remote ?? const VideoStreamSpec())
        .copyWith(encoding: encoding, isFallback: isFallback);
  }
  if (remote == null) {
    return local.copyWith(encoding: encoding, isFallback: isFallback);
  }
  return VideoStreamSpec(
    width: [local.width, remote.width]
        .reduce((x, y) => x < y ? x : y)
        .clamp(16, 4096),
    height: [local.height, remote.height]
        .reduce((x, y) => x < y ? x : y)
        .clamp(16, 4096),
    fps: [local.fps, remote.fps].reduce((x, y) => x < y ? x : y).clamp(1, 120),
    encoding: encoding,
    bitrateKbps: [local.bitrateKbps, remote.bitrateKbps]
        .reduce((x, y) => x < y ? x : y)
        .clamp(64, 20000),
    isFallback: isFallback,
  );
}
