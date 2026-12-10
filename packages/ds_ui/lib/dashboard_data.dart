/// 看板展示用数据模型（与协议层解耦，便于双端复用）。
import 'package:material_ui/material_ui.dart';

/// 单条指标卡片数据。
class MetricData {
  final String label;
  final String value;
  final String? unit;
  final IconData? icon;
  final Color? accent;

  /// 占用比例（0–1）；null 不显示进度条。
  final double? ratio;

  final String? subtitle;

  const MetricData({
    required this.label,
    required this.value,
    this.unit,
    this.icon,
    this.accent,
    this.ratio,
    this.subtitle,
  });
}

/// 进程条目展示数据。
class ProcessData {
  final String name;
  final int? pid;
  final double cpuPercent;
  final double memoryMb;
  final bool foreground;
  final String? packageName;

  const ProcessData({
    required this.name,
    this.pid,
    this.cpuPercent = 0,
    this.memoryMb = 0,
    this.foreground = false,
    this.packageName,
  });
}

/// 对端设备展示数据。
class PeerData {
  final String name;
  final String deviceId;
  final bool online;
  final String? channel;

  const PeerData({
    required this.name,
    required this.deviceId,
    this.online = false,
    this.channel,
  });
}

/// 已连接蓝牙 / 外设展示数据。
class BluetoothData {
  final String name;
  final String kind;
  final bool connected;
  final int? batteryPercent;

  const BluetoothData({
    required this.name,
    this.kind = '其他',
    this.connected = false,
    this.batteryPercent,
  });
}
