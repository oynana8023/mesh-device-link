import 'enum_decode.dart';

/// 单条遥测指标。
///
/// 平台不支持的指标不上报；禁止用估算值伪装真实读数。
class TelemetryMetric {
  /// 指标键，如 `cpu.usage`、`gpu.temperature`、`battery.level`。
  final String key;

  /// 数值读数。
  final double value;

  /// 单位，如 `%`、`°C`、`rpm`、`W`。
  final String? unit;

  /// 可读标签，如 "CPU 占用"。
  final String? label;

  const TelemetryMetric({
    required this.key,
    required this.value,
    this.unit,
    this.label,
  });

  Map<String, dynamic> toJson() => {
        'key': key,
        'value': value,
        'unit': unit,
        'label': label,
      };

  factory TelemetryMetric.fromJson(Map<String, dynamic> json) =>
      TelemetryMetric(
        key: asStringOrEmpty(json['key']),
        value: asNumOr(json['value'], 0).toDouble(),
        unit: asStringOrNull(json['unit']),
        label: asStringOrNull(json['label']),
      );
}

/// 遥测上报信封（被控端 → 控制端）。
class TelemetryPacket {
  final String deviceId;

  /// Unix 毫秒时间戳。
  final int timestamp;
  final List<TelemetryMetric> metrics;

  const TelemetryPacket({
    required this.deviceId,
    required this.timestamp,
    required this.metrics,
  });

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'timestamp': timestamp,
        'metrics': metrics.map((m) => m.toJson()).toList(),
      };

  factory TelemetryPacket.fromJson(Map<String, dynamic> json) =>
      TelemetryPacket(
        deviceId: asStringOrEmpty(json['deviceId']),
        timestamp: asNonNegativeInt(json['timestamp'], 0),
        metrics: (json['metrics'] is List ? json['metrics'] as List : const [])
            .whereType<Map>()
            .map((e) => TelemetryMetric.fromJson(e.cast<String, dynamic>()))
            .toList(),
      );
}
