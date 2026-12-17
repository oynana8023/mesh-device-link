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
///
/// 宣告同时走「定向广播」与「本地组播」两条轨道：部分路由器 / 安卓机型
/// 会丢弃定向广播，加入组播组作为兜底。绑定、收包、解析失败与监听异常
/// 经 [onLog] 回调上抛，不再静默吞错，便于真机定位「包没到」还是「解析失败」。
class LanDiscovery {
  LanDiscovery({
    required this.deviceId,
    required this.info,
    this.port = 37021,
    this.directTcpPort = 37022,
    this.announceInterval = const Duration(seconds: 3),
    this.onlineTtl = const Duration(seconds: 10),
    this.multicastGroup = '239.255.255.250',
    this.onLog,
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

  /// 本地组播组地址（SSDP 常用组段）；与定向广播互为兜底。
  final String multicastGroup;

  /// 发现链路可观测日志回调：绑定、组播加入、收包、解析失败、监听异常。
  /// 可后置赋值，便于在仓库装配完成后回填审计出口。
  void Function(String message)? onLog;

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

  /// 最近一次启动 / 监听错误；无错误为 null。
  String? _lastError;
  String? get lastError => _lastError;

  /// 已成功识别并纳入的对端宣告包计数。
  int _receivedCount = 0;
  int get receivedCount => _receivedCount;

  /// 收到但无法识别 / 不属于本机的外部包计数（采样打印日志）。
  int _unrecognizedCount = 0;
  int get unrecognizedCount => _unrecognizedCount;

  /// 最近一次全局 / 子网广播发送失败原因；成功后清空。
  String? _lastBroadcastError;
  String? get lastBroadcastError => _lastBroadcastError;

  /// 最近一次组播发送失败原因；成功后清空。
  String? _lastMulticastError;
  String? get lastMulticastError => _lastMulticastError;

  /// 本机非回环 IPv4 地址（诊断 / 子网广播兜底用），枚举失败为空。
  List<InternetAddress> _localAddresses = [];

  /// 由本机各 IPv4 推导的 C 类子网广播地址（`a.b.c.255`），逐接口去重保留。
  /// 多接口场景（手机同时挂蜂窝 + 热点 softap）下，单取首个地址会漏掉热点
  /// 网段的子网广播，故对每个本机地址分别推导。
  List<String> _subnetBroadcasts = [];

  /// 本机 IPv4 地址列表（字符串形式），供诊断面板核对同网段。
  List<String> get localAddresses =>
      _localAddresses.map((a) => a.host).toList(growable: false);

  void _log(String message) {
    onLog?.call(message);
  }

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
      _lastError = '绑定 UDP 端口 $port 失败：$e';
      _log(_lastError!);
      throw LanDiscoveryException(_lastError!);
    }
    socket.broadcastEnabled = true;
    // 组播TTL限制在本子网内，关闭组播回环避免收到自己的包；Dart:io 不暴露
    // 组播组加入（joinGroup），真正组播组接纳仍待原生侧车，这里只做发送兜底。
    socket.multicastHops = 1;
    socket.multicastLoopback = false;
    _socket = socket;

    // 说明：Dart:io 的 RawDatagramSocket 不暴露组播组加入 / 退出接口，
    // 组播宣告作为发送兜底；真正的组播组加入待原生侧车接入。
    _log('已配置组播兜底发送 $multicastGroup，监听 UDP $port');
    unawaited(_enumerateInterfaces());

    _sub = socket.listen(
      _onDatagram,
      onError: (Object e) {
        _lastError = '发现监听异常：$e';
        _log(_lastError!);
      },
    );
    _sendAnnounce();
    _announceTimer = Timer.periodic(announceInterval, (_) => _sendAnnounce());
    _started = true;
    _log('局域网发现已启动（UDP $port，广播 + 组播兜底 $multicastGroup）');
  }

