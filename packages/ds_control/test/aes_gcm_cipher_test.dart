import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('AesGcmSessionCipher', () {
    test('加解密往返不丢字节', () async {
      final key = List<int>.generate(32, (i) => i + 1);
      final cipher = AesGcmSessionCipher(key);
      final plain = Uint8List.fromList([1, 2, 3, 255, 200, 100, 0, 17]);
      final sealed = await cipher.seal(plain);
      final restored = await cipher.open(sealed);
      expect(restored, plain);
    });

    test('不同明文产出不同密文（nonce 随机）', () async {
      final key = List<int>.generate(32, (i) => i);
      final cipher = AesGcmSessionCipher(key);
      final a = await cipher.seal(Uint8List.fromList([9, 9, 9]));
      final b = await cipher.seal(Uint8List.fromList([9, 9, 9]));
      expect(a, isNot(equals(b)));
    });

    test('密文被篡改时 MAC 校验失败', () async {
      final key = List<int>.generate(32, (i) => i + 7);
      final cipher = AesGcmSessionCipher(key);
      final sealed = await cipher.seal(Uint8List.fromList([5, 6, 7]));
      sealed[sealed.length - 1] ^= 0xFF;
      expect(
        () => cipher.open(sealed),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('非 32 字节密钥拒绝构造；密文过短拒绝解密', () {
      expect(() => AesGcmSessionCipher(List<int>.filled(16, 1)),
          throwsArgumentError);
      expect(
        () => AesGcmSessionCipher(List<int>.filled(32, 1)).open(Uint8List(8)),
        throwsArgumentError,
      );
    });
  });

  group('E2EE 密钥交换信令', () {
    test('offer JSON 往返保留公钥与承诺', () {
      final offer = KeyExchangeOffer(
        sessionId: 'sess-1',
        algorithm: kE2eeAlgorithm,
        publicKey: Uint8List.fromList(List.generate(32, (i) => i)),
        commit: Uint8List.fromList(List.generate(16, (i) => i + 1)),
      );
      final restored = KeyExchangeOffer.fromJson(offer.toJson());
      expect(restored.sessionId, 'sess-1');
      expect(restored.algorithm, kE2eeAlgorithm);
      expect(restored.publicKey, offer.publicKey);
      expect(restored.commit, offer.commit);
    });

    test('reply JSON 往返保留公钥与 salt', () {
      final reply = KeyExchangeReply(
        sessionId: 'sess-1',
        algorithm: kE2eeAlgorithm,
        publicKey: Uint8List.fromList(List.generate(32, (i) => 255 - i)),
        salt: Uint8List.fromList(List.generate(32, (i) => i)),
      );
      final restored = KeyExchangeReply.fromJson(reply.toJson());
      expect(restored.sessionId, 'sess-1');
      expect(restored.publicKey, reply.publicKey);
      expect(restored.salt, reply.salt);
    });

    test('非法 base64 字节回空数组而非抛异常', () {
      final offer = KeyExchangeOffer.fromJson({
        'sessionId': 's',
        'publicKey': '@@@not-base64@@@',
        'commit': '',
      });
      expect(offer.publicKey, isEmpty);
      expect(offer.commit, isEmpty);
    });

    test('缺字段与非 String 值回空字节，算法标识缺省回落', () {
      final offer = KeyExchangeOffer.fromJson(<String, dynamic>{
        'publicKey': 123,
        'commit': [1, 2],
      });
      expect(offer.sessionId, '');
      expect(offer.publicKey, isEmpty);
      expect(offer.commit, isEmpty);
      expect(offer.algorithm, kE2eeAlgorithm);

      final reply = KeyExchangeReply.fromJson(const {'sessionId': 's'});
      expect(reply.publicKey, isEmpty);
      expect(reply.salt, isEmpty);
      expect(reply.algorithm, kE2eeAlgorithm);
    });
  });
}
