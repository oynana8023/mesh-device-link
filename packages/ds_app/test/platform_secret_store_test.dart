import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';

/// 记录写入内容的内存存储，替代 SharedPreferences。
class _MemoryStore implements SecretStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> clear(String key) async => values.remove(key);
}

void main() {
  const channelName = 'devicemesh/secret-test';
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> calls;

  setUp(() {
    calls = <String>[];
  });

  void mockNative(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(channelName, StandardMethodCodec()),
      (call) async {
        calls.add(call.method);
        return handler(call);
      },
    );
  }

  testWidgets('加密后端可用时写入带前缀的密文，读回明文', (tester) async {
    mockNative((call) async {
      switch (call.method) {
        case 'protectSecret':
          return {
            'success': true,
            'value': 'SEALED-${call.arguments['value']}'
          };
        case 'unprotectSecret':
          final raw = call.arguments['value'] as String;
          return {
            'success': true,
            'value': raw.replaceFirst('SEALED-', ''),
          };
      }
      return null;
    });

    final fallback = _MemoryStore();
    final store = PlatformSecretStore(
      channel: const MethodChannel(channelName, StandardMethodCodec()),
      fallback: fallback,
    );

    await store.write('relay_token', 'abc123');
    expect(fallback.values['relay_token'], startsWith('encv1:'));
    expect(fallback.values['relay_token'], contains('SEALED-abc123'));
    expect(await store.read('relay_token'), 'abc123');
    expect(calls, contains('protectSecret'));
    expect(calls, contains('unprotectSecret'));
  });

  testWidgets('原生加密不可用时回退明文，且旧明文值仍可读', (tester) async {
    mockNative((call) async => {'success': false, 'value': ''});

    final fallback = _MemoryStore();
    final store = PlatformSecretStore(
      channel: const MethodChannel(channelName, StandardMethodCodec()),
      fallback: fallback,
    );

    await store.write('relay_token', 'plain-token');
    // 没有前缀 = 明文兜底，绝不能因为加密失败把值丢了。
    expect(fallback.values['relay_token'], 'plain-token');
    expect(await store.read('relay_token'), 'plain-token');

    // 老版本写下的明文（无前缀）直接返回，不尝试解密。
    fallback.values['device_id'] = 'legacy-id';
    expect(await store.read('device_id'), 'legacy-id');
  });

  testWidgets('解密失败当作没有值，不抛异常', (tester) async {
    mockNative((call) async => null);
    final fallback = _MemoryStore();
    final store = PlatformSecretStore(
      channel: const MethodChannel(channelName, StandardMethodCodec()),
      fallback: fallback,
    );
    fallback.values['relay_token'] = 'encv1:BROKEN';
    expect(await store.read('relay_token'), isNull);
  });
}
