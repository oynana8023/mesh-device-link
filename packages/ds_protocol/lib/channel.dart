/// 设备间连接通道类型。
enum ChannelMode {
  /// 局域网 P2P 直连。
  lan,

  /// P2P 打洞失败，经云端中继转发。
  relay,

  /// 未知 / 尚未建链。
  unknown,
}
