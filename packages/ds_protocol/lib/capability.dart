import 'command.dart';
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
        supportedMetrics: (json['supportedMetrics'] as List? ?? [])
            .map((e) => e as String)
            .toList(),
        supportedCommands: (json['supportedCommands'] as List? ?? [])
            .map((e) => DeviceCommand.values.byName(e as String))
            .toList(),
        peripheralRoles: (json['peripheralRoles'] as List? ?? [])
            .map((e) => PeripheralRole.values.byName(e as String))
            .toList(),
        features:
            (json['features'] as List? ?? []).map((e) => e as String).toList(),
      );
}
