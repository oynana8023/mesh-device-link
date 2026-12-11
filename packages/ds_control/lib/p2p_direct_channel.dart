import 'dart:async';

import 'package:ds_protocol/ds_protocol.dart';

import 'ds_control.dart';

/// 局域网 TCP 直连通道。
///
/// 与 [RelayChannel] 同构：命令在途去重、回执按 `requestId` 唤醒、遥测透出、
/// 连接状态流。底层 Socket 的监听 / 连接 / 断线重连由平台在真机环境接入；
/// 本类聚焦协议层：帧收发对接、命令回执匹配与状态出口。
class P2pDirectChannel implements ControlChannel {
  P2pDirectChannel({
    required this.deviceId,
    DeviceCapability? capability,
    this.commandTimeout = const Duration(seconds: 10),
    MessageSender? sender,
  })  : _capability = capability ?? const DeviceCapability(),
        _sender = sender;

  /// 本机稳定设备 ID。
  final String deviceId;

  /// 本机对外声明的能力边界。
  final DeviceCapability _capability;

  /// 命令回执等待超时。
  final Duration commandTimeout;

  /// 消息发送出口（真机环境接到 Socket；测试可注入桩）。
  MessageSender? _sender;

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

  /// 替换发送出口（真机 Socket 接入后调用）。
  void attachSender(MessageSender sender) => _sender = sender;

  /// 向指定对端发送一条任意消息。
  Future<void> sendTo(
    String peerId,
    String kind,
    Object? payload,
  ) {
    final sender = _sender;
    if (sender == null) {
      return Future.error(StateError('直连通道未接入发送出口'));
    }
    return sender(peerId, kind, payload);
  }

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async {
    final requestId = 'p2p-${DateTime.now().microsecondsSinceEpoch}';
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
        '直连回执超时（${commandTimeout.inSeconds} 秒），对端可能无响应',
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
