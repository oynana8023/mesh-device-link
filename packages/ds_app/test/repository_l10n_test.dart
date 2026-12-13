import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 仓库层文案随本机设置语言切换（不依赖 BuildContext）。
/// 断言诊断文案在 zh / en 下分别取中文 / 英文，避免仓库层残留静态中文。
void main() {
  PeerDevice offlinePeer(String id) => PeerDevice(
        deviceId: id,
        info: DeviceInfo(
          deviceId: id,
          displayName: '设备 $id',
          type: DeviceType.android,
          systemVersion: 'Android 14',
        ),
        online: false,
        permissions: PermissionSet.defaults(),
        channel: ChannelMode.lan,
      );

  test('仓库诊断文案：默认 zh 输出中文，en 输出英文', () {
    final zhRepo = MeshRepository(localDeviceId: 'local');
    zhRepo.upsertPeer(PeerSession(device: offlinePeer('p1')));
    final zhIssues = zhRepo.diagnosticsFor('p1').issues;
    expect(zhIssues, isNotEmpty);
    expect(zhIssues.first.message, '设备当前离线，等待自动重连；长时间未恢复可检查网络后重试。');

    final enRepo = MeshRepository(
      localDeviceId: 'local',
      settings: const AppSettings(language: 'en'),
    );
    enRepo.upsertPeer(PeerSession(device: offlinePeer('p1')));
    final enIssues = enRepo.diagnosticsFor('p1').issues;
    expect(enIssues, isNotEmpty);
    expect(
      enIssues.first.message,
      'Device offline, waiting for auto-reconnect; check the network and retry if it does not recover.',
    );
  });

  test('字典枚举标签：zh/en 标签映射正确', () {
    final zh = AppStringsDictionary(AppLocale.zh);
    final en = AppStringsDictionary(AppLocale.en);

    expect(zh.deviceTypeLabel(DeviceType.windows), 'Windows 电脑');
    expect(en.deviceTypeLabel(DeviceType.windows), 'Windows PC');
    expect(zh.bluetoothKindLabel(BluetoothKind.headset), '耳机');
    expect(en.bluetoothKindLabel(BluetoothKind.headset), 'Headset');
    expect(zh.transferStatusLabel(TransferStatus.done), '已完成');
    expect(en.transferStatusLabel(TransferStatus.done), 'Completed');
    expect(zh.quickActionKindLabel(QuickActionKind.launchApp), '启动应用');
    expect(en.quickActionKindLabel(QuickActionKind.launchApp), 'Launch app');
    expect(zh.pairingStatusLabel(PairingStatus.accepted), '已接受');
    expect(en.pairingStatusLabel(PairingStatus.accepted), 'Accepted');
    expect(zh.featureLabel('telemetry'), '遥测');
    expect(en.featureLabel('telemetry'), 'Telemetry');
    expect(en.featureLabel('unknownFeature'), 'unknownFeature');
    expect(zh.kindOther, '其他');
    expect(en.kindOther, 'Other');
  });

  test('运行时长模板：zh/en 分别取中文/英文，不残留静态中文', () {
    final zh = AppStringsDictionary(AppLocale.zh);
    final en = AppStringsDictionary(AppLocale.en);

    expect(zh.runtimeMinutes(5), '运行 5 分钟');
    expect(en.runtimeMinutes(5), '5 min');
    expect(zh.runtimeHours(2, 10), '运行 2 小时 10 分');
    expect(en.runtimeHours(2, 10), '2 h 10 m');
    expect(en.runtimeMinutes(5), isNot(contains('运行')));
    expect(en.runtimeHours(2, 10), isNot(contains('运行')));
  });

  test('formatUptime：不足 1 小时走分钟模板，否则走小时模板', () {
    final zh = AppStringsDictionary(AppLocale.zh);
    final en = AppStringsDictionary(AppLocale.en);

    // 50 分钟
    expect(formatUptime(50 * 60 * 1000, zh), '运行 50 分钟');
    expect(formatUptime(50 * 60 * 1000, en), '50 min');
    // 1 小时 10 分
    expect(formatUptime((70 * 60) * 1000, zh), '运行 1 小时 10 分');
    expect(formatUptime((70 * 60) * 1000, en), '1 h 10 m');
  });
}
