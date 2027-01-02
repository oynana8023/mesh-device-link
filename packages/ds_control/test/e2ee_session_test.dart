import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

/// 跑一次完整的发起方 / 应答方握手，返回两侧会话。
Future<(E2eeSession, E2eeSession)> _runHandshake({int seed = 1}) async {
  final a = E2eeHandshake(random: Random(seed));
  final b = E2eeHandshake(random: Random(seed + 1));
  final offer = await a.createOffer();
  expect(offer, isNotNull, reason: '发起方应能生成 offer');
  final reply = await b.acceptOffer(offer!);
  expect(reply, isNotNull, reason: '应答方应能接受 offer');
  final ok = await a.completeWithReply(reply!);
  expect(ok, isTrue, reason: '发起方应能用应答完成握手');
  return (a.session!, b.session!);
}

void main() {
  test('真实握手：两端派生出同一把密钥（指纹一致）', () async {
    final (a, b) = await _runHandshake();
    expect(a.fingerprint, hasLength(16));
    expect(a.fingerprint, b.fingerprint);
  });

  test('一端加密，另一端能解开；明文与载荷完全一致', () async {
    final (a, b) = await _runHandshake(seed: 7);
    final payload = <String, dynamic>{
      'command': 'volumeSet',
      'value': 42,
      'note': '中文也要能过',
    };
    final sealed = await a.sealJson(payload);
    final opened = await b.openJson(sealed);
    expect(opened, payload);

    // 反向也要通。
    final back = await b.sealJson({'ok': true});
    expect(await a.openJson(back), {'ok': true});
  });

  test('密文被改一个字节就解不开（AEAD 真的在校验）', () async {
    final (a, b) = await _runHandshake(seed: 11);
    final sealed = base64Decode(await a.sealJson({'x': 1}));
    final tampered = Uint8List.fromList(sealed);
    tampered[tampered.length - 1] ^= 0xFF;
    expect(await b.openJson(base64Encode(tampered)), isNull);
  });

  test('另一对会话（不同 salt / 密钥）解不开这一段密文', () async {
    final (a, _) = await _runHandshake(seed: 21);
    final (_, other) = await _runHandshake(seed: 31);
    final sealed = await a.sealJson({'secret': 'top'});
    expect(await other.openJson(sealed), isNull);
  });

  test('对端公钥长度非法 → 握手失败并留原因，不是静默卡住', () async {
    final a = E2eeHandshake(random: Random(3));
    final offer = await a.createOffer();
    final bad = KeyExchangeReply(
      sessionId: offer!.sessionId,
      algorithm: kE2eeAlgorithm,
      publicKey: Uint8List(10), // 不是 64 字节
      salt: offer.commit,
    );
    expect(await a.completeWithReply(bad), isFalse);
    expect(a.state, E2eeHandshakeState.failed);
    expect(a.error, contains('64'));
    expect(a.session, isNull);
  });

  test('算法不认识 → 失败并说明，不尝试继续', () async {
    final a = E2eeHandshake(random: Random(4));
    final offer = KeyExchangeOffer(
      sessionId: 's1',
      algorithm: 'rsa-2048',
      publicKey: Uint8List(64),
      commit: Uint8List(16),
    );
    expect(await a.acceptOffer(offer), isNull);
    expect(a.state, E2eeHandshakeState.failed);
    expect(a.error, contains('rsa-2048'));
  });

  test('应答 salt 与 offer 承诺不一致 → 视为握手被篡改', () async {
    final a = E2eeHandshake(random: Random(5));
    final b = E2eeHandshake(random: Random(6));
    final offer = await a.createOffer();
    final reply = await b.acceptOffer(offer!);
    final forged = KeyExchangeReply(
      sessionId: reply!.sessionId,
      algorithm: reply.algorithm,
      publicKey: reply.publicKey,
      salt: Uint8List.fromList(List<int>.filled(16, 9)),
    );
    expect(await a.completeWithReply(forged), isFalse);
    expect(a.state, E2eeHandshakeState.failed);
    expect(a.error, contains('salt'));
  });

  test('sessionId 不匹配的应答不被接受', () async {
    final a = E2eeHandshake(random: Random(8));
    final b = E2eeHandshake(random: Random(9));
    final offer = await a.createOffer();
    final reply = await b.acceptOffer(offer!);
    final wrong = KeyExchangeReply(
      sessionId: 'another-session',
      algorithm: reply!.algorithm,
      publicKey: reply.publicKey,
      salt: reply.salt,
    );
    expect(await a.completeWithReply(wrong), isFalse);
    expect(a.error, contains('sessionId'));
  });

  test('握手进行中不能重复发起；reset 后可以重新来一次', () async {
    final a = E2eeHandshake(random: Random(12));
    expect(await a.createOffer(), isNotNull);
    expect(await a.createOffer(), isNull);
    expect(a.state, E2eeHandshakeState.failed);
    a.reset();
    expect(a.state, E2eeHandshakeState.idle);
    expect(await a.createOffer(), isNotNull);
  });

  test('信封往返：sealJson 的结果是 base64 字符串，可放进 JSON 信令', () async {
    final (a, b) = await _runHandshake(seed: 41);
    final sealed = await a.sealJson({'k': 'v'});
    expect(sealed, isA<String>());
    // 能再次 base64 解码，说明没混入非法字符。
    expect(base64Decode(sealed), isNotEmpty);
    expect(await b.openJson('not-base64!!'), isNull);
    expect(await b.openJson(''), isNull);
  });
}
