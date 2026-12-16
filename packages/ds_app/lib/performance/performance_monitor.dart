/// 性能样本：启动耗时、UI 帧率、常驻内存。
///
/// 任一维度未采集到则为 null；禁止用估算值填充未读数，面板按空态展示。
class PerformanceSample {
  /// 从进程启动到首帧 / 就绪的耗时（毫秒）；未计时为 null。
  final int? startupMs;

  /// 采样窗口内 UI 帧率（fps）；未采集为 null。
  final double? fps;

  /// 常驻内存（Mb）；未采集为 null。
  final double? memoryMb;

  /// 采样时间（Unix 毫秒）。
  final int timestampMs;

  /// 来源标签（如 `mobile` / `desktop`）。
  final String source;

  const PerformanceSample({
    this.startupMs,
    this.fps,
    this.memoryMb,
    this.timestampMs = 0,
    this.source = 'unknown',
  });
}

/// 性能采样器接口：实现类在真机 / 平台侧读取帧率与内存。
///
/// 默认空实现返回 null 读数；Dart 侧无直接内存 / 帧频读数时保持空态，
/// 不伪造指标。真机接入后提供实现并注入监控。
abstract class PerformanceSampler {
  PerformanceSample sample();
}

/// 空采样器兜底：所有维度均为 null，不抛错。
class NullPerformanceSampler implements PerformanceSampler {
  const NullPerformanceSampler();

  @override
  PerformanceSample sample() => const PerformanceSample();
}

/// 性能基线内存缓冲：保留最近 [capacity] 个样本，供回归对比与面板展示。
///
/// 仅存内存、不上报云端；监控后端接入后可在通道侧消费这些样本。
class PerformanceMonitor {
  /// 保留样本数上限。
  final int capacity;

  final List<PerformanceSample> _samples = [];

  PerformanceMonitor({int capacity = 60})
      : capacity = capacity < 1 ? 1 : capacity;

  /// 样本只读视图，最新在后。
  List<PerformanceSample> get samples => List.unmodifiable(_samples);

  /// 记录一条样本；超容量淘汰最旧（头部）。
  void record(PerformanceSample sample) {
    _samples.add(sample);
    while (_samples.length > capacity) {
      _samples.removeAt(0);
    }
  }

  /// 启动计时表：由 app 层在就绪时刻读取 `elapsedMilliseconds` 作为启动耗时。
  Stopwatch startStartupWatch() => Stopwatch()..start();

  /// 清空全部样本。
  void clear() => _samples.clear();
}
