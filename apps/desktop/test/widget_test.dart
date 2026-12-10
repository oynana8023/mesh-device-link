import 'package:flutter_test/flutter_test.dart';
import 'package:desktop/main.dart';

void main() {
  testWidgets('DeviceMesh 应用可启动并展示标题', (tester) async {
    await tester.pumpWidget(const DeviceMeshApp());

    expect(find.text('DeviceMesh · Windows'), findsOneWidget);
  });
}
