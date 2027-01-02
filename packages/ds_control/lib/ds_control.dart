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
export 'p2p_tcp_link.dart';
export 'peripheral_stream.dart';
export 'e2ee_session.dart';
export 'e2ee_key_exchange.dart';
export 'secure_cipher.dart';
export 'audio_stream_codec.dart';
export 'video_stream_codec.dart';
export 'binary_stream_channel.dart';
export 'media_tcp_channel.dart';
export 'adpcm_frame_codec.dart';
export 'audio_gate_tuner.dart';
export 'playback_clock_aligner.dart';
export 'stream_health.dart';
export 'session_recovery.dart';
export 'video_quality_governor.dart';
export 'jitter_buffer.dart';
export 'file_chunk_codec.dart';
export 'file_tcp_link.dart';
export 'file_transfer_engine.dart';
export 'adaptive_quality.dart';
export 'aes_gcm_cipher.dart';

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

  /// 命令附带的返回数据（例如音频端点清单）；无数据为 null。
  /// 只放结构化只读结果，不放会影响幂等判断的状态。
  final Map<String, dynamic>? data;

  const CommandReceipt({
    required this.success,
    this.errorCode,
    this.message,
    this.data,
  });

  factory CommandReceipt.ok([String? message, Map<String, dynamic>? data]) =>
      CommandReceipt(success: true, message: message, data: data);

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

  /// 向指定对端发送一条任意消息（遥测 / 进程 / 蓝牙 / 配对 / 回执等）。
  Future<void> sendTo(String peerId, String kind, Object? payload);

  /// 本机对外声明的能力边界。
  DeviceCapability get capability => const DeviceCapability();

  /// 当前连接状态。
  ConnectionStatus get statusValue => ConnectionStatus.disconnected;

  /// 注入被控端回执；按 `requestId` 唤醒对应在途命令。
  void handleAck(String requestId, CommandReceipt receipt) {}

  /// 透出一条收到的对端遥测。
  void emitTelemetry(TelemetryPacket packet) {}

  /// 更新连接状态并通知状态流。
  void setStatus(ConnectionStatus status) {}

  /// 释放流与在途命令。
  void dispose() {}
}
