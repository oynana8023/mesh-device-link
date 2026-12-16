import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsStore 敏感标识分离', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('保存设置后普通 JSON 不含明文令牌，令牌可回填', () async {
      const store = SettingsStore();
      final settings = const AppSettings(
        relayBaseUrl: 'http://192.168.1.10:8760',
        relayToken: 'secret-token-123',
      );
      await store.save(settings);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('app_settings') ?? '';
      expect(raw.contains('secret-token-123'), isFalse,
          reason: '普通设置 JSON 不得落明文令牌');

      final loaded = await store.load();
      expect(loaded.relayToken, 'secret-token-123');
      expect(loaded.relayBaseUrl, 'http://192.168.1.10:8760');
    });

    test('令牌置空时清除敏感存储', () async {
      const store = SettingsStore();
      await store.save(const AppSettings(relayToken: 'keep-me'));
      await store.save(const AppSettings(relayToken: ''));

      final loaded = await store.load();
      expect(loaded.relayToken, '');
    });

    test('设备 ID 首次生成后跨读取保持稳定', () async {
      const store = SettingsStore();
      final first = await store.loadDeviceId();
      final second = await store.loadDeviceId();
      expect(first, second);
      expect(first, isNotEmpty);
    });

    test('快捷动作逐条过滤：缺 id / 缺 label 的脏条目不进列表', () async {
      SharedPreferences.setMockInitialValues({
        'quick_actions': jsonEncode([
          {'id': 'a', 'label': '打开', 'kind': 'shortcut'},
          {'id': '', 'label': '缺 id'},
          {'id': 'b', 'label': ''},
        ]),
      });
      const store = SettingsStore();
      final actions = await store.loadQuickActions();
      expect(actions.length, 1);
      expect(actions.first.id, 'a');
      expect(actions.first.label, '打开');
    });

    test('注入的 SecretStore 优先于明文兜底', () async {
      final backing = <String, String>{};
      final stub = _StubSecretStore(backing);
      final store = SettingsStore(secretStore: stub);

      await store.save(const AppSettings(relayToken: 'injected-token'));
      expect(backing['secret_relay_token'], 'injected-token');

      final loaded = await store.load();
      expect(loaded.relayToken, 'injected-token');

      final id = await store.loadDeviceId();
      expect(backing['secret_device_id'], id);
    });
  });
}

class _StubSecretStore implements SecretStore {
  _StubSecretStore(this.backing);
  final Map<String, String> backing;

  @override
  Future<void> clear(String key) async => backing.remove(key);

  @override
  Future<String?> read(String key) async => backing[key];

  @override
  Future<void> write(String key, String value) async => backing[key] = value;
}
