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

  const DeviceCapability({
    this.supportedMetrics = const [],
    this.supportedCommands = const [],
    this.peripheralRoles = const [],
    this.features = const [],
    this.preferredAudioSpec,
    this.preferredVideoSpec,
  });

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
        preferredAudioSpec: json['preferredAudioSpec'] is Map<String, dynamic>
            ? AudioStreamSpec.fromJson(
                json['preferredAudioSpec'] as Map<String, dynamic>)
            : null,
        preferredVideoSpec: json['preferredVideoSpec'] is Map<String, dynamic>
            ? VideoStreamSpec.fromJson(
                json['preferredVideoSpec'] as Map<String, dynamic>)
            : null,
      );
}
