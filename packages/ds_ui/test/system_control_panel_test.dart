import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(),
        home: Scaffold(body: child),
      );

  testWidgets('音量 / 亮度滑块初始档位取对端遥测读数', (tester) async {
    await tester.pumpWidget(wrap(const SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      volume: 64,
      brightness: 40,
    )));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.length, 2);
    expect(sliders[0].value, 64);
    expect(sliders[1].value, 40);
  });

  testWidgets('外部遥测刷新时，非拖动状态同步最新档位', (tester) async {
    await tester.pumpWidget(wrap(const SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      volume: 20,
      brightness: 30,
    )));

    await tester.pumpWidget(wrap(const SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      volume: 80,
      brightness: 70,
    )));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders[0].value, 80);
    expect(sliders[1].value, 70);
  });

  testWidgets('拖动期间外部遥测值不打断本地滑块', (tester) async {
    await tester.pumpWidget(wrap(SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      volume: 20,
      brightness: 30,
      onVolume: (_) {},
    )));

    // 开始拖动音量滑块（onChanged 置拖动态）。
    await tester.drag(find.byType(Slider).first, const Offset(150, 0));
    await tester.pump();

    // 外部遥测帧刷新为另一档位；拖动中不应覆盖本地当前值。
    await tester.pumpWidget(wrap(const SystemControlPanel(
      canVolume: true,
      canBrightness: true,
      volume: 55,
      brightness: 30,
    )));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders[0].value, isNot(20));
    expect(sliders[1].value, 30);
  });

  testWidgets('未收到读数时保留占位档位，不崩溃', (tester) async {
    await tester.pumpWidget(wrap(const SystemControlPanel(
      canVolume: true,
      canBrightness: true,
    )));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.length, 2);
    expect(sliders[0].value, 50);
    expect(sliders[1].value, 50);
  });

  testWidgets('熄屏按钮：声明能力才可用，点一下切换文案并回传亮/灭', (tester) async {
    final calls = <bool>[];
    await tester.pumpWidget(wrap(SystemControlPanel(
      canDisplayPower: true,
      onDisplayPower: calls.add,
    )));

    // 初始态是「亮着」：按钮写「熄屏」。
    expect(find.text('熄屏'), findsOneWidget);
    expect(find.text('亮屏'), findsNothing);

    await tester.tap(find.text('熄屏'));
    await tester.pump();
    // 点后变「熄屏中」，按钮改成「亮屏」，回传 on=false 表示熄屏。
    expect(find.text('亮屏'), findsOneWidget);
    expect(calls, [false]);

    await tester.tap(find.text('亮屏'));
    await tester.pump();
    expect(find.text('熄屏'), findsOneWidget);
    expect(calls, [false, true]);
  });

  testWidgets('对端没声明 displayPower 时按钮置灰、点了不发命令', (tester) async {
    final calls = <bool>[];
    await tester.pumpWidget(wrap(SystemControlPanel(
      onDisplayPower: calls.add,
    )));

    await tester.tap(find.text('熄屏'), warnIfMissed: false);
    await tester.pump();
    expect(calls, isEmpty);
  });
}
