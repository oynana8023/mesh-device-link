import 'package:flutter/services.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

/// Android 本机采集器：经 MethodChannel 读取系统真实读数，映射为协议模型。
///
/// 读数来源为 Kotlin 侧 `MainActivity.telemetry()`（BatteryManager / ActivityManager）。
/// 平台读不到或未授权的字段直接不返回；进程的 CPU 占用 / 内存占用在未取到
/// 系统读数时记 0，不做估算填充。
class AndroidSensorCollector implements SensorCollector {
  /// 与 Kotlin 侧 `MainActivity.CHANNEL` 保持一致。
  static const MethodChannel _channel = MethodChannel('com.devicemesh/control');

  static const _supportedKeys = [
    'battery.level',
    'battery.temperature',
    'memory.used',
    'memory.available',
  ];

  @override
  List<String> supportedKeys() => const [..._supportedKeys];

  Future<Map<String, dynamic>> _readTelemetry() async {
    try {
      final raw =
          await _channel.invokeMapMethod<String, dynamic>('getTelemetry');
      return raw ?? <String, dynamic>{};
    } on MissingPluginException {
      // 测试 / 无原生插件环境：无系统读数，返回空快照。
      return <String, dynamic>{};
    } on PlatformException {
      return <String, dynamic>{};
    }
  }

  @override
  Future<List<TelemetryMetric>> collect() async {
    final telemetry = await _readTelemetry();
    final metrics = <TelemetryMetric>[];

    final batteryLevel = telemetry['battery.level'];
    if (batteryLevel is num) {
      metrics.add(TelemetryMetric(
        key: 'battery.level',
        value: batteryLevel.toDouble(),
        unit: '%',
        label: '电量',
      ));
    }

    final batteryTemp = telemetry['battery.temperature'];
    if (batteryTemp is num) {
      metrics.add(TelemetryMetric(
        key: 'battery.temperature',
        value: batteryTemp.toDouble(),
        unit: '°C',
        label: '电池温度',
      ));
    }

    final totalMem = telemetry['memory.total'];
    final availMem = telemetry['memory.available'];
    if (totalMem is num && availMem is num) {
      final usedGb = (totalMem - availMem) / (1024 * 1024 * 1024);
      final availGb = availMem / (1024 * 1024 * 1024);
      metrics.add(TelemetryMetric(
        key: 'memory.used',
        value: usedGb,
        unit: 'GB',
        label: '已用内存',
      ));
      metrics.add(TelemetryMetric(
        key: 'memory.available',
        value: availGb,
        unit: 'GB',
        label: '可用内存',
      ));
    }

    return metrics;
  }

  @override
  Future<List<ProcessEntry>> collectProcesses() async {
    final telemetry = await _readTelemetry();
    final raw = telemetry['processes'];
    if (raw is! List) return const [];

    return raw
        .whereType<Map>()
        .map((p) {
          final name = p['name'] as String? ?? '';
          final pid = p['pid'] as int?;
          final foreground = p['foreground'] as bool? ?? false;
          return ProcessEntry(
            name: name,
            pid: pid,
            // 未取到系统 CPU / 内存读数，置 0，不估算。
            cpuPercent: 0,
            memoryMb: 0,
            foreground: foreground,
          );
        })
        .where((p) => p.name.isNotEmpty)
        .toList();
  }

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async {
    // Android 原生侧尚未枚举已连接蓝牙；不编造蓝牙条目，返回空列表。
    return const [];
  }
}
