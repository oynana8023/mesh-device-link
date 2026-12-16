import 'package:ds_protocol/ds_protocol.dart';

/// 端侧短时历史环形缓冲：按指标键保留最近 [capacity] 个采样点。
///
/// 只在本机内存保留，不落盘、不上传云端；用于看板趋势曲线。
/// 平台读不到的指标不会进入缓冲，不补估算点。
class TelemetryHistoryBuffer {
  /// 每个指标键保留的最大样本数。
  final int capacity;

  final Map<String, List<HistoryPoint>> _buffer = {};

  TelemetryHistoryBuffer({int capacity = 60})
      : capacity = capacity < 1 ? 1 : capacity;

  /// 把一次采集快照写入对应指标键。
  void addMetrics(Iterable<TelemetryMetric> metrics, int timestamp) {
    for (final metric in metrics) {
      final list = _buffer.putIfAbsent(metric.key, () => []);
      list.add(HistoryPoint(timestamp: timestamp, value: metric.value));
      if (list.length > capacity) {
        list.removeAt(0);
      }
    }
  }

  /// 取某指标键的历史序列；空序列返回空 [HistorySeries]。
  HistorySeries series(String key, {String? label, String? unit}) {
    final points = List<HistoryPoint>.unmodifiable(_buffer[key] ?? const []);
    return HistorySeries(
      key: key,
      label: label,
      unit: unit,
      points: points,
    );
  }

  /// 批量取多个指标键的序列，仅返回已有样本的键。
  List<HistorySeries> seriesFor(Iterable<String> keys) {
    final result = <HistorySeries>[];
    for (final key in keys) {
      if (_buffer.containsKey(key) && _buffer[key]!.isNotEmpty) {
        result.add(series(key));
      }
    }
    return result;
  }

  /// 清空全部历史。
  void clear() => _buffer.clear();
}
