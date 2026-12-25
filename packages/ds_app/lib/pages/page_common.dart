import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';

/// 指标键 → 图标（概览指标卡 / 趋势曲线共用）。
IconData metricIcon(String key) {
  if (key.contains('temperature')) return Icons.thermostat;
  if (key.contains('voltage')) return Icons.electrical_services;
  if (key.contains('power') ||
      key.contains('watt') ||
      key.contains('consumption')) {
    return Icons.bolt;
  }
  if (key.startsWith('cpu')) return Icons.memory;
  if (key.startsWith('gpu')) return Icons.graphic_eq;
  if (key.startsWith('memory')) return Icons.storage;
  if (key.startsWith('fan')) return Icons.rotate_right;
  if (key.startsWith('battery')) return Icons.battery_full;
  if (key.contains('disk') || key.contains('storage')) return Icons.sd_storage;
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

/// 字节容量 → 可读容量（B/KB/MB/GB/TB，1024 进制）；null / 非正数返回空串。
String formatBytes(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final text = unit == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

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

/// 回执 → 可读提示文案：按错误码走本地字典；成功返回 null（不弹提示）。
///
/// 固定前缀在 app 层翻译，原始 `message` 作为参数细节透传；control 层
/// 不再产出面向用户的中文前缀。
String? receiptToast(AppStringsDictionary strings, CommandReceipt receipt) {
  if (receipt.success) return null;
  final code = receipt.errorCode ?? '';
  final detail = receipt.message ?? '';
  switch (code) {
    case CommandError.timeout:
      return strings.cmdTimeout;
    case CommandError.denied:
      return strings.cmdDenied;
    case CommandError.unsupported:
      return strings.cmdUnsupported;
    case CommandError.invalidArg:
      return detail.isEmpty
          ? strings.receiptFail
          : strings.cmdInvalidArg(detail);
    case CommandError.failed:
    default:
      return detail.isEmpty ? strings.receiptFail : strings.cmdFail(detail);
  }
}
