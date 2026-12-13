import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';

/// 指标键 → 图标（概览指标卡 / 趋势曲线共用）。
IconData metricIcon(String key) {
  if (key.startsWith('cpu')) return Icons.memory;
  if (key.startsWith('gpu')) return Icons.graphic_eq;
  if (key.startsWith('memory')) return Icons.storage;
  if (key.startsWith('fan')) return Icons.rotate_right;
  if (key.startsWith('battery')) return Icons.battery_full;
  if (key.contains('disk') || key.contains('storage')) return Icons.sd_storage;
  if (key.contains('temperature')) return Icons.thermostat;
  if (key.startsWith('network')) return Icons.wifi;
  if (key.startsWith('power')) return Icons.bolt;
  return Icons.insights;
}

/// 指标键 → 强调色。
Color metricAccent(String key) {
  if (key.startsWith('cpu')) return DSTheme.primary;
  if (key.startsWith('gpu')) return DSTheme.lavender;
  if (key.startsWith('memory')) return DSTheme.mint;
  if (key.startsWith('fan')) return DSTheme.peach;
  if (key.startsWith('battery')) return DSTheme.success;
  return DSTheme.seedColor;
}

/// 指标数值格式化：整数不带小数，其余保留一位。
String formatValue(double value) => value.truncateToDouble() == value
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

/// 运行时长（毫秒）→ 可读文案；不足 1 小时按分钟，否则按小时 + 分。
String formatUptime(int ms, AppStringsDictionary strings) {
  final minutes = ms ~/ 60000;
  if (minutes < 60) return strings.runtimeMinutes(minutes);
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return strings.runtimeHours(hours, rest);
}

/// 设备类型 → 列表图标。
IconData typeIcon(DeviceType type) => switch (type) {
      DeviceType.windows => Icons.desktop_windows_outlined,
      DeviceType.android => Icons.smartphone_outlined,
      DeviceType.unknown => Icons.devices_outlined,
    };
