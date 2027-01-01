import 'dart:io';
import 'dart:typed_data';

/// MAC 地址：只留 6 个字节，其余形态（冒号、横线、无分隔、大写）都归一到这里。
///
/// 魔术包要按字节拼，所以不保留原始字符串 —— 留着就容易在下游各处自己再解析
/// 一遍，最后出现「有的地方认、有的地方不认」。
class MacAddress {
  const MacAddress(this.bytes);

  final List<int> bytes;

  /// 认这些写法：`00:E0:4C:AD:45:FB`、`00-E0-4C-AD-45-FB`、
  /// `00E04CAD45FB`、`00e0.4cad.45fb`。其它一律 null。
  static MacAddress? tryParse(String? raw) {
    if (raw == null) return null;
    final hex = raw.replaceAll(RegExp(r'[:\-\.\s]'), '').toLowerCase();
    if (hex.length != 12) return null;
    final bytes = <int>[];
    for (var i = 0; i < 12; i += 2) {
      final value = int.tryParse(hex.substring(i, i + 2), radix: 16);
      if (value == null) return null;
      bytes.add(value);
    }
    // 全 0 与组播位置 1 的地址不可能是网卡，发出去只会白费一次广播。
    if (bytes.every((b) => b == 0)) return null;
    if ((bytes[0] & 0x01) != 0) return null;
    return MacAddress(List<int>.unmodifiable(bytes));
  }

  String get canonical =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(':');

  @override
  String toString() => canonical;

  @override
  bool operator ==(Object other) =>
      other is MacAddress && _sameBytes(other.bytes, bytes);

  static bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(bytes);
}

/// 魔术包：6 个 0xFF + 目标 MAC 重复 16 次 = 102 字节。
///
/// 可选 SecureOn 密码（6 字节）接在最后，固件开了 SecureOn 的网卡才认；绝大多数
/// 家用机器没开，默认不带。
Uint8List buildMagicPacket(MacAddress mac, {List<int>? secureOnPassword}) {
  final builder = BytesBuilder(copy: false);
  builder.add(Uint8List(6)..fillRange(0, 6, 0xff));
  for (var i = 0; i < 16; i++) {
    builder.add(mac.bytes);
  }
  if (secureOnPassword != null && secureOnPassword.length == 6) {
    builder.add(secureOnPassword);
  }
  return builder.takeBytes();
}

/// 从对端上次的直连地址推同网段广播地址。
///
/// 跨网段魔术包无效（二层广播），所以只按 /24 推一个「看起来对」的地址；
/// 真正能不能唤醒取决于对端机器和路由器是否放行定向广播。
String? directedBroadcastFrom(String? host) {
  if (host == null || host.isEmpty) return null;
  final address = InternetAddress.tryParse(host);
  if (address == null || address.type != InternetAddressType.IPv4) return null;
  final parts = host.split('.');
  if (parts.length != 4) return null;
  return '${parts[0]}.${parts[1]}.${parts[2]}.255';
}

/// 唤醒结果：发出去了几次、发到哪些地址、失败原因。
class WakeResult {
  const WakeResult({
    required this.ok,
    this.sent = 0,
    this.addresses = const [],
    this.error = '',
  });

  const WakeResult.failed(String error)
      : this(ok: false, error: error, sent: 0, addresses: const []);

  final bool ok;
  final int sent;
  final List<String> addresses;
  final String error;
}

/// 发一个 UDP 包（地址、端口、载荷）。
typedef PacketSender = Future<void> Function(
    String address, int port, Uint8List payload);

/// Wake-on-LAN：给一个 MAC，往广播地址扔几次魔术包。
///
/// 为什么发多次：UDP 广播没人回执，丢一次就白唤醒；连发三次
/// （间隔几十毫秒）实测命中率明显更高，成本几乎为零。
class WakeOnLanService {
  WakeOnLanService({
    PacketSender? sender,
    this.port = 9,
    this.repeat = 3,
    this.interval = const Duration(milliseconds: 60),
  }) : _sender = sender;

  final int port;
  final int repeat;
  final Duration interval;
  final PacketSender? _sender;

  Future<void> _send(String address, int port, Uint8List payload) async {
    final sender = _sender;
    if (sender != null) {
      await sender(address, port, payload);
      return;
    }
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      socket.send(payload, InternetAddress(address), port);
    } finally {
      socket.close();
    }
  }

  Future<WakeResult> wake({
    required MacAddress mac,
    required List<String> addresses,
  }) async {
    final targets = <String>[];
    for (final address in addresses) {
      if (address.isEmpty || targets.contains(address)) continue;
      if (InternetAddress.tryParse(address) == null) continue;
      targets.add(address);
    }
    if (targets.isEmpty) {
      return const WakeResult.failed('no-target');
    }
    final packet = buildMagicPacket(mac);
    var sent = 0;
    Object? lastError;
    for (var round = 0; round < repeat; round++) {
      for (final address in targets) {
        try {
          await _send(address, port, packet);
          sent++;
        } catch (error) {
          lastError = error;
        }
      }
      if (round + 1 < repeat && interval > Duration.zero) {
        await Future<void>.delayed(interval);
      }
    }
    if (sent == 0) {
      return WakeResult.failed('send: ${lastError ?? 'unknown'}');
    }
    return WakeResult(ok: true, sent: sent, addresses: targets);
  }
}
