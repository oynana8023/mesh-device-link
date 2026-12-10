import 'command.dart';
import 'enum_decode.dart';
import 'peripheral.dart';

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

  const DeviceCapability({
    this.supportedMetrics = const [],
    this.supportedCommands = const [],
    this.peripheralRoles = const [],
    this.features = const [],
  });

  bool supportsCommand(DeviceCommand command) =>
      supportedCommands.contains(command);

  bool supportsFeature(String feature) => features.contains(feature);

  Map<String, dynamic> toJson() => {
        'supportedMetrics': supportedMetrics,
        'supportedCommands': supportedCommands.map((c) => c.name).toList(),
        'peripheralRoles': peripheralRoles.map((r) => r.name).toList(),
        'features': features,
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
      );
}
