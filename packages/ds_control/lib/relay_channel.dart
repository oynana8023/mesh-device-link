import 'dart:async';

import 'package:ds_protocol/ds_protocol.dart';

import 'ds_control.dart';

/// 消息发送出口：定向把一条消息投递给指定对端。
typedef MessageSender = Future<void> Function(
  String peerId,
  String kind,
  Object? payload,
);

/// 基于中继信令的控制通道实现。
///
/// 命令、回执、遥测、进程 / 蓝牙等消息都经发送出口中转：
/// - 控制端定向把命令发给被控端；
/// - 被控端执行后按 `requestId` 回送回执；
/// - 对端遥测经 [telemetry] 流透出，由上层入库。
///
/// 局域网直连 P2P（WebRTC DataChannel）为后续增强；本通道先打通中继兜底链路。
class RelayChannel implements ControlChannel {
  RelayChannel({
    required this.sender,
    required this.deviceId,
    DeviceCapability? capability,
    this.commandTimeout = const Duration(seconds: 10),
  }) : _capability = capability ?? const DeviceCapability();

  /// 消息发送出口（由上层用中继 / 直连通道适配）。
  final MessageSender sender;

  /// 本机稳定设备 ID。
  final String deviceId;

  /// 本机对外声明的能力边界。
  final DeviceCapability _capability;

  /// 命令回执等待超时。
  final Duration commandTimeout;

  /// 在途命令：requestId → 待完成回执的 Completer。
  final Map<String, Completer<CommandReceipt>> _pending = {};

  final StreamController<TelemetryPacket> _telemetryController =
      StreamController<TelemetryPacket>.broadcast();

  final StreamController<ConnectionStatus> _statusController =
      StreamController<ConnectionStatus>.broadcast();

  ConnectionStatus _status = ConnectionStatus.disconnected;

  /// 是否已释放；释放后状态 / 遥测回调静默忽略，不再向已关流投递。
  bool _disposed = false;

  @override
  Stream<ConnectionStatus> get status => _statusController.stream;

  @override
  Stream<TelemetryPacket> get telemetry => _telemetryController.stream;

  @override
  Stream<PeripheralSession> get peripheralSessions => const Stream.empty();

  /// 本机能力声明（供对端决定展示哪些入口）。
  DeviceCapability get capability => _capability;

  /// 当前连接状态。
  ConnectionStatus get statusValue => _status;

  /// 向指定对端发送一条任意消息（遥测 / 进程 / 蓝牙 / 配对等）。
  Future<void> sendTo(
    String peerId,
    String kind,
    Object? payload,
  ) =>
      sender(peerId, kind, payload);

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async {
    final requestId = 'cmd-${DateTime.now().microsecondsSinceEpoch}';
    final completer = Completer<CommandReceipt>();
    _pending[requestId] = completer;

    try {
      await sendTo(
        peerId,
        MeshMessageKind.command,
        buildCommandPayload(command, args, requestId),
      );
      return await completer.future.timeout(commandTimeout);
    } on TimeoutException {
      return CommandReceipt.failed(
        CommandError.timeout,
        '回执超时（${commandTimeout.inSeconds} 秒），对端可能无响应',
      );
    } finally {
      _pending.remove(requestId);
    }
  }

  /// 注入被控端回执；按 `requestId` 唤醒对应在途命令。
  void handleAck(String requestId, CommandReceipt receipt) {
    final completer = _pending.remove(requestId);
    completer?.complete(receipt);
  }

  /// 透出一条收到的对端遥测。
  void emitTelemetry(TelemetryPacket packet) {
    if (_disposed) return;
    _telemetryController.add(packet);
  }

  /// 更新连接状态并通知状态流。
  void setStatus(ConnectionStatus status) {
    if (_disposed) return;
    _status = status;
    _statusController.add(status);
  }

  /// 释放流与在途命令。
  void dispose() {
    _disposed = true;
    for (final completer in _pending.values) {
      completer.complete(
        CommandReceipt.failed(CommandError.failed, '通道已释放'),
      );
    }
    _pending.clear();
    _telemetryController.close();
    _statusController.close();
  }
}
