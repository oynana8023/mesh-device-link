import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_ui/ds_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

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

  testWidgets('编辑器空态：标题、空占位、名称/类型/主键表单与禁用添加', (tester) async {
    final repo = buildRepo();
    await tester.pumpWidget(
        _app(Scaffold(body: QuickActionEditorDialog(repository: repo))));

    expect(find.text('管理快捷动作'), findsOneWidget);
    expect(find.text('暂无自定义动作，在下方添加'), findsOneWidget);
    expect(find.text('名称'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('主键'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);

    // 名称与主键均为空时保存按钮禁用。
    final addButton =
        tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(addButton.onPressed, isNull);
  });

  testWidgets('已存动作上屏，点删除后回空态', (tester) async {
    final repo = buildRepo();
    repo.addQuickAction(const QuickAction(
      id: 'a1',
      label: '刷新',
      kind: QuickActionKind.shortcut,
      shortcut: ShortcutChord(key: 'r'),
    ));

    await tester.pumpWidget(
        _app(Scaffold(body: QuickActionEditorDialog(repository: repo))));

    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('r'), findsOneWidget);

    await tester.tap(find.byTooltip('删除'));
    await tester.pump();

    expect(find.text('刷新'), findsNothing);
    expect(find.text('暂无自定义动作，在下方添加'), findsOneWidget);
    expect(repo.quickActions, isEmpty);
  });

  testWidgets('填写名称与主键后保存按钮启用，点击添加落库到仓库', (tester) async {
    final repo = buildRepo();
    await tester.pumpWidget(
        _app(Scaffold(body: QuickActionEditorDialog(repository: repo))));

    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields.length, 2);

    await tester.enterText(find.byType(TextField).first, '截图');
    await tester.enterText(find.byType(TextField).last, 's');
    await tester.pump();

    final addButton =
        tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(addButton.onPressed, isNotNull);

    await tester.tap(find.text('添加'));
    await tester.pump();

    expect(repo.quickActions.length, 1);
    expect(repo.quickActions.first.label, '截图');
  });
}
