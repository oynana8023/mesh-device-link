import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

/// 遥测采集子域：按对端聚合的指标读数、已见标记、进程列表、蓝牙设备
/// 与短时历史缓冲。
///
/// 从 `MeshRepository` 抽出的第五批子域：仓库门面只保留转发，
/// 采集读数的写入、查询与对端清理内聚在此。历史缓冲仅存内存，不落盘。
class TelemetryStore {
  final Map<String, List<TelemetryMetric>> _metrics = {};
  final Set<String> _telemetrySeen = {};
  final Map<String, List<ProcessEntry>> _processes = {};
  final Map<String, List<BluetoothDevice>> _bluetooth = {};
  final Map<String, TelemetryHistoryBuffer> _history = {};

  /// 某对端最近一次上报的指标读数；无则空列表。
  List<TelemetryMetric> metricsOf(String peerId) =>
      List.unmodifiable(_metrics[peerId] ?? const []);

  /// 取某对端最近一次某指标读数；未上报该键返回 null。
  double? metricValueOf(String peerId, String key) {
    for (final m in _metrics[peerId] ?? const <TelemetryMetric>[]) {
      if (m.key == key) return m.value;
    }
    return null;
  }

  /// 该设备是否曾上报过遥测帧（区分"未收到帧"与"对端暂无读数"）。
  bool hasTelemetrySeen(String peerId) => _telemetrySeen.contains(peerId);

  /// 某对端进程列表；无则空列表。
  List<ProcessEntry> processesOf(String peerId) =>
      List.unmodifiable(_processes[peerId] ?? const []);

  /// 某对端蓝牙设备列表；无则空列表。
  List<BluetoothDevice> bluetoothOf(String peerId) =>
      List.unmodifiable(_bluetooth[peerId] ?? const []);

  /// 取某指标键在某对端的历史序列；空序列返回空 [HistorySeries]。
  HistorySeries seriesOf(String peerId, String key) =>
      _history[peerId]?.series(key) ?? HistorySeries(key: key);

  /// 推送一条遥测快照：写入指标、标记已见并追加短时历史缓冲。
  void pushTelemetry(TelemetryPacket packet) {
    _metrics[packet.deviceId] = packet.metrics;
    _telemetrySeen.add(packet.deviceId);
    final buffer =
        _history.putIfAbsent(packet.deviceId, () => TelemetryHistoryBuffer());
    buffer.addMetrics(packet.metrics, packet.timestamp);
  }

  /// 用命令回执里的读数就地更新单个指标（不走 5s 轮询）。
  ///
  /// 音量 / 亮度这类「我刚设成多少」的值，对端在回执里直接给出来了；
  /// 等下一帧遥测才刷新会让滑块和真实状态错开好几秒。
  /// 只替换同键读数，其余指标与历史缓冲保持不动。
  void mergeMetric(String peerId, String key, double value, {String? unit}) {
    // 上报进来的列表可能是不可修改视图，一律复制一份再改。
    final list = List<TelemetryMetric>.of(_metrics[peerId] ?? const []);
    final index = list.indexWhere((m) => m.key == key);
    final merged = TelemetryMetric(
      key: key,
      value: value,
      unit: unit ?? (index >= 0 ? list[index].unit : null),
      label: index >= 0 ? list[index].label : null,
    );
    if (index >= 0) {
      list[index] = merged;
    } else {
      list.add(merged);
    }
    _metrics[peerId] = list;
    final buffer = _history.putIfAbsent(peerId, () => TelemetryHistoryBuffer());
    buffer.addMetrics([merged], DateTime.now().millisecondsSinceEpoch);
  }

  /// 整体替换某对端的进程列表。
  void replaceProcesses(String peerId, List<ProcessEntry> processes) {
    _processes[peerId] = List.unmodifiable(processes);
  }

  /// 整体替换某对端的蓝牙设备列表。
  void replaceBluetooth(String peerId, List<BluetoothDevice> devices) {
    _bluetooth[peerId] = List.unmodifiable(devices);
  }

  /// 移除某对端的全部遥测缓存。
  void removePeer(String peerId) {
    _metrics.remove(peerId);
    _telemetrySeen.remove(peerId);
    _processes.remove(peerId);
    _bluetooth.remove(peerId);
    _history.remove(peerId);
  }
}
