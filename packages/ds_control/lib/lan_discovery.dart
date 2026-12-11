import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

/// 局域网发现启动失败（端口占用、无多播/广播权限等）。
class LanDiscoveryException implements Exception {
  final String message;
  LanDiscoveryException(this.message);

  @override
  String toString() => message;
}

class _LanPeer {
  final DeviceInfo info;
  final String address;
  final int lastSeenMs;

  const _LanPeer({
    required this.info,
    required this.address,
    required this.lastSeenMs,
  });
}

/// 局域网自动发现服务：同一网段内周期广播本机身份，同时监听其他设备的
/// 宣告包，自动列出可达对端，全程无需手动填写 IP。
///
/// 发现通道与中继（[RelayClient]）并列：局域网直连优先，中继做跨网兜底。
/// 真实多播锁 / 网卡枚举等原生能力由平台侧车后续接入，本类负责 Dart 层
/// 的宣告、监听与新鲜度判定。
class LanDiscovery {
  LanDiscovery({
    required this.deviceId,
    required this.info,
    this.port = 37021,
    this.directTcpPort = 37022,
    this.announceInterval = const Duration(seconds: 3),
    this.onlineTtl = const Duration(seconds: 10),
    bool announceEnabled = true,
  }) : _announceEnabled = announceEnabled;

  /// 本机稳定设备 ID。
  final String deviceId;

  /// 本机对外展示信息（名称 / 类型 / 版本等）。
  final Map<String, dynamic> info;

  /// 宣告与监听共用的 UDP 端口。
  final int port;

  /// 局域网 TCP 直连监听端口；宣告包携带该端口，供对端主动建链。
  final int directTcpPort;

  /// 宣告包发送周期。
  final Duration announceInterval;

  /// 对端心跳新鲜度 TTL：超过未再收到宣告即视为离线。
  final Duration onlineTtl;

  /// 是否向同网段宣告本机；关闭后仍监听其他设备，但不被发现。
  bool _announceEnabled;

  /// 动态切换是否对外宣告本机（对应设置页"局域网可发现"）。
  set announceEnabled(bool value) => _announceEnabled = value;

  bool get announceEnabled => _announceEnabled;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  StreamSubscription<RawSocketEvent>? _sub;
  final Map<String, _LanPeer> _peers = {};
  bool _started = false;

  /// 启动监听并开始周期宣告。重复调用安全。
  Future<void> start() async {
    if (_started) return;
    RawDatagramSocket socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
      );
    } catch (e) {
      throw LanDiscoveryException('局域网发现启动失败：$e');
    }
    socket.broadcastEnabled = true;
    _socket = socket;
    _sub = socket.listen(_onDatagram);
    _sendAnnounce();
    _announceTimer = Timer.periodic(announceInterval, (_) => _sendAnnounce());
    _started = true;
  }

  void _sendAnnounce() {
    final socket = _socket;
    if (socket == null || !_announceEnabled) return;
    final payload = jsonEncode({
      'type': 'announce',
      'deviceId': deviceId,
      'info': info,
      'tcpPort': directTcpPort,
      'ts': DateTime.now().millisecondsSinceEpoch,
    });
    socket.send(utf8.encode(payload), InternetAddress('255.255.255.255'), port);
  }

  void _onDatagram(RawSocketEvent event) {
    final socket = _socket;
    if (event != RawSocketEvent.read || socket == null) return;
    final datagram = socket.receive();
    if (datagram == null) return;
    _handlePacket(datagram.data, '${datagram.address.host}:${datagram.port}');
  }

  void _handlePacket(Uint8List data, String address) {
    final peer = parseAnnounce(data, address, deviceId);
    if (peer == null) return;
    _peers[peer.deviceId] = _LanPeer(
      info: peer.info,
      address: peer.address ?? address,
      lastSeenMs: peer.lastHeartbeatAt ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 解析一条局域网宣告包；返回对端设备信息，无法识别 / 本机包返回 null。
  ///
  /// 纯函数便于离线单测；[address] 为数据报来源 `host:udpPort`，解析后
  /// 直连地址改写为 `host:tcpPort`（tcpPort 取自宣告包，缺省 [defaultTcpPort]）。
  static PeerDevice? parseAnnounce(
    Uint8List data,
    String address,
    String selfId, {
    int defaultTcpPort = 37022,
  }) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map<String, dynamic>) return null;
      body = decoded;
    } catch (_) {
      return null;
    }
    final peerId = asStringOrNull(body['deviceId']);
    if (peerId == null || peerId == selfId) return null;
    if (body['type'] != 'announce') return null;

    final rawInfo = body['info'];
    final infoMap = rawInfo is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawInfo)
        : <String, dynamic>{};
    infoMap['deviceId'] = peerId;
    final ts =
        asNumOr(body['ts'], DateTime.now().millisecondsSinceEpoch).toInt();
    final tcpPort = asNumOr(body['tcpPort'], defaultTcpPort).toInt();
    final host = address.contains(':')
        ? address.substring(0, address.lastIndexOf(':'))
        : address;
    return PeerDevice(
      deviceId: peerId,
      info: DeviceInfo.fromJson(infoMap),
      online: true,
      permissions: PermissionSet.defaults(),
      lastHeartbeatAt: ts,
      channel: ChannelMode.lan,
      address: '$host:$tcpPort',
    );
  }

  /// 取当前新鲜（TTL 内）的局域网对端；过期条目在此一并清除。
  List<PeerDevice> discoverPeers() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _peers.removeWhere((_, p) => !isFresh(p.lastSeenMs, onlineTtl, now));
    return _peers.entries
        .map((e) => PeerDevice(
              deviceId: e.key,
              info: e.value.info,
              online: true,
              permissions: PermissionSet.defaults(),
              lastHeartbeatAt: e.value.lastSeenMs,
              channel: ChannelMode.lan,
              address: e.value.address,
            ))
        .toList();
  }

  /// 心跳是否仍在新鲜 TTL 内；纯函数便于离线单测。
  static bool isFresh(int lastSeenMs, Duration ttl, int nowMs) =>
      nowMs - lastSeenMs <= ttl.inMilliseconds;

  /// 释放 socket 与定时器，清空已知对端。
  void dispose() {
    _announceTimer?.cancel();
    _sub?.cancel();
    _socket?.close();
    _socket = null;
    _peers.clear();
    _started = false;
  }
}
