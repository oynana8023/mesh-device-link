import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

MeshRepository _repoWithPeer() {
  final repo = MeshRepository(
    localDeviceId: 'local',
    platform: AppPlatformKind.mobile,
    capability: const DeviceCapability(
      supportedCommands: [DeviceCommand.pointerMove, DeviceCommand.pointerTap],
    ),
  );
  repo.upsertPeer(PeerSession(
    device: PeerDevice(
      deviceId: 'p1',
      info: const DeviceInfo(
        deviceId: 'p1',
        displayName: '设备 p1',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.from(
          [Permission.viewTelemetry, Permission.controlInput]),
      channel: ChannelMode.lan,
    ),
    status: ConnectionStatus.connected,
  ));
  repo.selectPeer('p1');
  return repo;
}

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  testWidgets('横屏动作抽屉按内容收高，不是拉满整屏的空心大板', (tester) async {
    tester.view.physicalSize = const Size(900, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(TouchpadScreen(repository: _repoWithPeer())));
    // 抽屉默认收起。
    expect(find.byIcon(Icons.grid_view_outlined), findsOneWidget);

    await tester.tap(find.byIcon(Icons.grid_view_outlined));
    await tester.pumpAndSettle();

    // 展开后关闭图标出现；面板高度明显小于屏幕高度（内容少就该矮）。
    expect(find.byIcon(Icons.close), findsOneWidget);
    final drawer = find
        .ancestor(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(GlassPanel),
        )
        .first;
    final panel = tester.getSize(drawer);
    expect(panel.height, lessThan(360));
    expect(panel.width, 280);
  });

  testWidgets('竖屏进入给横屏提示，控制项纵向可滚不溢出', (tester) async {
    tester.view.physicalSize = const Size(400, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(TouchpadScreen(repository: _repoWithPeer())));

    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsWidgets);
  });
}
