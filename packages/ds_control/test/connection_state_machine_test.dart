import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('合法转移', () {
    test('同态恒合法', () {
      for (final status in ConnectionStatus.values) {
        expect(ConnectionStateMachine.canTransition(status, status), true);
        expect(ConnectionStateMachine.transition(status, status), status);
      }
    });

    test('disconnected → connecting', () {
      expect(
        ConnectionStateMachine.canTransition(
            ConnectionStatus.disconnected, ConnectionStatus.connecting),
        true,
      );
    });

    test('connecting → connected / relay / disconnected', () {
      for (final to in [
        ConnectionStatus.connected,
        ConnectionStatus.relay,
        ConnectionStatus.disconnected,
      ]) {
        expect(
          ConnectionStateMachine.canTransition(ConnectionStatus.connecting, to),
          true,
        );
      }
    });

    test('connected ↔ relay 互转，均可回到 disconnected', () {
      expect(
          ConnectionStateMachine.canTransition(
              ConnectionStatus.connected, ConnectionStatus.relay),
          true);
      expect(
          ConnectionStateMachine.canTransition(
              ConnectionStatus.relay, ConnectionStatus.connected),
          true);
      expect(
          ConnectionStateMachine.canTransition(
              ConnectionStatus.connected, ConnectionStatus.disconnected),
          true);
      expect(
          ConnectionStateMachine.canTransition(
              ConnectionStatus.relay, ConnectionStatus.disconnected),
          true);
    });
  });

  group('非法转移保持原状态', () {
    test('disconnected 不能直跳 connected', () {
      expect(
        ConnectionStateMachine.canTransition(
            ConnectionStatus.disconnected, ConnectionStatus.connected),
        false,
      );
      expect(
        ConnectionStateMachine.transition(
            ConnectionStatus.disconnected, ConnectionStatus.connected),
        ConnectionStatus.disconnected,
      );
    });

    test('connected / relay 不能回跳 connecting', () {
      expect(
        ConnectionStateMachine.canTransition(
            ConnectionStatus.connected, ConnectionStatus.connecting),
        false,
      );
      expect(
        ConnectionStateMachine.canTransition(
            ConnectionStatus.relay, ConnectionStatus.connecting),
        false,
      );
    });
  });
}
