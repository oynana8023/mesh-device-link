import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一条「直连」通道桩：把 sendTo 的内容包成对端收件箱消息，直接投给对方仓库。
///
/// 这样跑的是真实的分发链路（_handleInboxMessage → e2ee 处理函数），不是把
/// 处理函数单独拎出来测。投递用 unawaited + 微任务让步，避免 A→B→A 递归 await 死锁。
class _LoopChannel extends ControlChannel {
  _LoopChannel();

  MeshRepository? peer;

  final List<({String kind, Object? payload})> sent = [];

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add((kind: kind, payload: payload));
    final target = peer;
    if (target == null) return;
    final message = <String, dynamic>{
      'from': peerId,
      'kind': kind,
      'payload': payload,
    };
    unawaited(Future<void>(() => target.handleInboxMessage(message)));
    // 让出一轮微任务，保证投递在本次 await 之后被处理。
    await Future<void>.delayed(Duration.zero);
  }
}

/// 把异步投递跑到静止：投递链最长 3 跳（offer → reply → confirm）。
Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _LoopChannel channelA;
  late _LoopChannel channelB;
  late MeshRepository repoA;
  late MeshRepository repoB;

  setUp(() {
    channelA = _LoopChannel();
    channelB = _LoopChannel();
    // id 小的那一端（aaa…）负责自动发起，避免双方同时发 offer。
    repoA = MeshRepository(localDeviceId: 'aaa-phone', channel: channelA);
    repoB = MeshRepository(localDeviceId: 'bbb-pc', channel: channelB);
    channelA.peer = repoB;
    channelB.peer = repoA;
  });

  tearDown(() {
    repoA.dispose();
    repoB.dispose();
  });

  test('收到对端任意帧后 id 小的一端自动发起，两端派生出同一指纹并可双向校验', () async {
    // 对端 bbb-pc 的帧到达 aaa-phone，触发 id 较小一侧的自动发起。
    await repoA.handleInboxMessage({
      'from': 'bbb-pc',
      'kind': MeshMessageKind.summary,
      'payload': <String, dynamic>{},
    });
    await _settle();

    expect(repoA.e2eeState, E2eeHandshakeState.established);
    expect(repoB.e2eeState, E2eeHandshakeState.established);
    expect(repoA.e2eeFingerprint, isNotNull);
    expect(repoA.e2eeFingerprint!.length, 16);
    expect(repoA.e2eeFingerprint, repoB.e2eeFingerprint);
    // A 发了 confirm、B 解开 → A 知道对端也持有同一把密钥。
    expect(repoA.e2eePeerConfirmed, isTrue);
    expect(repoA.e2eeError, isNull);
    expect(repoB.e2eeError, isNull);
    // 三跳信令真的发出去了。
    expect(channelA.sent.map((e) => e.kind),
        containsAll([MeshMessageKind.e2eeOffer, MeshMessageKind.e2eeConfirm]));
    expect(
        channelB.sent.map((e) => e.kind), contains(MeshMessageKind.e2eeReply));
  });

  test('会话密钥可以跨端加解密：A 封的东西 B 能解开，换个仓库就解不开', () async {
    await repoA.startE2eeHandshake('bbb-pc', manual: true);
    await _settle();
    expect(repoA.e2eeEstablished, isTrue);

    final sealed = await repoA.sealE2eeJson({'hello': '电脑你好'});
    expect(sealed, isNotNull);
    final opened = await repoB.openE2eeJson(sealed!);
    expect(opened, isA<Map>());
    expect((opened as Map)['hello'], '电脑你好');

    // 没有会话的仓库必须拿不到明文，而不是抛异常。
    final outsider = MeshRepository(localDeviceId: 'ccc-outsider');
    addTearDown(outsider.dispose);
    expect(await outsider.openE2eeJson(sealed), isNull);
    expect(await outsider.sealE2eeJson({'x': 1}), isNull);
  });

  test('对端关闭加密：收到 offer 直接拒绝并留审计，不建会话', () async {
    await repoB.setE2eeEnabled(false);
    expect(repoB.settings.e2eeEnabled, isFalse);

    await repoA.startE2eeHandshake('bbb-pc', manual: true);
    await _settle();

    expect(repoB.e2eeEstablished, isFalse);
    expect(repoB.e2eeFingerprint, isNull);
    expect(
      repoB.audits.any((entry) =>
          entry.action == 'e2ee.offer' && entry.result == AuditResult.denied),
      isTrue,
    );
  });

  test('关闭再打开：会话清空，重新协商能再建立', () async {
    await repoA.startE2eeHandshake('bbb-pc', manual: true);
    await _settle();
    expect(repoA.e2eeEstablished, isTrue);
    final first = repoA.e2eeFingerprint;

    await repoA.setE2eeEnabled(false);
    expect(repoA.e2eeEstablished, isFalse);
    expect(repoA.e2eeFingerprint, isNull);

    await repoA.setE2eeEnabled(true);
    await repoA.startE2eeHandshake('bbb-pc', manual: true);
    await _settle();
    expect(repoA.e2eeEstablished, isTrue);
    expect(repoA.e2eeFingerprint, isNotNull);
    // 每次都是新的临时密钥，指纹必然不同（不是复用了同一把）。
    expect(repoA.e2eeFingerprint, isNot(first));
    expect(repoA.e2eeFingerprint, repoB.e2eeFingerprint);
  });

  test('应答 salt 被篡改：发起方拒绝建会话并说明原因', () async {
    final handshake = E2eeHandshake();
    final offer = await handshake.createOffer();
    expect(offer, isNotNull);
    final peer = E2eeHandshake();
    final reply = await peer.acceptOffer(offer!);
    expect(reply, isNotNull);
    // 换掉 salt 再回给发起方：与 offer 承诺不一致，必须拒。
    final tampered = KeyExchangeReply(
      sessionId: reply!.sessionId,
      algorithm: kE2eeAlgorithm,
      publicKey: reply.publicKey,
      salt: Uint8List.fromList(base64Decode('AAAAAAAAAAAAAAAAAAAAAA==')),
      fingerprint: reply.fingerprint,
    );
    expect(await handshake.completeWithReply(tampered), isFalse);
    expect(handshake.state, E2eeHandshakeState.failed);
    expect(handshake.error, contains('salt'));
  });

  test('对端指纹不一致：视为中间人，拒建会话', () async {
    final handshake = E2eeHandshake();
    final offer = await handshake.createOffer();
    final peer = E2eeHandshake();
    final reply = await peer.acceptOffer(offer!);
    // 伪造一个不同的指纹（模拟中间人两端各握一次手）。
    final forged = KeyExchangeReply(
      sessionId: reply!.sessionId,
      algorithm: kE2eeAlgorithm,
      publicKey: reply.publicKey,
      salt: reply.salt,
      fingerprint: 'DEADBEEFDEADBEEF',
    );
    expect(await handshake.completeWithReply(forged), isFalse);
    expect(handshake.error, contains('指纹'));
  });
}
