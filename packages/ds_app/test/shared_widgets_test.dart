import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/pages/shared_widgets.dart';

void main() {
  testWidgets('EmptyHint 文案与信息图标透出', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: EmptyHint(text: '暂无跨设备记录')),
    ));

    expect(find.text('暂无跨设备记录'), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
  });
}
