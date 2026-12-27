import 'package:flutter/services.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

/// Android 本机采集器：经 MethodChannel 读取系统真实读数，映射为协议模型。
///
/// 读数来源为 Kotlin 侧 `MainActivity.telemetry()`（BatteryManager /
/// ActivityManager / StatFs / TrafficStats / /proc/stat）。平台读不到或未授权
/// 的字段直接不返回；进程的 CPU 占用在未取到系统两次采样读数时记 0，不做估算填充。
class AndroidSensorCollector implements SensorCollector {
  /// 与 Kotlin 侧 `MainActivity.CHANNEL` 保持一致；测试可注入 mock messenger 通道。
  final MethodChannel _channel;

  AndroidSensorCollector({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.devicemesh/control');

  static const _supportedKeys = [
    'battery.level',
    'battery.temperature',
    'memory.used',
    'memory.available',
    'cpu.usage',
    'cpu.frequency',
    'storage.used',
    'storage.total',
    'network.up',
    'network.down',
    'audio.volume',
    'display.brightness',
    'cpu.temperature',
    'gpu.temperature',
    'mainboard.temperature',
    'system.voltage',
    'system.current',
    'battery.power',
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

    final cpuUsage = telemetry['cpu.usage'];
    if (cpuUsage is num) {
      metrics.add(TelemetryMetric(
        key: 'cpu.usage',
        value: cpuUsage.toDouble(),
        unit: '%',
        label: 'CPU 占用',
      ));
    }

    final cpuFreq = telemetry['cpu.frequency'];
    if (cpuFreq is num) {
      metrics.add(TelemetryMetric(
        key: 'cpu.frequency',
        value: cpuFreq.toDouble(),
        unit: 'MHz',
        label: 'CPU 频率',
      ));
    }

    final storageTotal = telemetry['storage.total'];
    final storageUsed = telemetry['storage.used'];
    if (storageTotal is num) {
      metrics.add(TelemetryMetric(
        key: 'storage.total',
        value: storageTotal.toDouble(),
        unit: 'GB',
        label: '存储总容量',
      ));
    }
    if (storageUsed is num) {
      metrics.add(TelemetryMetric(
        key: 'storage.used',
        value: storageUsed.toDouble(),
        unit: 'GB',
        label: '已用存储',
      ));
    }

    final netDown = telemetry['network.down'];
    if (netDown is num) {
      metrics.add(TelemetryMetric(
        key: 'network.down',
        value: netDown.toDouble(),
        unit: 'KB/s',
        label: '下行速率',
      ));
    }
    final netUp = telemetry['network.up'];
    if (netUp is num) {
      metrics.add(TelemetryMetric(
        key: 'network.up',
        value: netUp.toDouble(),
        unit: 'KB/s',
        label: '上行速率',
      ));
    }

    final volume = telemetry['audio.volume'];
    if (volume is num) {
      metrics.add(TelemetryMetric(
        key: 'audio.volume',
        value: volume.toDouble(),
        unit: '%',
        label: '音量',
      ));
    }

    final brightness = telemetry['display.brightness'];
    if (brightness is num) {
      metrics.add(TelemetryMetric(
        key: 'display.brightness',
        value: brightness.toDouble(),
        unit: '%',
        label: '亮度',
      ));
    }

    final cpuTemp = telemetry['cpu.temperature'];
    if (cpuTemp is num) {
      metrics.add(TelemetryMetric(
        key: 'cpu.temperature',
        value: cpuTemp.toDouble(),
        unit: '°C',
        label: 'CPU 温度',
      ));
    }

    final gpuTemp = telemetry['gpu.temperature'];
    if (gpuTemp is num) {
      metrics.add(TelemetryMetric(
        key: 'gpu.temperature',
        value: gpuTemp.toDouble(),
        unit: '°C',
        label: 'GPU 温度',
      ));
    }

    final boardTemp = telemetry['mainboard.temperature'];
    if (boardTemp is num) {
      metrics.add(TelemetryMetric(
        key: 'mainboard.temperature',
        value: boardTemp.toDouble(),
        unit: '°C',
        label: '主板温度',
      ));
    }

    final voltage = telemetry['system.voltage'];
    if (voltage is num) {
      metrics.add(TelemetryMetric(
        key: 'system.voltage',
        value: voltage.toDouble(),
        unit: 'V',
        label: '电压',
      ));
    }

    final current = telemetry['system.current'];
    if (current is num) {
      metrics.add(TelemetryMetric(
        key: 'system.current',
        value: current.toDouble(),
        unit: 'A',
        label: '电流',
      ));
    }

    final power = telemetry['battery.power'];
    if (power is num) {
      metrics.add(TelemetryMetric(
        key: 'battery.power',
        value: power.toDouble(),
        unit: 'W',
        label: '实时功耗',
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
          final memoryMb = asNumOr(p['memoryMb'], 0).toDouble();
          final packageName = asStringOrNull(p['packageName']);
          return ProcessEntry(
            name: name,
            pid: pid,
            // 未取到系统 CPU 两次采样读数，置 0，不估算。
            cpuPercent: 0,
            memoryMb: memoryMb,
            foreground: foreground,
            packageName: packageName,
          );
        })
        .where((p) => p.name.isNotEmpty)
        .toList();
  }

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async {
    List<dynamic> raw;
    try {
      raw =
          await _channel.invokeListMethod<dynamic>('getBluetooth') ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }

    return raw
        .whereType<Map>()
        .map((p) {
          final name = asStringOrEmpty(p['name']);
          final address = asStringOrEmpty(p['address']);
          final kind = _kindFromString(asStringOrNull(p['kind']));
          final connected = asBoolOr(p['connected'], false);
          final batteryPercent = p['batteryPercent'] is num
              ? (p['batteryPercent'] as num).toInt()
              : null;
          return BluetoothDevice(
            name: name,
            address: address,
            kind: kind,
            connected: connected,
            batteryPercent: batteryPercent,
          );
        })
        .where((d) => d.address.isNotEmpty)
        .toList();
  }

  @override
  Future<List<DeviceNotification>> collectNotifications() async {
    List<dynamic> raw;
    try {
      raw =
          await _channel.invokeListMethod<dynamic>('getActiveNotifications') ??
              const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
    return raw
        .whereType<Map>()
        .map((p) => DeviceNotification(
              timestamp: asNumOr(p['timestamp'], 0).toInt(),
              deviceId: '',
              appName: asStringOrNull(p['appName']) ?? '',
              title: asStringOrNull(p['title']) ?? '',
              body: asStringOrNull(p['body']) ?? '',
              kind: _notificationKind(asStringOrNull(p['kind'])),
            ))
        .toList();
  }

  @override
  Future<ClipboardEntry?> collectClipboard() async {
    Map<String, dynamic>? raw;
    try {
      raw = await _channel.invokeMapMethod<String, dynamic>('getClipboard');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    if (raw == null) return null;
    final text = asStringOrNull(raw['text']);
    final uri = asStringOrNull(raw['uri']);
    if (text == null && uri == null) return null;
    return ClipboardEntry(
      timestamp: asNumOr(raw['timestamp'], 0).toInt(),
      deviceId: '',
      kind: _clipboardKind(text, uri),
      text: text,
      imageRef: uri,
      preview: text ?? uri,
    );
  }

  @override
  Future<MediaState?> collectMediaState() async {
    Map<String, dynamic>? raw;
    try {
      raw = await _channel.invokeMapMethod<String, dynamic>('getMediaState');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
    if (raw == null) return null;
    return MediaState(
      playing: asBoolOr(raw['playing'], false),
      title: asStringOrNull(raw['title']),
      artist: asStringOrNull(raw['artist']),
      hasNext: asBoolOr(raw['hasNext'], false),
      hasPrevious: asBoolOr(raw['hasPrevious'], false),
      positionMs:
          raw['positionMs'] is num ? (raw['positionMs'] as num).toInt() : null,
      durationMs:
          raw['durationMs'] is num ? (raw['durationMs'] as num).toInt() : null,
      muted: asBoolOr(raw['muted'], false),
    );
  }

  @override
  Future<SystemSummary> collectSummary() async {
    final telemetry = await _readTelemetry();
    final uptime = telemetry['system.uptime'];
    return SystemSummary(
      uptimeMs: uptime is num ? uptime.toInt() : 0,
    );
  }

  BluetoothKind _kindFromString(String? raw) {
    switch (raw) {
      case 'headset':
        return BluetoothKind.headset;
      case 'speaker':
        return BluetoothKind.speaker;
      case 'input':
        return BluetoothKind.input;
      case 'other':
        return BluetoothKind.other;
      default:
        return BluetoothKind.unknown;
    }
  }

  NotificationKind _notificationKind(String? raw) {
    switch (raw) {
      case 'message':
        return NotificationKind.message;
      case 'call':
        return NotificationKind.call;
      case 'alert':
        return NotificationKind.alert;
      case 'media':
        return NotificationKind.media;
      default:
        return NotificationKind.other;
    }
  }

  ClipboardKind _clipboardKind(String? text, String? uri) {
    if (uri != null && uri.isNotEmpty) return ClipboardKind.image;
    if (text != null &&
        (text.startsWith('http://') || text.startsWith('https://'))) {
      return ClipboardKind.link;
    }
    if (text != null) return ClipboardKind.text;
    return ClipboardKind.unknown;
  }
}
