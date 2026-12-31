import 'package:ds_ui/ds_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {double width = 400}) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    );

Widget _box(double height, {Key? key}) => Container(
      key: key,
      height: height,
      color: const Color(0xFF888888),
    );

void main() {
  group('columnsFor', () {
    test('宽窗按期望列数放满', () {
      expect(
        AdaptiveGrid.columnsFor(1200, columns: 4, minItemWidth: 148),
        4,
      );
    });

    test('放不下就少放一列，而不是把卡片挤到不可读', () {
      // (600-36)/4 = 141 < 148 → 3 列，(600-24)/3 = 192 ≥ 148。
      expect(
        AdaptiveGrid.columnsFor(600, columns: 4, minItemWidth: 148),
        3,
      );
      expect(
        AdaptiveGrid.columnsFor(320, columns: 4, minItemWidth: 148),
        2,
      );
      expect(
        AdaptiveGrid.columnsFor(300, columns: 4, minItemWidth: 148),
        1,
      );
    });

    test('宽度未知或非法时退一列，不抛异常', () {
      expect(AdaptiveGrid.columnsFor(double.infinity, columns: 4), 1);
      expect(AdaptiveGrid.columnsFor(0, columns: 4), 1);
      expect(AdaptiveGrid.columnsFor(-10, columns: 4), 1);
      expect(AdaptiveGrid.columnsFor(500, columns: 0), 1);
    });
  });

  group('AdaptiveGrid 布局', () {
    testWidgets('格宽按列数均分，减掉间距', (tester) async {
      await tester.pumpWidget(_host(
        AdaptiveGrid(
          columns: 4,
          spacing: 12,
          minItemWidth: 148,
          children: [
            _box(40, key: const Key('a')),
            _box(40, key: const Key('b'))
          ],
        ),
        width: 320,
      ));
      // 320 宽放 4 列太窄 → 2 列：(320 - 12) / 2 = 154。
      expect(
          tester.getSize(find.byKey(const Key('a'))).width, closeTo(154, 0.5));
      expect(
          tester.getSize(find.byKey(const Key('b'))).width, closeTo(154, 0.5));
    });

    testWidgets('高度由内容决定：矮格不被同行的高格拉满', (tester) async {
      await tester.pumpWidget(_host(
        AdaptiveGrid(
          columns: 2,
          spacing: 12,
          children: [
            _box(20, key: const Key('short')),
            _box(60, key: const Key('tall'))
          ],
        ),
        width: 400,
      ));
      // 矮格保持 20 高，网格总高就是这一行最高的 60，不是 2×60。
      expect(tester.getSize(find.byKey(const Key('short'))).height, 20);
      expect(tester.getSize(find.byKey(const Key('tall'))).height, 60);
      expect(tester.getSize(find.byType(AdaptiveGrid)).height, 60);
    });

    testWidgets('超出列数的内容换行，总高按行累加', (tester) async {
      await tester.pumpWidget(_host(
        AdaptiveGrid(
          columns: 2,
          spacing: 10,
          children: [
            _box(20, key: const Key('r1a')),
            _box(20, key: const Key('r1b')),
            _box(30, key: const Key('r2a')),
          ],
        ),
        width: 400,
      ));
      // 两行：max(20,20) + 10 + 30 = 60。
      expect(tester.getSize(find.byType(AdaptiveGrid)).height, 60);
      final r2a = tester.getTopLeft(find.byKey(const Key('r2a'))).dy;
      final r1a = tester.getTopLeft(find.byKey(const Key('r1a'))).dy;
      expect(r2a - r1a, 30);
    });

    testWidgets('宽度未知时退成纵排，不猜尺寸', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          // 横向滚动容器给子级无界宽 → 走「宽度未知」的纵排分支。
          body: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: AdaptiveGrid(
              columns: 3,
              spacing: 8,
              children: [
                _box(10, key: const Key('v1')),
                _box(10, key: const Key('v2')),
              ],
            ),
          ),
        ),
      ));
      final a = tester.getTopLeft(find.byKey(const Key('v1')));
      final b = tester.getTopLeft(find.byKey(const Key('v2')));
      expect(b.dy - a.dy, 18);
      expect(tester.takeException(), isNull);
    });

    testWidgets('空子列表不炸', (tester) async {
      await tester.pumpWidget(_host(
        const AdaptiveGrid(columns: 3, children: []),
        width: 400,
      ));
      expect(tester.takeException(), isNull);
    });
  });
}
