import 'package:flutter/services.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

/// Windows 本机采集器：经 MethodChannel 读取系统真实读数，映射为协议模型。
///
/// 与 Android 侧同构：原生侧车尚未实现的读数直接不返回，进程的 CPU / 内存
/// 占用在未取到系统读数时记 0，不做估算填充。通道不可用（未注册原生插件）
/// 时返回空快照，不编造指标。
class DesktopSensorCollector implements SensorCollector {
  /// 与原生侧车通道名保持一致。
  static const MethodChannel _channel = MethodChannel('com.devicemesh/control');

  static const _supportedKeys = [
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
      return <String, dynamic>{};
    } on PlatformException {
      return <String, dynamic>{};
    }
  }

  @override
  Future<List<TelemetryMetric>> collect() async {
    final telemetry = await _readTelemetry();
    final metrics = <TelemetryMetric>[];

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
          final name = asStringOrEmpty(p['name']);
          final pid = p['pid'] is num ? (p['pid'] as num).toInt() : null;
          final foreground = asBoolOr(p['foreground'], false);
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
    // Windows 原生侧尚未枚举已连接蓝牙；不编造蓝牙条目，返回空列表。
    return const [];
  }

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;
}
