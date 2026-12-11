import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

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

void main() {
  MeshRepository buildRepo() => MeshRepository(
        localDeviceId: 'local',
        platform: AppPlatformKind.desktop,
      );

  /// 直接挂载单个页面，绕开骨架导航在 IndexedStack 下的同名定位歧义；
  /// 监听仓库变更以驱动重建（与骨架内订阅一致）。
  Future<void> pumpPage(
      WidgetTester tester, MeshRepository repo, Widget page) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(listenable: repo, builder: (_, __) => page),
      ),
    ));
  }

  testWidgets('设备网格恒含本机卡片，对端加入后并列展示', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    expect(find.text('本机'), findsWidgets);
    expect(find.text('设备 p1'), findsOneWidget);
  });

  testWidgets('本机卡片不提供解除配对与权限面板', (tester) async {
    final repo = buildRepo();
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    expect(find.byType(PermissionPanel), findsNothing);
    expect(find.byIcon(Icons.link_off), findsNothing);
  });

  testWidgets('点选对端与本机切换选中对象', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    await tester.tap(find.text('设备 p1'));
    await tester.pump();
    expect(repo.selectedPeerId, 'p1');

    await tester.tap(find.text('本机').first);
    await tester.pump();
    expect(repo.selectedPeerId, isNull);
  });

  testWidgets('概览设备切换条列出本机与对端', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await tester.pumpWidget(MaterialApp(
      home: MeshHomeScaffold(repository: repo, appTitle: '测试'),
    ));

    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('本机'), findsWidgets);
    expect(find.text('设备 p1'), findsWidgets);
  });
}
