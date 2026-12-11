import 'enum_decode.dart';
import 'peripheral.dart';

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
/// 合法流转：[idle] → [negotiating] → [active]；任一阶段可进入
/// [stopped] 或 [error]；[stopped] / [error] 为终态，重新发起会新建会话。
enum PeripheralStreamState {
  idle,
  negotiating,
  active,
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
    this.peerId,
    this.errorMessage,
    this.startedAt,
  });

  bool get isActive => state == PeripheralStreamState.active;

  bool get isPending => consent == PeripheralConsent.pending;

  PeripheralStreamSession copyWith({
    PeripheralStreamState? state,
    PeripheralConsent? consent,
    AudioStreamSpec? spec,
    VideoStreamSpec? videoSpec,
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

  const AudioStreamSpec({
    this.sampleRate = 44100,
    this.channels = 1,
    this.bitDepth = 16,
    this.encoding = AudioEncoding.pcm16,
    this.targetBufferMs = 120,
  });

  /// 每声道单样本字节数。
  int get bytesPerSample => bitDepth ~/ 8;

  Map<String, dynamic> toJson() => {
        'sampleRate': sampleRate,
        'channels': channels,
        'bitDepth': bitDepth,
        'encoding': encoding.name,
        'targetBufferMs': targetBufferMs,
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

  const VideoStreamSpec({
    this.width = 1280,
    this.height = 720,
    this.fps = 30,
    this.encoding = VideoEncoding.h264,
    this.bitrateKbps = 2000,
  });

  /// 总像素量（用于按分辨率选码率 / 估算开销）。
  int get pixels => width * height;

  Map<String, dynamic> toJson() => {
        'width': width,
        'height': height,
        'fps': fps,
        'encoding': encoding.name,
        'bitrateKbps': bitrateKbps,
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
    );
  }
}
