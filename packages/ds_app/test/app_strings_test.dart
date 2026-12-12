import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/ds_app.dart';

void main() {
  test('枚举标签：蓝牙类型 / 设备类型 / 传输状态非空且不重复', () {
    for (final labels in [
      BluetoothKind.values.map(bluetoothKindLabel).toList(),
      DeviceType.values.map(deviceTypeLabel).toList(),
      TransferStatus.values.map(transferStatusLabel).toList(),
    ]) {
      expect(labels.every((l) => l.trim().isNotEmpty), isTrue);
      expect(labels.toSet().length, labels.length);
    }
  });

  test('配对状态 / 快捷动作类型标签：每个枚举非空且不重复', () {
    for (final labels in [
      PairingStatus.values.map(pairingStatusLabel).toList(),
      QuickActionKind.values.map(quickActionKindLabel).toList(),
    ]) {
      expect(labels.every((l) => l.trim().isNotEmpty), isTrue);
      expect(labels.toSet().length, labels.length);
    }
  });

  test('特性标签：已知标识映射中文，未知标识原样返回', () {
    expect(featureLabel('telemetry'), '遥测');
    expect(featureLabel('bluetooth'), '蓝牙');
    expect(featureLabel('clipboard'), '剪贴板');
    expect(featureLabel('unknownFeature'), 'unknownFeature');
  });

  test('模板文案按参数拼接正确', () {
    expect(AppStrings.pairInviteTitle('Android 手机'), 'Android 手机 请求加入网格');
    expect(
        AppStrings.removePeerConfirm('设备 A'), '确定要移除设备「设备 A」吗？移除后需重新配对才能连接。');
    expect(AppStrings.localAddresses('192.168.1.20'), '本机地址：192.168.1.20');
    expect(AppStrings.broadcastLimited('受限'), '发现报文发送受限：受限，请确认两台同网段，或用下方手动直连。');
    expect(AppStrings.pendingPairingBanner(3), '有 3 台设备请求配对，点击去确认');
    expect(AppStrings.runtimeMinutes(12), '运行 12 分钟');
    expect(AppStrings.runtimeHours(2, 8), '运行 2 小时 8 分');
    expect(AppStrings.idEllipsis('1234567890'), '12345678…');
  });

  test('关键视图文案常量非空', () {
    expect(AppStrings.navOverview, isNotEmpty);
    expect(AppStrings.pairDialogTitle, isNotEmpty);
    expect(AppStrings.manualConnectTitle, isNotEmpty);
    expect(AppStrings.emptyTelemetry, isNotEmpty);
    expect(AppStrings.linkOnline, isNotEmpty);
    expect(AppStrings.quickActionTitle, isNotEmpty);
    expect(AppStrings.touchpadMode, isNotEmpty);
  });

  test('告警 / 诊断 / 命令兜底 / 卸载外设常量非空', () {
    const alertMessages = [
      AppStrings.alertCpuUsageHigh,
      AppStrings.alertCpuTempHigh,
      AppStrings.alertBatteryTempHigh,
      AppStrings.alertBatteryTempCritical,
      AppStrings.alertBatteryLow,
    ];
    expect(alertMessages.every((m) => m.trim().isNotEmpty), isTrue);

    const diagMessages = [
      AppStrings.diagPeerNotSeen,
      AppStrings.diagPeerOffline,
      AppStrings.diagNoChannel,
      AppStrings.diagViaRelay,
      AppStrings.diagHealthy,
    ];
    expect(diagMessages.every((m) => m.trim().isNotEmpty), isTrue);

    const receipts = [
      AppStrings.cmdChannelUnavailable,
      AppStrings.cmdChannelNotRegistered,
      AppStrings.cmdExecFailed,
      AppStrings.cmdNativeUnimplemented,
      AppStrings.cmdTimeout,
      AppStrings.cmdNonInputRejected,
      AppStrings.uninstallNotSupported,
      AppStrings.uninstallInvoked,
      AppStrings.uninstallChannelUnavailable,
      AppStrings.uninstallTriggerFailed,
      AppStrings.peerNotSelected,
      AppStrings.peerUnreachableSession,
      AppStrings.peripheralStartFailed,
      AppStrings.pairingLocked,
      AppStrings.permissionNotGranted,
    ];
    expect(receipts.every((m) => m.trim().isNotEmpty), isTrue);
  });
}
