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
    buffer.addMetrics(
        [const TelemetryMetric(key: 'cpu.usage', value: 10)], 1);
    buffer.clear();
    expect(buffer.series('cpu.usage').points, isEmpty);
  });
}
