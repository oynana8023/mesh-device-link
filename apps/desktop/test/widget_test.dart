import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:desktop/main.dart';

void main() {
  testWidgets('DeviceMesh 应用可启动并展示标题', (tester) async {
    await tester.pumpWidget(const DeviceMeshApp(
      settings: AppSettings(),
      settingsStore: SettingsStore(),
      deviceId: 'test-device',
    ));

    expect(find.text('DeviceMesh · Windows'), findsOneWidget);
  });
}
