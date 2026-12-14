import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ds_control.dart';

/// 建立一条到对端 TCP 连接的工厂；真机直接用 [Socket.connect]，测试可注入桩。
typedef SocketConnector = Future<Socket> Function(String host, int port);

/// 在本机端口监听入站 TCP 连接的工厂；真机直接用 [ServerSocket.bind]。
typedef ServerSocketBinder = Future<ServerSocket> Function(int port);

/// 一帧完整消息已解码出口。
typedef FrameHandler = void Function(Map<String, dynamic> frame);

/// 连接状态变化出口（与 [ControlChannel.status] 对齐）。
typedef StatusHandler = void Function(ConnectionStatus status);

enum _LinkMode { client, server }

/// 指数退避等待时长：首次为 [initial]，之后按倍率随次数增长，封顶 [max]。
Duration backoffDelay(
  int attempt,
  Duration initial,
  Duration max,
  double factor,
) {
  if (attempt <= 0) return initial;
  final scaled = initial.inMilliseconds * factor * attempt;
  final capped =
      scaled > max.inMilliseconds ? max.inMilliseconds : scaled.round();
  return Duration(milliseconds: capped);
}

/// 局域网 TCP 直连链路层。
///
/// 只负责传输层：给定对端地址建链、按换行 JSON 帧收发、断线检测与客户端
/// 指数退避重连；消息语义（命令 / 回执 / 遥测）由上层 [P2pDirectChannel] 解析。
///
/// - 客户端模式：主动 [host]:[port] 建链，断线后按退避策略自动重连；
/// - 服务端模式：在 [port] 监听，接受首个活跃连接，新连接替换旧连接。
///
/// WebRTC DataChannel 打洞属后续增强；本类基于可靠 TCP，不做 NATP 穿透假设。
class P2pTcpLink {
  P2pTcpLink.client({
    required this.host,
    required this.port,
    this.onFrame,
    this.onStatus,
    this.reconnect = true,
    this.initialReconnectDelay = const Duration(seconds: 1),
    this.maxReconnectDelay = const Duration(seconds: 30),
    this.reconnectFactor = 2.0,
    SocketConnector? connector,
  })  : _mode = _LinkMode.client,
        _connector = connector ?? _defaultConnector,
        _binder = null;

  P2pTcpLink.server({
    required this.port,
    this.onFrame,
    this.onStatus,
    ServerSocketBinder? binder,
  })  : _mode = _LinkMode.server,
        host = null,
        reconnect = false,
        initialReconnectDelay = Duration.zero,
        maxReconnectDelay = Duration.zero,
        reconnectFactor = 1,
        _connector = null,
        _binder = binder ?? _defaultBinder;

  /// 客户端要连接的对端主机（服务端模式为 null）。
  final String? host;

  /// 端口：客户端为对端端口，服务端为本地监听端口。
  final int port;

  /// 入站完整帧回调。
  FrameHandler? onFrame;

  /// 连接状态回调。
  StatusHandler? onStatus;

  /// 装配时挂接入站帧 / 状态回调；不传的回调保持原值。
  void bindHandlers({FrameHandler? onFrame, StatusHandler? onStatus}) {
    this.onFrame = onFrame ?? this.onFrame;
    this.onStatus = onStatus ?? this.onStatus;
  }

  /// 客户端断线后是否自动重连。
  final bool reconnect;

  /// 首次重连等待。
  final Duration initialReconnectDelay;

  /// 重连等待上限（封顶）。
  final Duration maxReconnectDelay;

  /// 退避倍率。
  final double reconnectFactor;

  final _LinkMode _mode;
  final SocketConnector? _connector;
  final ServerSocketBinder? _binder;

  static Future<Socket> _defaultConnector(String host, int port) =>
      Socket.connect(host, port);

  static Future<ServerSocket> _defaultBinder(int port) =>
      ServerSocket.bind(InternetAddress.anyIPv4, port);

  Socket? _socket;
  ServerSocket? _server;
  StreamSubscription<String>? _socketSub;
  StreamSubscription<Socket>? _serverSub;
  Timer? _reconnectTimer;

  ConnectionStatus _status = ConnectionStatus.disconnected;
  int _attempt = 0;
  bool _disposed = false;
  bool _starting = false;

  /// 当前连接状态。
  ConnectionStatus get status => _status;

