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

  test('通用/状态/媒体/显示器/文件/预设常量：zh 非空、en 给出英文且不同', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    final zhGetters = <String Function(UiStringsDictionary)>[
      (s) => s.cancel,
      (s) => s.accept,
      (s) => s.decline,
      (s) => s.confirmAuthorize,
      (s) => s.grantedSuffix,
      (s) => s.riskBasic,
      (s) => s.riskStandard,
      (s) => s.riskFull,
      (s) => s.statusNegotiating,
      (s) => s.statusOnline,
      (s) => s.statusHealthy,
      (s) => s.statusReconnecting,
      (s) => s.statusStopped,
      (s) => s.statusError,
      (s) => s.statusAvailable,
      (s) => s.statusUnsupported,
      (s) => s.pendingSubtitle,
      (s) => s.unknownResolution,
      (s) => s.unnamedDisplay,
      (s) => s.primaryTag,
      (s) => s.insufficientData,
      (s) => s.mediaTitleEmpty,
      (s) => s.mediaArtistEmpty,
      (s) => s.mediaPrev,
      (s) => s.mediaPlay,
      (s) => s.mediaPause,
      (s) => s.mediaNext,
      (s) => s.mediaMute,
      (s) => s.mediaUnmute,
      (s) => s.dirLabel,
      (s) => s.clipboardImage,
      (s) => s.kindOther,
      (s) => s.presetLock,
      (s) => s.presetShowDesktop,
      (s) => s.presetSwitchWindow,
      (s) => s.presetCopy,
      (s) => s.presetPaste,
      (s) => s.presetTaskManager,
      (s) => s.channelLan,
      (s) => s.channelRelay,
      (s) => s.errorPrefix,
    ];
    for (final g in zhGetters) {
      expect(g(zh).trim(), isNot(isEmpty), reason: '中文文案不应为空');
      expect(g(en).trim(), isNot(isEmpty), reason: '英文文案不应为空');
      expect(g(en), isNot(g(zh)), reason: '英文应区别于中文');
    }
  });

  test('模板文案按参数拼接正确（zh/en）', () {
    const zh = UiStringsDictionary(UiLocale.zh);
    const en = UiStringsDictionary(UiLocale.en);
    expect(zh.jitterLabel('12'), '抖动 12 ms');
    expect(en.jitterLabel('12'), 'Jitter 12 ms');
    expect(zh.packetLossLabel('3.5'), '丢包 3.5%');
    expect(en.packetLossLabel('3.5'), 'Packet loss 3.5%');
    expect(zh.brightnessLabel('80'), '80% 亮度');
    expect(en.brightnessLabel('80'), '80% brightness');
    expect(zh.confirmTitle('二级'), '授予「二级」？');
    expect(en.confirmTitle('Standard'), 'Grant "Standard"?');
  });
}
