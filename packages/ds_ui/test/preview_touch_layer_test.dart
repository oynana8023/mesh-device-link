import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_ui/ds_ui.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  test('unitPointIn 把本地像素换算成 0–1 并钳位', () {
    const size = Size(800, 600);
    expect(unitPointIn(const Offset(0, 0), size), Offset.zero);
    expect(unitPointIn(const Offset(400, 300), size), const Offset(0.5, 0.5));
    expect(unitPointIn(const Offset(800, 600), size), const Offset(1, 1));
    // 越界与非法尺寸都不能产生 NaN 或负值。
    expect(unitPointIn(const Offset(-50, 900), size), const Offset(0, 1));
    expect(unitPointIn(const Offset(10, 10), Size.zero), Offset.zero);
  });

  test('scrollUnitsOf 把滚轮位移换算成格并限幅', () {
    expect(scrollUnitsOf(-100), 1); // 向下滚一格
    expect(scrollUnitsOf(100), -1);
    expect(scrollUnitsOf(-1000), 3, reason: '惯性滚动也要限幅');
    expect(scrollUnitsOf(0), 0);
  });

  test('pixelPointIn 按远端屏幕尺寸换算像素点，右边界不越界', () {
    expect(pixelPointIn(const Offset(0.5, 0.5), const Size(1920, 1080)),
        (x: 960, y: 540));
    expect(pixelPointIn(const Offset(1, 1), const Size(1920, 1080)),
        (x: 1919, y: 1079));
    expect(pixelPointIn(const Offset(-1, -1), const Size(1920, 1080)),
        (x: 0, y: 0));
  });

  testWidgets('PreviewTouchLayer 点按回调收到归一化坐标', (tester) async {
    Offset? tapped;
    await tester.pumpWidget(wrap(SizedBox(
      width: 200,
      height: 100,
      child: PreviewTouchLayer(
        onTap: (unit) => tapped = unit,
        child: const ColoredBox(color: Color(0xFF000000)),
      ),
    )));
    final origin = tester.getTopLeft(find.byType(PreviewTouchLayer));
    await tester.tapAt(origin + const Offset(100, 50));
    await tester.pump();
    expect(tapped, isNotNull);
    expect(tapped!.dx, closeTo(0.5, 0.01));
    expect(tapped!.dy, closeTo(0.5, 0.01));
  });

  testWidgets('PreviewTouchLayer 拖拽按 start/move/end 三段回调且坐标单调', (tester) async {
    final phases = <String>[];
    final points = <Offset>[];
    await tester.pumpWidget(wrap(SizedBox(
      width: 200,
      height: 100,
      child: PreviewTouchLayer(
        onDrag: (phase, unit) {
          phases.add(phase);
          points.add(unit);
        },
        child: const ColoredBox(color: Color(0xFF000000)),
      ),
    )));
    final origin = tester.getTopLeft(find.byType(PreviewTouchLayer));
    final gesture = await tester.startGesture(origin + const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(origin + const Offset(120, 60));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pump();

    expect(phases.first, 'start');
    expect(phases.last, 'end');
    expect(phases.contains('move'), isTrue);
    expect(points.first.dx, closeTo(0.1, 0.02));
    expect(points.last.dx, closeTo(0.6, 0.05));
  });

  testWidgets('PreviewTouchLayer 没有回调时原样透传，不吞手势', (tester) async {
    await tester.pumpWidget(wrap(const SizedBox(
      width: 100,
      height: 50,
      child: PreviewTouchLayer(
        child: ColoredBox(key: Key('plain-child'), color: Color(0xFF112233)),
      ),
    )));
    expect(find.byType(GestureDetector), findsNothing);
    expect(find.byKey(const Key('plain-child')), findsOneWidget);
  });
}