  /// 服务端实际监听端口（系统分配端口后可用）；未绑定为 null。
  int? get boundPort => _server?.port;

  /// 启动链路：客户端发起连接，服务端开始监听。重复调用安全。
  Future<void> start() async {
    if (_disposed || _starting) return;
    _starting = true;
    try {
      if (_mode == _LinkMode.client) {
        await _connectClient();
      } else {
        await _bindServer();
      }
    } finally {
      _starting = false;
    }
  }

  Future<void> _connectClient() async {
    if (_disposed) return;
    final target = host;
    if (target == null) return;
    _setStatus(ConnectionStatus.connecting);
    try {
      final socket = await _connector!(target, port);
      if (_disposed) {
        await socket.close();
        return;
      }
      _attachSocket(socket);
      _attempt = 0;
      _setStatus(ConnectionStatus.connected);
    } catch (_) {
      if (!_disposed) {
        _setStatus(ConnectionStatus.disconnected);
        _scheduleReconnect();
      }
    }
  }

  Future<void> _bindServer() async {
    if (_disposed) return;
    _setStatus(ConnectionStatus.connecting);
    try {
      final server = await _binder!(port);
      if (_disposed) {
        await server.close();
        return;
      }
      _server = server;
      _serverSub = server.listen(_onIncoming, onError: (_) {
        if (!_disposed) _setStatus(ConnectionStatus.disconnected);
      });
      _setStatus(ConnectionStatus.connected);
    } catch (_) {
      if (!_disposed) _setStatus(ConnectionStatus.disconnected);
    }
  }

  void _onIncoming(Socket socket) {
    if (_disposed) {
      socket.close();
      return;
    }
    // 服务端以首个 / 最新活跃连接为准，替换旧连接。
    _attachSocket(socket);
    _setStatus(ConnectionStatus.connected);
  }

  void _attachSocket(Socket socket) {
    final old = _socket;
    _socketSub?.cancel();
    if (old != null && old != socket) {
      old.close();
    }
    _socket = socket;
    final decoder = FrameDecoder();
    _socketSub =
        socket.map((event) => utf8.decode(event, allowMalformed: true)).listen(
      (chunk) {
        for (final frame in decoder.addChunk(chunk)) {
          onFrame?.call(frame);
        }
      },
      onDone: _onSocketClosed,
      onError: (_) => _onSocketClosed(),
    );
  }

  void _onSocketClosed() {
    if (_disposed) return;
    _socketSub?.cancel();
    _socketSub = null;
    _socket?.close();
    _socket = null;
    _setStatus(ConnectionStatus.disconnected);
    if (_mode == _LinkMode.client) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || !reconnect || _mode != _LinkMode.client) return;
    _reconnectTimer?.cancel();
    final delay = _backoffDelay(_attempt);
    _attempt += 1;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!_disposed) _connectClient();
    });
  }

  Duration _backoffDelay(int attempt) => backoffDelay(
        attempt,
        initialReconnectDelay,
        maxReconnectDelay,
        reconnectFactor,
      );

  /// 发送一帧；链路未连接时返回 false，不抛异常。
  Future<bool> sendFrame(Map<String, dynamic> payload) async {
    final socket = _socket;
    if (_disposed || socket == null) return false;
    try {
      socket.write(encodeFrame(payload));
      await socket.flush();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _setStatus(ConnectionStatus next) {
    if (_status == next) return;
    _status = next;
    onStatus?.call(next);
  }

  /// 把链路发送出口适配为通道定向发送器。
  ///
  /// 单条 TCP 对应单个对端，[peerId] 仅作调用方记录；帧信封与中继对齐为
  /// `{from, kind, payload}`，`from` 为本机设备 ID，供对端收件箱按身份鉴权。
  MessageSender tcpLinkSender(String localDeviceId) =>
      (peerId, kind, payload) => sendFrame({
            'from': localDeviceId,
            'kind': kind,
            'payload': payload,
          });

  /// 释放连接、监听与重连定时器。
  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _socketSub?.cancel();
    await _serverSub?.cancel();
    await _socket?.close();
    await _server?.close();
    _socket = null;
    _server = null;
    _socketSub = null;
    _serverSub = null;
    if (_status != ConnectionStatus.disconnected) {
      _setStatus(ConnectionStatus.disconnected);
    }
  }
}
