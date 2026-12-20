import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('KeyExchangeOffer', () {
    test('toJson → fromJson 往返保留字段与字节', () {
      final offer = KeyExchangeOffer(
        sessionId: 'sess-1',
        algorithm: kE2eeAlgorithm,
        publicKey: Uint8List.fromList([1, 2, 3, 4]),
        commit: Uint8List.fromList([9, 8, 7]),
      );

      final restored = KeyExchangeOffer.fromJson(offer.toJson());

      expect(restored.sessionId, 'sess-1');
      expect(restored.algorithm, kE2eeAlgorithm);
      expect(restored.publicKey, [1, 2, 3, 4]);
      expect(restored.commit, [9, 8, 7]);
    });

    test('缺字段回落：空 sessionId / 默认算法 / 空字节', () {
      final offer = KeyExchangeOffer.fromJson(const {});

      expect(offer.sessionId, '');
      expect(offer.algorithm, kE2eeAlgorithm);
      expect(offer.publicKey, isEmpty);
      expect(offer.commit, isEmpty);
    });

    test('base64 非法 / 空串 / 缺失回落空字节，不抛异常', () {
      final offer = KeyExchangeOffer.fromJson(const {
        'sessionId': 's',
        'publicKey': '!!!not-base64!!!',
        'commit': '',
      });

      expect(offer.publicKey, isEmpty);
      expect(offer.commit, isEmpty);
    });

    test('sessionId / algorithm 为非字符串脏类型时回落默认值，不抛类型转换异常', () {
      final offer = KeyExchangeOffer.fromJson(const {
        'sessionId': 12345,
        'algorithm': true,
      });

      expect(offer.sessionId, '');
      expect(offer.algorithm, kE2eeAlgorithm);
    });
  });

  group('KeyExchangeReply', () {
    test('往返保留公钥与 salt', () {
      final reply = KeyExchangeReply(
        sessionId: 'sess-1',
        algorithm: kE2eeAlgorithm,
        publicKey: Uint8List.fromList([5, 6, 7]),
        salt: Uint8List.fromList([2, 4]),
      );

      final restored = KeyExchangeReply.fromJson(reply.toJson());

      expect(restored.sessionId, 'sess-1');
      expect(restored.publicKey, [5, 6, 7]);
      expect(restored.salt, [2, 4]);
    });

    test('salt 与公钥缺失 / 非法回落空字节', () {
      final reply = KeyExchangeReply.fromJson(const {'publicKey': 'zz'});

      expect(reply.publicKey, isEmpty);
      expect(reply.salt, isEmpty);
    });

    test('sessionId / algorithm 为非字符串脏类型时回落默认值，不抛异常', () {
      final reply = KeyExchangeReply.fromJson(const {
        'sessionId': ['x'],
        'algorithm': 99.9,
      });

      expect(reply.sessionId, '');
      expect(reply.algorithm, kE2eeAlgorithm);
    });
  });
}
