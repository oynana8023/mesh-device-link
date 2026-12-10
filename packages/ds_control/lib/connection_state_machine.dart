import 'ds_control.dart';

/// 连接状态机：约束状态间的合法转移，避免界面出现矛盾状态。
class ConnectionStateMachine {
  const ConnectionStateMachine._();

  /// 判断 [from] → [to] 是否为合法转移。
  static bool canTransition(ConnectionStatus from, ConnectionStatus to) {
    if (from == to) return true;
    switch (from) {
      case ConnectionStatus.disconnected:
        return to == ConnectionStatus.connecting;
      case ConnectionStatus.connecting:
        return to == ConnectionStatus.connected ||
            to == ConnectionStatus.relay ||
            to == ConnectionStatus.disconnected;
      case ConnectionStatus.connected:
        return to == ConnectionStatus.relay ||
            to == ConnectionStatus.disconnected;
      case ConnectionStatus.relay:
        return to == ConnectionStatus.connected ||
            to == ConnectionStatus.disconnected;
    }
  }

  /// 转移到目标状态；非法转移时保持原状态。
  static ConnectionStatus transition(
          ConnectionStatus from, ConnectionStatus to) =>
      canTransition(from, to) ? to : from;
}
