import 'package:flutter_test/flutter_test.dart';
import 'package:ds_sensor/ds_sensor.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  test('采样写入历史序列并按容量淘汰旧点', () {
    final buffer = TelemetryHistoryBuffer(capacity: 3);
    final metrics = (double v) => [TelemetryMetric(key: 'cpu.usage', value: v)];

    buffer.addMetrics(metrics(10), 1);
    buffer.addMetrics(metrics(20), 2);
    buffer.addMetrics(metrics(30), 3);
    buffer.addMetrics(metrics(40), 4);

    final series = buffer.series('cpu.usage');
    expect(series.values, [20, 30, 40]);
  });

  test('未采集的键返回空序列', () {
    final buffer = TelemetryHistoryBuffer();
    expect(buffer.series('gpu.usage').points, isEmpty);
  });

  test('clear 清空全部历史', () {
    final buffer = TelemetryHistoryBuffer();
    buffer.addMetrics([const TelemetryMetric(key: 'cpu.usage', value: 10)], 1);
    buffer.clear();
    expect(buffer.series('cpu.usage').points, isEmpty);
  });

  test('多指标键各自独立保留，seriesFor 排除空键', () {
    final buffer = TelemetryHistoryBuffer(capacity: 5);
    buffer.addMetrics([const TelemetryMetric(key: 'cpu', value: 10)], 1);
    buffer.addMetrics([const TelemetryMetric(key: 'cpu', value: 11)], 2);
    buffer.addMetrics([const TelemetryMetric(key: 'mem', value: 40)], 3);

    final all = buffer.seriesFor(const ['cpu', 'mem', 'gpu']);
    expect(all.map((s) => s.key), ['cpu', 'mem']);
    expect(all.first.values, [10, 11]);
    expect(buffer.series('gpu').points, isEmpty);
  });

  test('同键采样不超过容量，保留最新点', () {
    final buffer = TelemetryHistoryBuffer(capacity: 3);
    for (var i = 1; i <= 5; i++) {
      buffer.addMetrics([TelemetryMetric(key: 'cpu', value: i.toDouble())], i);
    }
    final series = buffer.series('cpu');
    expect(series.points.length, 3);
    expect(series.values, [3, 4, 5]);
  });

  test('返回序列不可被外部修改', () {
    final buffer = TelemetryHistoryBuffer();
    buffer.addMetrics([const TelemetryMetric(key: 'cpu', value: 10)], 1);
    final series = buffer.series('cpu');
    expect(
      () => series.points.add(const HistoryPoint(timestamp: 2, value: 99)),
      throwsUnsupportedError,
    );
  });

  test('容量传 0 / 负值归一为 1，仍只保留最新点', () {
    final buffer = TelemetryHistoryBuffer(capacity: 0);
    for (var i = 1; i <= 4; i++) {
      buffer.addMetrics([TelemetryMetric(key: 'cpu', value: i.toDouble())], i);
    }
    final series = buffer.series('cpu');
    expect(series.points.length, 1);
    expect(series.values, [4]);
  });
}
