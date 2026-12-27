import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  group('指标数值格式化', () {
    test('整数不带小数，非整数保留一位', () {
      expect(formatValue(5.0), '5');
      expect(formatValue(0.0), '0');
      expect(formatValue(5.5), '5.5');
      expect(formatValue(12.3), '12.3');
    });
  });

  group('指标键 → 图标 / 强调色映射', () {
    test('已知键映射到对应图标，未知键回落 insights', () {
      expect(metricIcon('cpu.usage'), Icons.memory);
      expect(metricIcon('gpu.usage'), Icons.graphic_eq);
      expect(metricIcon('memory.used'), Icons.storage);
      expect(metricIcon('fan.speed'), Icons.rotate_right);
      expect(metricIcon('battery.level'), Icons.battery_full);
      expect(metricIcon('disk.usage'), Icons.sd_storage);
      expect(metricIcon('cpu.temperature'), Icons.thermostat);
      expect(metricIcon('battery.temperature'), Icons.thermostat);
      expect(metricIcon('gpu.temperature'), Icons.thermostat);
      expect(metricIcon('network.rx'), Icons.wifi);
      expect(metricIcon('cpu.voltage'), Icons.electrical_services);
      expect(metricIcon('cpu.power'), Icons.bolt);
      expect(metricIcon('power.state'), Icons.bolt);
      expect(metricIcon('unknown.key'), Icons.insights);
    });

    test('已知键映射到对应强调色，未知键回落 seedColor', () {
      expect(metricAccent('cpu.usage'), DSTheme.primary);
      expect(metricAccent('gpu.usage'), DSTheme.lavender);
      expect(metricAccent('memory.used'), DSTheme.mint);
      expect(metricAccent('fan.speed'), DSTheme.peach);
      expect(metricAccent('battery.level'), DSTheme.success);
      expect(metricAccent('storage.used'), DSTheme.warning);
      expect(metricAccent('display.brightness'), DSTheme.warning);
      expect(metricAccent('unknown.key'), DSTheme.seedColor);
    });
  });

  group('设备类型 → 列表图标', () {
    test('windows / android / unknown 各自映射', () {
      expect(typeIcon(DeviceType.windows), Icons.desktop_windows_outlined);
      expect(typeIcon(DeviceType.android), Icons.smartphone_outlined);
      expect(typeIcon(DeviceType.unknown), Icons.devices_outlined);
    });
  });

  group('运行时长格式化', () {
    const zh = AppStringsDictionary(AppLocale.zh);
    test('不足 60 分钟按分钟，达 60 按小时+分，含边界', () {
      expect(formatUptime(30 * 60000, zh), '运行 30 分钟');
      expect(formatUptime(59 * 60000, zh), '运行 59 分钟');
      expect(formatUptime(60 * 60000, zh), '运行 1 小时 0 分');
      expect(formatUptime(135 * 60000, zh), '运行 2 小时 15 分');
    });
  });

  group('容量字节格式化', () {
    test('null / 0 / 非正数返回空串', () {
      expect(formatBytes(null), '');
      expect(formatBytes(0), '');
      expect(formatBytes(-1024), '');
    });

    test('按 1024 进制换算到 B/KB/GB，保留一位小数', () {
      expect(formatBytes(1023), '1023 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(1073741824), '1.0 GB');
      expect(formatBytes(8589934592), '8.0 GB');
    });
  });

  group('回执提示文案 receiptToast', () {
    const zh = AppStringsDictionary(AppLocale.zh);
    test('成功回执返回 null', () {
      expect(receiptToast(zh, CommandReceipt.ok()), isNull);
    });

    test('错误码映射到对应字典文案，细节透传', () {
      expect(receiptToast(zh, CommandReceipt.failed(CommandError.timeout)),
          '回执超时（10 秒），对端可能无响应');
      expect(receiptToast(zh, CommandReceipt.failed(CommandError.denied)),
          '权限不足：尚未获得对应控制授权');
      expect(receiptToast(zh, CommandReceipt.failed(CommandError.unsupported)),
          '当前平台不支持该操作');
      expect(
          receiptToast(zh, CommandReceipt.failed(CommandError.invalidArg, 'x')),
          '参数无效：x');
      expect(receiptToast(zh, CommandReceipt.failed(CommandError.failed, 'x')),
          '操作失败：x');
    });

    test('无细节回落通用失败文案，未知错误码同样回落', () {
      expect(
          receiptToast(zh, CommandReceipt.failed(CommandError.failed)), '操作失败');
      expect(receiptToast(zh, CommandReceipt.failed('unknown-code')), '操作失败');
      expect(receiptToast(zh, CommandReceipt.failed(CommandError.invalidArg)),
          '操作失败');
    });
  });

  group('发现日志错误分级', () {
    test('中文错误关键字命中', () {
      expect(isDiscoveryErrorLog('绑定 UDP 端口 37021 失败：...'), isTrue);
      expect(isDiscoveryErrorLog('发现监听异常：...'), isTrue);
      expect(isDiscoveryErrorLog('宣告发送失败（192.168.1.1）'), isTrue);
    });

    test('英文错误关键字大小写无关命中', () {
      expect(isDiscoveryErrorLog('Operation not permitted'), isTrue);
      expect(
          isDiscoveryErrorLog('SocketException: Connection refused'), isTrue);
      expect(isDiscoveryErrorLog('TIMEOUT waiting for peer'), isTrue);
      expect(isDiscoveryErrorLog('FAILED to bind UDP socket'), isTrue);
      expect(isDiscoveryErrorLog('EPERM errno = 1'), isTrue);
    });

    test('常规运行日志与空串不误判为错误', () {
      expect(isDiscoveryErrorLog(''), isFalse);
      expect(isDiscoveryErrorLog('局域网发现已启动（UDP 37021）'), isFalse);
      expect(isDiscoveryErrorLog('已配置组播兜底发送 239.255.255.250'), isFalse);
    });
  });
}
