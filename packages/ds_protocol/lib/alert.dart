import 'enum_decode.dart';

/// 阈值比较符。
enum AlertComparator {
  gt,
  gte,
  lt,
  lte,
  eq,
}

/// 告警级别。
enum AlertLevel {
  info,
  warning,
  critical,
}

/// 端侧告警规则：某指标越过阈值时产生提醒。
class AlertRule {
  final String key;
  final AlertComparator comparator;
  final double threshold;
  final bool enabled;
  final String message;

  /// 同规则冷却时间（毫秒），避免重复刷屏。
  final int cooldownMs;

  const AlertRule({
    required this.key,
    required this.comparator,
    required this.threshold,
    this.enabled = true,
    required this.message,
    this.cooldownMs = 5 * 60 * 1000,
  });

  /// 判断给定读数是否触发规则。
  bool matches(double value) {
    switch (comparator) {
      case AlertComparator.gt:
        return value > threshold;
      case AlertComparator.gte:
        return value >= threshold;
      case AlertComparator.lt:
        return value < threshold;
      case AlertComparator.lte:
        return value <= threshold;
      case AlertComparator.eq:
        return value == threshold;
    }
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'comparator': comparator.name,
        'threshold': threshold,
        'enabled': enabled,
        'message': message,
        'cooldownMs': cooldownMs,
      };

  factory AlertRule.fromJson(Map<String, dynamic> json) => AlertRule(
        key: asStringOrEmpty(json['key']),
        comparator: decodeEnum(
          AlertComparator.values,
          asStringOrNull(json['comparator']),
          AlertComparator.gt,
        ),
        threshold: asNumOr(json['threshold'], 0).toDouble(),
        enabled: asBoolOr(json['enabled'], true),
        message: asStringOrNull(json['message']) ?? '',
        cooldownMs: asNumOr(json['cooldownMs'], 300000).toInt(),
      );
}

/// 一条已触发的告警事件。
class AlertEvent {
  final int timestamp;
  final String deviceId;
  final String key;
  final AlertLevel level;
  final String message;
  final double? value;

  const AlertEvent({
    required this.timestamp,
    required this.deviceId,
    required this.key,
    required this.level,
    required this.message,
    this.value,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'deviceId': deviceId,
        'key': key,
        'level': level.name,
        'message': message,
        'value': value,
      };

  factory AlertEvent.fromJson(Map<String, dynamic> json) => AlertEvent(
        timestamp: asNumOr(json['timestamp'], 0).toInt(),
        deviceId: asStringOrNull(json['deviceId']) ?? '',
        key: asStringOrEmpty(json['key']),
        level: decodeEnum(
          AlertLevel.values,
          asStringOrNull(json['level']),
          AlertLevel.info,
        ),
        message: asStringOrNull(json['message']) ?? '',
        value:
            (json['value'] is num ? (json['value'] as num).toDouble() : null),
      );
}
