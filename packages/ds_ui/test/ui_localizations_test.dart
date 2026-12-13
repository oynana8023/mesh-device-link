import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  test('外设角色标签：zh 回落中文，en 给出英文，枚举不重复', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    for (final role in PeripheralRole.values) {
      expect(zh.peripheralRoleLabel(role).trim(), isNotEmpty);
      expect(en.peripheralRoleLabel(role).trim(), isNotEmpty);
      expect(en.peripheralRoleLabel(role), isNot(zh.peripheralRoleLabel(role)));
    }
    expect(en.peripheralRoleLabel(PeripheralRole.camera), 'External camera');
  });

  test('告警级别 / 审计结果标签：zh 与 en 文案不同且非空', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    for (final level in AlertLevel.values) {
      expect(zh.alertLevelLabel(level), isNot(isEmpty));
      expect(en.alertLevelLabel(level), isNot(isEmpty));
      expect(en.alertLevelLabel(level), isNot(zh.alertLevelLabel(level)));
    }
    for (final result in AuditResult.values) {
      expect(zh.auditResultLabel(result), isNot(isEmpty));
      expect(en.auditResultLabel(result), isNot(isEmpty));
      expect(en.auditResultLabel(result), isNot(zh.auditResultLabel(result)));
    }
    expect(en.alertLevelLabel(AlertLevel.critical), 'Critical');
    expect(en.auditResultLabel(AuditResult.success), 'Success');
  });

  test('权限位标签：zh 回落中文，en 给出英文，枚举不重复', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    final zhLabels = Permission.values.map(zh.permissionLabel).toList();
    expect(zhLabels.toSet().length, zhLabels.length);
    for (final p in Permission.values) {
      expect(en.permissionLabel(p), isNot(zh.permissionLabel(p)));
    }
    expect(en.permissionLabel(Permission.viewTelemetry), 'View telemetry');
  });

  test('审计动作：已知动作 en 翻译，未知动作原样返回不臆造', () {
    const en = UiStringsDictionary(UiLocale.en);
    expect(en.auditActionLabel('volumeSet'), 'Volume');
    expect(en.auditActionLabel('systemLock'), 'Lock');
    expect(
        en.auditActionLabel('unknown-custom-action'), 'unknown-custom-action');
  });

  test('链路徽标：离线优先；在线按通道给出 zh/en 标签', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    expect(zh.channelBadgeLabel(ChannelMode.lan, online: false), '离线');
    expect(en.channelBadgeLabel(ChannelMode.lan, online: false), 'Offline');
    expect(en.channelBadgeLabel(ChannelMode.lan, online: true), 'LAN direct');
    expect(
        en.channelBadgeLabel(ChannelMode.relay, online: true), 'Relay relay');
    expect(
        en.channelBadgeLabel(ChannelMode.unknown, online: true), 'Connected');
  });
}
