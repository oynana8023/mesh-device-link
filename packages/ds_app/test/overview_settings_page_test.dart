import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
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
}
