/// 消息类型，对应 docs/03 架构 5.1 通用信封。
enum PacketType {
  /// 遥测上报。
  telemetry,

  /// 控制命令。
  command,

  /// 文件目录清单。
  fileListing,

  /// 文件传输分片。
  fileTransfer,

  /// 媒体串流（摄像头 / 麦克风 / 喇叭 / 收音机）。
  mediaStream,

  /// 配对握手。
  pairing,

  /// 心跳保活。
  heartbeat,

  /// 回执确认。
  ack,
}

/// 跨设备消息通用信封。
///
/// 所有通道（P2P DataChannel / 中继）收发的消息都包成该结构。
class Packet {
  /// 协议版本标识。
  static const String protocol = 'device-mesh/1';

  final PacketType packetType;
  final String deviceId;
  final String? peerId;
  final int timestamp;
  final String requestId;
  final Map<String, dynamic> payload;

  /// 配对密钥签名（可选，应用层完整性校验）。
  final String? signature;

  const Packet({
    required this.packetType,
    required this.deviceId,
    required this.timestamp,
    required this.requestId,
    this.peerId,
    this.payload = const {},
    this.signature,
  });

  Map<String, dynamic> toJson() => {
        'protocol': protocol,
        'packetType': packetType.name,
        'deviceId': deviceId,
        'peerId': peerId,
        'timestamp': timestamp,
        'requestId': requestId,
        'payload': payload,
        'signature': signature,
      };

  factory Packet.fromJson(Map<String, dynamic> json) => Packet(
        packetType: PacketType.values.byName(
          json['packetType'] as String? ?? PacketType.heartbeat.name,
        ),
        deviceId: json['deviceId'] as String,
        peerId: json['peerId'] as String?,
        timestamp: json['timestamp'] as int,
        requestId: json['requestId'] as String? ?? '',
        payload: (json['payload'] as Map? ?? {}).cast<String, dynamic>(),
        signature: json['signature'] as String?,
      );
}
