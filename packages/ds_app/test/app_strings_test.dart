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

    expect(AppStrings.manualConnect('192.168.1.20', 37022),
        '手动直连 192.168.1.20:37022');
    expect(AppStrings.acceptPairInvite('Android 手机'), '接受 Android 手机 加入网格');
    expect(AppStrings.declinePairInvite('Android 手机'), '拒绝 Android 手机 的配对邀请');
    expect(AppStrings.invitePeer('peer-1'), '向 peer-1 发起配对邀请');
    expect(AppStrings.noChannelInvitePeer('peer-1'),
        '无可用控制通道，无法向 peer-1 发起邀请（仅局域网发现，需中继或直连）');
    expect(AppStrings.relayLinkException(3, '断开'), '中继链路异常（已连续失败 3 次）：断开');
    expect(
        AppStrings.lanDiscoveryRunning(37021), '局域网发现运行中（UDP 37021，广播 + 组播兜底）');
    expect(AppStrings.unknownSignalFrom('peer-9'), '收到来自 peer-9 的未知信令');
    expect(AppStrings.permissionRejected('telemetry', 'summary'),
        '未授予 telemetry，拒绝接收 summary');
    expect(
        AppStrings.commandUnreachable('mediaNext'), '对端不可达，命令 mediaNext 未下发');
    expect(AppStrings.commandChannelNotConnected('mediaNext'),
        '控制通道未连接，无法下发 mediaNext');
    expect(AppStrings.commandExecException('超时'), '执行异常：超时');
    expect(AppStrings.listenStartFailed('拒绝连接'), '局域网直连监听启动失败：拒绝连接');
    expect(AppStrings.localCollectFailed('采集异常'), '本机采集失败：采集异常');
    expect(AppStrings.lanDiscoveryStartFailed('被拒绝'), '局域网发现启动失败：被拒绝');
  });

  test('权限未授予详情常量非空', () {
    expect(AppStrings.permissionNotGrantedDetail, isNotEmpty);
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
