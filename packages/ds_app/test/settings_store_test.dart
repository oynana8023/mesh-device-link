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

    test('生成的设备 ID 符合 UUID v4 格式（版本位 4、variant 位 10xx）', () async {
      const store = SettingsStore();
      final id = await store.loadDeviceId();

      expect(
        id,
        matches(RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')),
      );
      final segments = id.split('-');
      expect(segments[2].startsWith('4'), isTrue, reason: '版本位应为 4');
      expect('89ab'.contains(segments[3][0]), isTrue,
          reason: 'variant 位应为 8/9/a/b');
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

    test('设置 JSON 非法时 load 回退默认配置', () async {
      SharedPreferences.setMockInitialValues({'app_settings': 'not-json'});
      const store = SettingsStore();
      final loaded = await store.load();
      expect(loaded.relayToken, '');
      expect(loaded.relayBaseUrl, '');
    });

    test('快捷动作顶层非 List 时 load 返空列表', () async {
      SharedPreferences.setMockInitialValues({'quick_actions': '{"x":1}'});
      const store = SettingsStore();
      expect(await store.loadQuickActions(), isEmpty);
    });

    test('快捷动作保存后读回往返一致', () async {
      const store = SettingsStore();
      const actions = [
        QuickAction(
          id: 'a1',
          label: '复制',
          kind: QuickActionKind.shortcut,
          shortcut: ShortcutChord(ctrl: true, key: 'c'),
        ),
        QuickAction(
          id: 'a2',
          label: '浏览器',
          kind: QuickActionKind.launchApp,
          target: 'chrome',
        ),
      ];
      await store.saveQuickActions(actions);

      final loaded = await store.loadQuickActions();
      expect(loaded.length, 2);
      expect(loaded.first.id, 'a1');
      expect(loaded.first.label, '复制');
      expect(loaded.first.kind, QuickActionKind.shortcut);
      expect(loaded.first.shortcut?.ctrl, isTrue);
      expect(loaded.first.shortcut?.key, 'c');
      expect(loaded[1].target, 'chrome');
      expect(loaded[1].kind, QuickActionKind.launchApp);
    });

    test('设备 ID 符合 UUID v4 格式：版本位 4、variant 位 8-b', () async {
      const store = SettingsStore();
      final id = await store.loadDeviceId();
      final parts = id.split('-');
      expect(parts.length, 5);
      expect(parts[0].length, 8);
      expect(parts[1].length, 4);
      expect(parts[2].startsWith('4'), isTrue);
      expect(['8', '9', 'a', 'b'], contains(parts[3][0]));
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
