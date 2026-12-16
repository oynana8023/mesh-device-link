/// 历史采样：端侧环形缓冲中的一个数据点。
import 'enum_decode.dart';

class HistoryPoint {
  /// Unix 毫秒时间戳。
  final int timestamp;

  /// 指标读数。
  final double value;

  const HistoryPoint({required this.timestamp, required this.value});

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'value': value,
      };

  factory HistoryPoint.fromJson(Map<String, dynamic> json) => HistoryPoint(
        timestamp: asNonNegativeInt(json['timestamp'], 0),
        value: asNumOr(json['value'], 0).toDouble(),
      );
}

/// 某一指标的短时历史序列，用于趋势曲线。
///
/// 序列只保留端侧环形缓冲内的最近样本，不上传云端长期存储。
class HistorySeries {
  /// 指标键，与遥测键一致。
  final String key;

  /// 可读标签。
  final String? label;

  /// 单位。
  final String? unit;

  final List<HistoryPoint> points;

  const HistorySeries({
    required this.key,
    this.label,
    this.unit,
    this.points = const [],
  });

  /// 仅数值序列，供折线图直接绘制。
  List<double> get values => points.map((p) => p.value).toList();

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'unit': unit,
        'points': points.map((p) => p.toJson()).toList(),
      };

  factory HistorySeries.fromJson(Map<String, dynamic> json) => HistorySeries(
        key: asStringOrNull(json['key']) ?? '',
        label: asStringOrNull(json['label']),
        unit: asStringOrNull(json['unit']),
        points: (json['points'] is List ? json['points'] as List : const [])
            .whereType<Map>()
            .map((e) => HistoryPoint.fromJson(e.cast<String, dynamic>()))
            .toList(),
      );
}
