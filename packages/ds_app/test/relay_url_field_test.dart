import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  testWidgets('地址与 Token 初值回填，标题与提示文案上屏', (tester) async {
    await tester.pumpWidget(_app(RelayUrlField(
      initialValue: 'http://192.168.1.2:8760',
      tokenInitial: 'tok-123',
      onSubmitted: (_) {},
      onTokenChanged: (_) {},
    )));

    expect(find.text('中继 / 信令服务'), findsOneWidget);
    expect(find.text('留空仅走局域网发现'), findsOneWidget);
    expect(find.text('中继鉴权 Token（可选）'), findsOneWidget);

    final fields =
        tester.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields[0].controller!.text, 'http://192.168.1.2:8760');
    expect(fields[1].controller!.text, 'tok-123');
    expect(fields[1].obscureText, isTrue);
  });

  testWidgets('地址与 Token 提交分别触发对应回调', (tester) async {
    var submittedUrl = '';
    var submittedToken = '';

    await tester.pumpWidget(_app(RelayUrlField(
      initialValue: '',
      tokenInitial: '',
      onSubmitted: (v) => submittedUrl = v,
      onTokenChanged: (v) => submittedToken = v,
    )));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'http://relay.local:8760');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(submittedUrl, 'http://relay.local:8760');

    await tester.enterText(fields.at(1), 'secret-token');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(submittedToken, 'secret-token');
  });
}
