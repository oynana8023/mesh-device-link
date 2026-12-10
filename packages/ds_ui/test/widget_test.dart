import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: ThemeData(),
        home: Scaffold(body: child),
      );

  testWidgets('DSToggle 可点态点击后回调切换值', (tester) async {
    var value = false;
    await tester.pumpWidget(wrap(DSToggle(
      value: value,
      onChanged: (v) => value = v,
    )));

    await tester.tap(find.byType(DSToggle));
    expect(value, isTrue);
  });

  testWidgets('DSToggle 禁用态点击不触发回调', (tester) async {
    var calls = 0;
    await tester.pumpWidget(wrap(DSToggle(
      value: false,
      onChanged: (_) => calls++,
    )));

    // 禁用态：onChanged 置空，回调计数保持 0。
    await tester.pumpWidget(wrap(DSToggle(
      value: false,
      onChanged: null,
    )));
    await tester.tap(find.byType(DSToggle), warnIfMissed: false);
    expect(calls, 0);
  });

  testWidgets('AlertTile 优先展示设备名标签，不外露内部 deviceId', (tester) async {
    const event = AlertEvent(
      timestamp: 1700000000000,
      deviceId: 'device-internal-id',
      key: 'cpu.usage',
      level: AlertLevel.warning,
      message: '占用偏高',
    );
    await tester.pumpWidget(wrap(const AlertTile(
      event: event,
      sourceLabel: '测试机',
    )));

    expect(find.textContaining('测试机'), findsOneWidget);
    expect(find.textContaining('device-internal-id'), findsNothing);
  });
}
