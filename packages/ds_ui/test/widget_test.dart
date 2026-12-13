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

  testWidgets('DisplayTile 展示主屏标记、分辨率与亮度', (tester) async {
    await tester.pumpWidget(
      wrap(const DisplayTile(
        display: DisplayInfo(
          id: 'd1',
          name: '显示器 1',
          widthPx: 1920,
          heightPx: 1080,
          primary: true,
          brightnessPercent: 80,
        ),
      )),
    );

    expect(find.text('主屏'), findsOneWidget);
    expect(find.text('1920 × 1080'), findsOneWidget);
    expect(find.textContaining('80%'), findsOneWidget);
  });

  testWidgets('AuditTile 展示对端标签与结果，不外露内部 ID', (tester) async {
    const entry = AuditEntry(
      timestamp: 1700000000000,
      actorDeviceId: 'actor-internal',
      targetDeviceId: 'target-internal',
      action: 'ringPhone',
      result: AuditResult.success,
      channel: 'relay',
    );
    await tester.pumpWidget(wrap(const AuditTile(
      entry: entry,
      actorLabel: '本机',
      targetLabel: '测试机',
    )));

    expect(find.textContaining('测试机'), findsOneWidget);
    expect(find.textContaining('响铃寻机'), findsOneWidget);
    expect(find.textContaining('成功'), findsOneWidget);
    expect(find.textContaining('target-internal'), findsNothing);
    expect(find.textContaining('actor-internal'), findsNothing);
  });

  testWidgets('PeripheralCard 质量行按丢包率上屏，零丢包不显示丢包段', (tester) async {
    const loss = StreamQualityStats(
      fps: 24,
      bytesPerSec: 120000,
      jitterMs: 12,
      packetLoss: 0.03,
    );
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      quality: loss,
    )));
    expect(find.textContaining('丢包 3.0%'), findsOneWidget);
    expect(find.textContaining('24 fps'), findsOneWidget);

    const clean = StreamQualityStats(
      fps: 24,
      bytesPerSec: 120000,
      jitterMs: 12,
      packetLoss: 0,
    );
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      quality: clean,
    )));
    expect(find.textContaining('丢包'), findsNothing);
  });

  testWidgets('PeripheralCard 仅降级会话展示"已降级"提示，未降级不显示', (tester) async {
    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      fallback: true,
    )));
    expect(find.text('已降级'), findsOneWidget);

    await tester.pumpWidget(wrap(const PeripheralCard(
      role: PeripheralRole.camera,
      state: PeripheralStreamState.active,
      fallback: false,
    )));
    expect(find.text('已降级'), findsNothing);
  });
}
