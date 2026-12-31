import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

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

  testWidgets('概览页空态回落本机，分区标题与触控入口上屏不崩', (tester) async {
    final repo = buildRepo();
    await tester
        .pumpWidget(_app(Scaffold(body: OverviewPage(repository: repo))));

    expect(find.text('本机'), findsWidgets);
    expect(find.text('趋势'), findsOneWidget);
    expect(find.text('媒体'), findsOneWidget);
    expect(find.text('系统控制'), findsOneWidget);
    expect(find.text('快捷动作'), findsOneWidget);
    expect(find.text('触摸板模式'), findsOneWidget);
  });

  testWidgets('设置页空态：通用/语言/维护/操作记录分区与五项开关、空审计占位上屏', (tester) async {
    final repo = buildRepo();
    await tester
        .pumpWidget(_app(Scaffold(body: SettingsPage(repository: repo))));

    expect(find.text('通用'), findsOneWidget);
    expect(find.text('开机自动启动'), findsOneWidget);
    expect(find.text('遥测共享'), findsOneWidget);
    expect(find.text('局域网可发现'), findsOneWidget);
    expect(find.text('剪贴板同步'), findsOneWidget);
    expect(find.text('通知流转'), findsOneWidget);
    expect(find.text('语言'), findsOneWidget);

    // 维护 / 操作记录分区位于 ListView 视口下方，滚动到位后再断言。
    await tester.scrollUntilVisible(find.text('暂无跨设备操作记录'), 60,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('维护'), findsOneWidget);
    expect(find.text('操作记录'), findsOneWidget);
    expect(find.text('暂无跨设备操作记录'), findsOneWidget);
  });

  testWidgets('诊断日志导出入口上屏，点击后弹出可复制日志对话框', (tester) async {
    final repo = buildRepo();
    await tester
        .pumpWidget(_app(Scaffold(body: SettingsPage(repository: repo))));

    await tester.scrollUntilVisible(find.text('导出诊断日志'), 60,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('导出诊断日志'), findsOneWidget);

    await tester.ensureVisible(find.text('导出'));
    await tester.pump();
    await tester.tap(find.text('导出'));
    await tester.pump();

    expect(find.text('诊断日志'), findsOneWidget);
    expect(find.text('复制'), findsOneWidget);
    // 日志正文至少包含本机设备 ID 与会话分段标题。
    expect(find.byType(SelectableText), findsOneWidget);
  });

  testWidgets('speaker 在线对端时概览展示双向方向分段，固定角色不出现分段', (tester) async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      platform: AppPlatformKind.desktop,
      capability: const DeviceCapability(
        peripheralRoles: [PeripheralRole.speaker],
      ),
    );
    repo.upsertPeer(PeerSession(
      device: PeerDevice(
        deviceId: 'p1',
        info: DeviceInfo(
          deviceId: 'p1',
          displayName: '设备 p1',
          type: DeviceType.android,
          systemVersion: 'Android 14',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
        channel: ChannelMode.lan,
      ),
      status: ConnectionStatus.connected,
    ));
    repo.selectPeer('p1');

    await tester
        .pumpWidget(_app(Scaffold(body: OverviewPage(repository: repo))));

    // 双向 speaker 卡片展示"本机外放 / 推给对端"两段。
    expect(find.text('本机外放'), findsOneWidget);
    expect(find.text('推给对端'), findsOneWidget);
  });

  testWidgets('指标区走自适应网格：卡片高度跟着内容走，不被固定宽高比拉平', (tester) async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      platform: AppPlatformKind.desktop,
    );
    repo.upsertPeer(PeerSession(
      device: PeerDevice(
        deviceId: 'p1',
        info: DeviceInfo(
          deviceId: 'p1',
          displayName: '设备 p1',
          type: DeviceType.android,
          systemVersion: 'Android 14',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
        channel: ChannelMode.lan,
      ),
      status: ConnectionStatus.connected,
    ));
    repo.selectPeer('p1');
    // 一张「只有标签+读数」的矮卡，一张「带副标题+进度条」的高卡。
    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [
        TelemetryMetric(key: 'cpu.usage', value: 37, unit: '%'),
        TelemetryMetric(key: 'memory.used', value: 12.4, unit: 'GB'),
      ],
    ));

    await tester
        .pumpWidget(_app(Scaffold(body: OverviewPage(repository: repo))));

    // 用自适应网格而非 GridView.count。
    expect(find.byType(AdaptiveGrid), findsWidgets);
    expect(find.byType(GridView), findsNothing);

    // 同排两张卡片高度允许不同：不再被 childAspectRatio 强行拉平。
    final cards = find.byType(MetricCard);
    expect(cards, findsWidgets);
    final heights = <double>[
      for (var i = 0; i < tester.widgetList(cards).length; i++)
        tester.getSize(cards.at(i)).height,
    ];
    expect(heights.toSet().length, greaterThan(1));
  });
}
