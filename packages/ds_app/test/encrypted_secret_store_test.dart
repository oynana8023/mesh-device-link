import 'dart:convert';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:flutter_test/flutter_test.dart';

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
  test('加密存储往返：底层不落明文，读出还原明文', () async {
    final cipher = AesGcmSessionCipher(List<int>.generate(32, (i) => i + 1));
    final memory = _MemoryStore();
    final store = EncryptedSecretStore(cipher: cipher, fallback: memory);

    await store.write('token', 'secret-12345');
    expect(memory.values['token'], isNot(contains('secret-12345')));
    expect(await store.read('token'), 'secret-12345');

    await store.clear('token');
    expect(await store.read('token'), isNull);
  });

  test('底层值非法 / 解密失败时返回 null，不抛异常', () async {
    final cipher = AesGcmSessionCipher(List<int>.generate(32, (i) => i));
    final memory = _MemoryStore();
    memory.values['bad'] = base64Encode(Uint8List(8));
    final store = EncryptedSecretStore(cipher: cipher, fallback: memory);

    expect(await store.read('bad'), isNull);
  });
}
