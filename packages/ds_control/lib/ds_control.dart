import 'package:ds_protocol/ds_protocol.dart';

export 'command_dispatcher.dart';
export 'relay_client.dart';
export 'relay_channel.dart';
export 'lan_discovery.dart';
export 'mesh_message.dart';
export 'connection_state_machine.dart';
export 'peer_session.dart';
export 'p2p_frame.dart';
export 'p2p_direct_channel.dart';

/// 通道连接状态。
enum ConnectionStatus {
  disconnected,
  connecting,
  connected,

  /// P2P 打洞失败，经中继转发。
  relay,
}

/// 命令执行错误码（与 docs/08 5.3 对应）。
class CommandError {
  /// 权限不足。
  static const denied = 'denied';

  /// 平台 / 硬件不支持。
  static const unsupported = 'unsupported';

  /// 参数越界。
  static const invalidArg = 'invalid-arg';

  /// 执行失败。
  static const failed = 'failed';

  /// 回执超时。
  static const timeout = 'timeout';

  const CommandError._();
}

/// 命令执行回执。
class CommandReceipt {
  final bool success;
  final String? errorCode;
  final String? message;

  const CommandReceipt({
    required this.success,
    this.errorCode,
    this.message,
  });

  factory CommandReceipt.ok([String? message]) =>
      CommandReceipt(success: true, message: message);

  factory CommandReceipt.failed(String code, [String? message]) =>
      CommandReceipt(success: false, errorCode: code, message: message);
}

/// 控制通道抽象。
///
/// 实现侧负责：信令注册、WebRTC P2P 建链、中继回落、断线重连、
/// 命令幂等与回执。协议层已禁止远程关机，通道不得透传关机命令。
abstract class ControlChannel {
  /// 连接状态流。
  Stream<ConnectionStatus> get status;

  /// 下发命令到指定对端；返回执行回执。
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  );

  /// 订阅对端遥测上报。
  Stream<TelemetryPacket> get telemetry;

  /// 订阅外设会话状态（摄像头 / 麦克风 / 喇叭 / 收音机复用）。
  Stream<PeripheralSession> get peripheralSessions => const Stream.empty();
}
