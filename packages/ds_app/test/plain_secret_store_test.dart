import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ds_app/ds_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('读取缺失键返回 null', () async {
    final store = PlainSecretStore();
    expect(await store.read('missing'), isNull);
  });

  test('写入后可回填读取', () async {
    final store = PlainSecretStore();
    await store.write('token', 'value-123');
    expect(await store.read('token'), 'value-123');
  });

  test('清除后再读返回 null', () async {
    final store = PlainSecretStore();
    await store.write('token', 'value-123');
    await store.clear('token');
    expect(await store.read('token'), isNull);
  });
}
