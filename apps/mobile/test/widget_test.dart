import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:mobile/main.dart';

void main() {
  testWidgets('DeviceMesh 应用可启动并展示标题', (tester) async {
    final repo = MeshRepository(localDeviceId: 'test-device');
    await tester.pumpWidget(
      DeviceMeshApp(repo: repo, startServices: false),
    );

    expect(find.text('DeviceMesh · Android'), findsOneWidget);
  });
}