  /// 枚举本机非回环 IPv4，推导子网广播地址；失败保持空列表，不阻断发现。
  Future<void> _enumerateInterfaces() async {
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final addrs = <InternetAddress>[];
      for (final iface in ifaces) {
        addrs.addAll(iface.addresses);
      }
      _localAddresses = addrs;
      _subnetBroadcasts = subnetBroadcastsFor(addrs);
    } catch (_) {
      _localAddresses = [];
      _subnetBroadcasts = [];
    }
  }

  /// 静态纯函数：由一组 IPv4 分别推导 C 类子网广播 `a.b.c.255`，去重保序；
  /// 非法地址跳过。多接口（蜂窝 + 热点 softap）下逐接口覆盖，避免漏推热点网段。
  static List<String> subnetBroadcastsFor(List<InternetAddress> addrs) {
    final broadcasts = <String>[];
    for (final addr in addrs) {
      final broadcast = subnetBroadcastFor(addr);
      if (broadcast != null && !broadcasts.contains(broadcast)) {
        broadcasts.add(broadcast);
      }
    }
    return broadcasts;
  }

  /// 静态纯函数：由一个 IPv4 推导 C 类子网广播 `a.b.c.255`；非法返回 null。
  static String? subnetBroadcastFor(InternetAddress addr) {
    final parts = addr.host.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.255';
  }

  void _sendAnnounce() {
    final socket = _socket;
    if (socket == null || !_announceEnabled) return;
    final payload = utf8.encode(jsonEncode({
      'type': 'announce',
      'deviceId': deviceId,
      'info': info,
      'tcpPort': directTcpPort,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }));
    // 全局定向广播：覆盖普通网段广播发现。
    _sendTo(socket, payload, '255.255.255.255', '全局广播');
    // 子网定向广播兜底：逐接口推送，覆盖蜂窝 / 热点 softap 等多接口网段。
    for (final subnet in _subnetBroadcasts) {
      _sendTo(socket, payload, subnet, '子网广播');
    }
    // 组播兜底：部分路由器 / 机型丢弃定向广播，组播通常可达。
    try {
      socket.send(payload, InternetAddress(multicastGroup), port);
      _lastMulticastError = null;
    } catch (e) {
      _lastMulticastError = describeSendError(e);
      _log('组播宣告发送失败：$e');
    }
  }

  /// 把 UDP 发送底层异常映射为可读诊断：EPERM / Operation not permitted
  /// （errno = 1）在 Android 上通常是本地网络 / 附近设备权限未授予，或当前仅有
  /// 移动数据、未连接 WiFi，系统拦截了本地发包。其余异常保留原始信息便于排查。
  static String describeSendError(Object e) {
    final raw = '$e';
    final permDenied = raw.contains('Operation not permitted') ||
        raw.contains('EPERM') ||
        raw.contains('errno = 1');
    if (!permDenied) return raw;
    return '本地网络发包被系统拒绝（EPERM）：通常是附近设备 / 本地网络权限未授予，'
        '或当前仅有移动数据、未连 WiFi。请到系统设置允许附近设备 / 本地网络权限，'
        '确认两端连同一 WiFi 后重试（原始：$raw）';
  }

  /// 单条宣告发送容错：失败记录明细并写日志，不抛入监听错误流污染状态。
  void _sendTo(
    RawDatagramSocket socket,
    Uint8List payload,
    String address,
    String label,
  ) {
    try {
      socket.send(payload, InternetAddress(address), port);
      _lastBroadcastError = null;
    } catch (e) {
      _lastBroadcastError = describeSendError(e);
      _log('$label 宣告发送失败（$address）：$e');
    }
  }

  void _onDatagram(RawSocketEvent event) {
    final socket = _socket;
    if (event != RawSocketEvent.read || socket == null) return;
    try {
      final datagram = socket.receive();
      if (datagram == null) return;
      _handlePacket(datagram.data, '${datagram.address.host}:${datagram.port}');
    } catch (e) {
      _lastError = '接收发现包异常：$e';
      _log(_lastError!);
    }
  }

  void _handlePacket(Uint8List data, String address) {
    final result = parseAnnounceWithReason(data, address, deviceId);
    final peer = result.peer;
    if (peer == null) {
      // 本机自环包不计数、不打日志；其余外部包统计无法识别次数并打印具体原因。
      if (result.reason == '本机自环包') return;
      _unrecognizedCount++;
      if (_unrecognizedCount <= 5 || _unrecognizedCount % 20 == 0) {
        _log('收到无法识别的发现包（$address）：${result.reason ?? '未知原因'}，已忽略');
      }
      return;
    }
    _receivedCount++;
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
    return parseAnnounceWithReason(
      data,
      address,
      selfId,
      defaultTcpPort: defaultTcpPort,
    ).peer;
  }

  /// 解析宣告包并附带拒绝原因；[peer] 为 null 时 [reason] 说明被忽略原因，
  /// 便于真机在诊断面板定位是 JSON 非法、缺字段还是类型不符。
  static ({PeerDevice? peer, String? reason}) parseAnnounceWithReason(
    Uint8List data,
    String address,
    String selfId, {
    int defaultTcpPort = 37022,
  }) {
    Map<String, dynamic> body;
    try {
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map<String, dynamic>) {
        return (peer: null, reason: '包体非 JSON 对象');
      }
      body = decoded;
    } catch (_) {
      return (peer: null, reason: 'JSON 解码失败');
    }
    final peerId = asStringOrNull(body['deviceId']);
    if (peerId == null) return (peer: null, reason: '缺少 deviceId');
    if (peerId == selfId) return (peer: null, reason: '本机自环包');
    if (body['type'] != 'announce') {
      return (peer: null, reason: "type 非 announce（${body['type']}）");
    }

    final rawInfo = body['info'];
    final infoMap = rawInfo is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawInfo)
        : <String, dynamic>{};
    infoMap['deviceId'] = peerId;
    final ts =
        asNonNegativeInt(body['ts'], DateTime.now().millisecondsSinceEpoch);
    final rawPort = asNumOr(body['tcpPort'], defaultTcpPort).toInt();
    final tcpPort =
        (rawPort >= 1 && rawPort <= 65535) ? rawPort : defaultTcpPort;
    final host = address.contains(':')
        ? address.substring(0, address.lastIndexOf(':'))
        : address;
    return (
      peer: PeerDevice(
        deviceId: peerId,
        info: DeviceInfo.fromJson(infoMap),
        online: true,
        permissions: PermissionSet.defaults(),
        lastHeartbeatAt: ts,
        channel: ChannelMode.lan,
        address: '$host:$tcpPort',
      ),
      reason: null,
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
  ///
  /// 负时间戳与未来时间戳均视为不可信：对端包可被伪造巨大 ts 实现永不超时，
  /// 故未来心跳不纳入新鲜判定，直接判过期。
  static bool isFresh(int lastSeenMs, Duration ttl, int nowMs) {
    if (lastSeenMs < 0 || lastSeenMs > nowMs) return false;
    return nowMs - lastSeenMs <= ttl.inMilliseconds;
  }

  /// 释放 socket 与定时器，清空已知对端。
  void dispose() {
    _announceTimer?.cancel();
    _sub?.cancel();
    final socket = _socket;
    if (socket != null) {
      socket.close();
    }
    _socket = null;
    _peers.clear();
    _localAddresses = [];
    _subnetBroadcasts = [];
    _started = false;
  }
}
