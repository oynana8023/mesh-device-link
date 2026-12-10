import 'package:ds_protocol/ds_protocol.dart';

import 'ds_control.dart';

/// 一条对端会话的聚合状态：设备身份、能力、连接状态、外设会话与心跳。
class PeerSession {
  final PeerDevice device;
  final DeviceCapability? capability;
  final ConnectionStatus status;
  final PeripheralSession? peripheral;
  final int? lastHeartbeatAt;

  const PeerSession({
    required this.device,
    this.capability,
    this.status = ConnectionStatus.disconnected,
    this.peripheral,
    this.lastHeartbeatAt,
  });

  /// 是否在线：直连需 `connected`；中继（`relay`）下只要对端心跳新鲜
  /// （[device.online]）即视为中继可达，避免中转设备恒显离线。
  bool get online =>
      device.online &&
      (status == ConnectionStatus.connected ||
          status == ConnectionStatus.relay);

  PeerSession copyWith({
    DeviceCapability? capability,
    ConnectionStatus? status,
    PeripheralSession? peripheral,
    int? lastHeartbeatAt,
    bool? online,
  }) =>
      PeerSession(
        device: device.copyWith(online: online ?? device.online),
        capability: capability ?? this.capability,
        status: status ?? this.status,
        peripheral: peripheral ?? this.peripheral,
        lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      );

  Map<String, dynamic> toJson() => {
        'device': device.toJson(),
        'capability': capability?.toJson(),
        'status': status.name,
        'peripheral': peripheral?.toJson(),
        'lastHeartbeatAt': lastHeartbeatAt,
      };

  factory PeerSession.fromJson(Map<String, dynamic> json) => PeerSession(
        device: json['device'] is Map<String, dynamic>
            ? PeerDevice.fromJson(json['device'] as Map<String, dynamic>)
            : _fallbackDevice(),
        capability: json['capability'] is Map<String, dynamic>
            ? DeviceCapability.fromJson(
                json['capability'] as Map<String, dynamic>)
            : null,
        status: decodeEnum(
          ConnectionStatus.values,
          asStringOrNull(json['status']),
          ConnectionStatus.disconnected,
        ),
        peripheral: json['peripheral'] is Map<String, dynamic>
            ? PeripheralSession.fromJson(
                json['peripheral'] as Map<String, dynamic>)
            : null,
        lastHeartbeatAt: json['lastHeartbeatAt'] is num
            ? (json['lastHeartbeatAt'] as num).toInt()
            : null,
      );

  /// 设备身份字段缺失 / 类型不符时的兜底会话视图，避免反序列化抛异常。
  static PeerDevice _fallbackDevice() => PeerDevice(
        deviceId: '',
        info: const DeviceInfo(
          deviceId: '',
          displayName: '',
          type: DeviceType.unknown,
          systemVersion: '',
        ),
        online: false,
        permissions: PermissionSet.defaults(),
      );
}
