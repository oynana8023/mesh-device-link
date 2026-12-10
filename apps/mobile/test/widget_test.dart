import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/main.dart';

void main() {
  testWidgets('DeviceMesh 应用可启动并展示标题', (tester) async {
    await tester.pumpWidget(const DeviceMeshApp());

    expect(find.text('DeviceMesh · Android'), findsOneWidget);
  });
}
