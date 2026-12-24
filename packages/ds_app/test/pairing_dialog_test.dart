import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_ui/ds_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  MeshRepository buildRepo() => MeshRepository(
        localDeviceId: 'local',
        platform: AppPlatformKind.desktop,
      );

  testWidgets('配对对话框空态：无通道提示、空设备列表、无网卡回落与手动直连入口', (tester) async {
    final repo = buildRepo();
    await tester
        .pumpWidget(_app(Scaffold(body: PairingDialog(repository: repo))));

    expect(find.text('配对设备'), findsOneWidget);
    expect(find.text('选择在线设备发起邀请：'), findsOneWidget);
    expect(find.textContaining('暂不能发起配对'), findsOneWidget);
    expect(find.text('暂无在线设备，等待局域网 / 中继发现…'), findsOneWidget);
    expect(find.textContaining('未检测到可用局域网网卡'), findsOneWidget);
    expect(find.text('手动直连（自动发现失败时）'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
  });

  testWidgets('配对对话框注入在线对端后列出设备名，无控制通道时邀请按钮禁用', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      status: ConnectionStatus.connected,
    ));

    await tester
        .pumpWidget(_app(Scaffold(body: PairingDialog(repository: repo))));

    expect(find.text('设备 p1'), findsOneWidget);
    // 无控制通道（hasControlChannel=false）：行上屏但按钮禁用，文案回落「不可用」。
    expect(find.text('不可用'), findsOneWidget);
  });
}
