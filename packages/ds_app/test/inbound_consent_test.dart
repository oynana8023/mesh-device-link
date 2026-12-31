import 'package:ds_app/inbound_consent.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeripheralStreamSession _session(
  String id, {
  PeripheralConsent consent = PeripheralConsent.pending,
  String? peerId = 'peer-1',
}) =>
    PeripheralStreamSession(
      sessionId: id,
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      state: PeripheralStreamState.negotiating,
      consent: consent,
      peerId: peerId,
    );

void main() {
  group('firstPendingInboundSession', () {
    test('无会话时不弹', () {
      expect(firstPendingInboundSession(const [], {}), isNull);
    });

    test('挑出第一条待决策的入站会话', () {
      final picked = firstPendingInboundSession(
        [_session('a'), _session('b')],
        {},
      );
      expect(picked?.sessionId, 'a');
    });

    test('已同意 / 已拒绝的不再问', () {
      final picked = firstPendingInboundSession(
        [
          _session('a', consent: PeripheralConsent.accepted),
          _session('b', consent: PeripheralConsent.rejected),
          _session('c'),
        ],
        {},
      );
      expect(picked?.sessionId, 'c');
    });

    test('问过的会话不再重复弹', () {
      expect(
        firstPendingInboundSession([_session('a')], {'a'}),
        isNull,
      );
    });

    test('缺对端标识的会话跳过，避免无法回信令', () {
      expect(
        firstPendingInboundSession([_session('a', peerId: null)], {}),
        isNull,
      );
    });

    test('跳过不可问的会话后仍能问到后面那条', () {
      final picked = firstPendingInboundSession(
        [
          _session('a', peerId: null),
          _session('b', consent: PeripheralConsent.accepted),
          _session('c'),
        ],
        {'b'},
      );
      expect(picked?.sessionId, 'c');
    });
  });
}
