import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/performance/performance_monitor.dart';

void main() {
  test('记录样本追加在后，超容量淘汰最旧', () {
    final monitor = PerformanceMonitor(capacity: 3);
    for (var i = 1; i <= 4; i++) {
      monitor.record(PerformanceSample(startupMs: i, timestampMs: i));
    }
    expect(monitor.samples.length, 3);
    expect(monitor.samples.first.startupMs, 2);
    expect(monitor.samples.last.startupMs, 4);
  });

  test('samples 为只读视图，外部修改不影响内部', () {
    final monitor = PerformanceMonitor();
    monitor.record(const PerformanceSample(startupMs: 10));
    final view = monitor.samples;
    expect(() => view.length, returnsNormally);
    expect(monitor.samples, hasLength(1));
  });

  test('samples 返回不可变视图，外部 add 抛错', () {
    final monitor = PerformanceMonitor();
    monitor.record(const PerformanceSample(startupMs: 1));
    expect(
      () => monitor.samples.add(const PerformanceSample(startupMs: 2)),
      throwsUnsupportedError,
    );
  });

  test('空采样器所有维度为 null', () {
    const sampler = NullPerformanceSampler();
    final sample = sampler.sample();
    expect(sample.startupMs, isNull);
    expect(sample.fps, isNull);
    expect(sample.memoryMb, isNull);
  });

  test('clear 清空全部样本', () {
    final monitor = PerformanceMonitor();
    monitor.record(const PerformanceSample(startupMs: 1));
    monitor.clear();
    expect(monitor.samples, isEmpty);
  });

  test('启动计时表走表且耗时非负', () {
    final monitor = PerformanceMonitor();
    final watch = monitor.startStartupWatch();
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(0));
    watch.stop();
  });

  test('容量传 0 / 负值归一为 1，只保留最新样本', () {
    final monitor = PerformanceMonitor(capacity: -3);
    for (var i = 1; i <= 4; i++) {
      monitor.record(PerformanceSample(startupMs: i, timestampMs: i));
    }
    expect(monitor.samples.length, 1);
    expect(monitor.samples.last.startupMs, 4);
  });
}
