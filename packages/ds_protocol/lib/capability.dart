import 'command.dart';
import 'enum_decode.dart';
import 'peripheral.dart';
import 'peripheral_stream.dart';

/// 一台设备对外声明的能力边界，供控制端决定展示哪些入口。
class DeviceCapability {
  /// 可上报的指标键。
  final List<String> supportedMetrics;

  /// 可执行的命令。
  final List<DeviceCommand> supportedCommands;

  /// 可作为外设提供的角色。
  final List<PeripheralRole> peripheralRoles;

  /// 额外特性标记，如 `fileBrowse`、`clipboard`、`notify`。
  final List<String> features;

  /// 本机期望 / 可接受的音频规范；未声明为 null，协商时保留对端规格。
  final AudioStreamSpec? preferredAudioSpec;

  /// 本机期望 / 可接受的视频规范；未声明为 null，协商时保留对端规格。
  final VideoStreamSpec? preferredVideoSpec;

  /// 本端支持的音频编码集合；空列表表示未声明，协商回落单条偏好规格。
  final List<AudioEncoding> supportedAudioEncodings;

  /// 本端支持的视频编码集合；空列表表示未声明。
  ///
  /// 语义为「本端可以**编码产出**的编码」——发送方向用它决定发什么。
  final List<VideoEncoding> supportedVideoEncodings;

  /// 本端可以**解码显示**的编码集合；空列表表示未声明。
  ///
  /// 收发方向是两件事：能编码不代表能解码（比如只有编码器侧车、没有解码器
  /// 的平台）。对端要往本端推流时看的是这份列表，缺省时回落到
  /// [supportedVideoEncodings]，兼容只声明一份列表的旧版本。
  final List<VideoEncoding> supportedVideoDecodeEncodings;

  const DeviceCapability({
    this.supportedMetrics = const [],
    this.supportedCommands = const [],
    this.peripheralRoles = const [],
    this.features = const [],
    this.preferredAudioSpec,
    this.preferredVideoSpec,
    this.supportedAudioEncodings = const [],
    this.supportedVideoEncodings = const [],
    this.supportedVideoDecodeEncodings = const [],
  });

  /// 实际参与接收协商的解码编码集合：显式声明优先，否则回落编码集合。
  List<VideoEncoding> get decodableVideoEncodings =>
      supportedVideoDecodeEncodings.isNotEmpty
          ? supportedVideoDecodeEncodings
          : supportedVideoEncodings;

  bool supportsCommand(DeviceCommand command) =>
      supportedCommands.contains(command);

  bool supportsFeature(String feature) => features.contains(feature);

  Map<String, dynamic> toJson() => {
        'supportedMetrics': supportedMetrics,
        'supportedCommands': supportedCommands.map((c) => c.name).toList(),
        'peripheralRoles': peripheralRoles.map((r) => r.name).toList(),
        'features': features,
        if (preferredAudioSpec != null)
          'preferredAudioSpec': preferredAudioSpec!.toJson(),
        if (preferredVideoSpec != null)
          'preferredVideoSpec': preferredVideoSpec!.toJson(),
        'supportedAudioEncodings':
            supportedAudioEncodings.map((e) => e.name).toList(),
        'supportedVideoEncodings':
            supportedVideoEncodings.map((e) => e.name).toList(),
        'supportedVideoDecodeEncodings':
            supportedVideoDecodeEncodings.map((e) => e.name).toList(),
      };

  factory DeviceCapability.fromJson(Map<String, dynamic> json) =>
      DeviceCapability(
        supportedMetrics: (json['supportedMetrics'] is List
                ? json['supportedMetrics'] as List
                : const [])
            .whereType<String>()
            .toList(),
        supportedCommands: (json['supportedCommands'] is List
                ? json['supportedCommands'] as List
                : const [])
            .map((e) => decodeEnumOrNull(DeviceCommand.values, e))
            .whereType<DeviceCommand>()
            .toList(),
        peripheralRoles: (json['peripheralRoles'] is List
                ? json['peripheralRoles'] as List
                : const [])
            .map((e) => decodeEnumOrNull(PeripheralRole.values, e))
            .whereType<PeripheralRole>()
            .toList(),
        features:
            (json['features'] is List ? json['features'] as List : const [])
                .whereType<String>()
                .toList(),
        preferredAudioSpec: json['preferredAudioSpec'] is Map
            ? AudioStreamSpec.fromJson(
                (json['preferredAudioSpec'] as Map).cast<String, dynamic>())
            : null,
        preferredVideoSpec: json['preferredVideoSpec'] is Map
            ? VideoStreamSpec.fromJson(
                (json['preferredVideoSpec'] as Map).cast<String, dynamic>())
            : null,
        supportedAudioEncodings: (json['supportedAudioEncodings'] is List
                ? json['supportedAudioEncodings'] as List
                : const [])
            .map((e) => decodeEnumOrNull(AudioEncoding.values, e))
            .whereType<AudioEncoding>()
            .toList(),
        supportedVideoEncodings: (json['supportedVideoEncodings'] is List
                ? json['supportedVideoEncodings'] as List
                : const [])
            .map((e) => decodeEnumOrNull(VideoEncoding.values, e))
            .whereType<VideoEncoding>()
            .toList(),
        supportedVideoDecodeEncodings:
            (json['supportedVideoDecodeEncodings'] is List
                    ? json['supportedVideoDecodeEncodings'] as List
                    : const [])
                .map((e) => decodeEnumOrNull(VideoEncoding.values, e))
                .whereType<VideoEncoding>()
                .toList(),
      );
}
