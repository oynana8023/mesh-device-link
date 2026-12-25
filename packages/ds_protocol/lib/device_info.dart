import 'channel.dart';
import 'enum_decode.dart';
import 'hardware_info.dart';
import 'permission.dart';

/// 设备类型（首发：Windows + Android）
enum DeviceType {
  windows,
  android,
  unknown,
}

/// 设备身份与基础信息。
///
/// [deviceId] 为本机安装后本地生成的稳定标识，不绑定个人信息。
class DeviceInfo {
  final String deviceId;
  final String displayName;
  final DeviceType type;
  final String systemVersion;

  const DeviceInfo({
    required this.deviceId,
    required this.displayName,
    required this.type,
    required this.systemVersion,
  });

  DeviceInfo copyWith({
    String? deviceId,
    String? displayName,
    DeviceType? type,
    String? systemVersion,
  }) {
    return DeviceInfo(
      deviceId: deviceId ?? this.deviceId,
      displayName: displayName ?? this.displayName,
      type: type ?? this.type,
      systemVersion: systemVersion ?? this.systemVersion,
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'displayName': displayName,
        'type': type.name,
        'systemVersion': systemVersion,
      };

  factory DeviceInfo.fromJson(Map<String, dynamic> json) => DeviceInfo(
        deviceId: asStringOrEmpty(json['deviceId']),
        displayName: asStringOrEmpty(json['displayName']),
        type: decodeEnum(
          DeviceType.values,
          asStringOrNull(json['type']),
          DeviceType.unknown,
        ),
        systemVersion: asStringOrEmpty(json['systemVersion']),
      );
}

/// 本机视角下的一个对端设备会话视图。
class PeerDevice {
  /// 设备稳定标识。
  final String deviceId;

  /// 设备基础信息。
  final DeviceInfo info;

  /// 当前是否在线。
  final bool online;

  /// 本机已授予该对端的权限集合。
  final PermissionSet permissions;

  /// 最后一次心跳时间（Unix 毫秒），未知为 null。
  final int? lastHeartbeatAt;

  /// 当前连接通道类型。
  final ChannelMode channel;

  /// 对端直连地址（`host:port`），仅局域网直连发现时携带；中继对端为 null。
  final String? address;

  /// 静态硬件规格快照；对端尚未上报或为 null 时不展示硬件分区。
  final HardwareInfo? hardware;

  const PeerDevice({
    required this.deviceId,
    required this.info,
    required this.online,
    required this.permissions,
    this.lastHeartbeatAt,
    this.channel = ChannelMode.unknown,
    this.address,
    this.hardware,
  });

  PeerDevice copyWith({
    bool? online,
    PermissionSet? permissions,
    int? lastHeartbeatAt,
    ChannelMode? channel,
    String? address,
    HardwareInfo? hardware,
  }) {
    return PeerDevice(
      deviceId: deviceId,
      info: info,
      online: online ?? this.online,
      permissions: permissions ?? this.permissions,
      lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      channel: channel ?? this.channel,
      address: address ?? this.address,
      hardware: hardware ?? this.hardware,
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'info': info.toJson(),
        'online': online,
        'permissions': permissions.toJson(),
        'lastHeartbeatAt': lastHeartbeatAt,
        'channel': channel.name,
        'address': address,
        'hardware': hardware?.toJson(),
      };

  factory PeerDevice.fromJson(Map<String, dynamic> json) => PeerDevice(
        deviceId: asStringOrEmpty(json['deviceId']),
        info: json['info'] is Map<String, dynamic>
            ? DeviceInfo.fromJson(json['info'] as Map<String, dynamic>)
            : DeviceInfo(
                deviceId: '',
                displayName: '',
                type: DeviceType.unknown,
                systemVersion: '',
              ),
        online: asBoolOr(json['online'], false),
        permissions: json['permissions'] is Map<String, dynamic>
            ? PermissionSet.fromJson(
                json['permissions'] as Map<String, dynamic>)
            : PermissionSet.defaults(),
        lastHeartbeatAt: asNullableNonNegativeInt(json['lastHeartbeatAt']),
        channel: decodeEnum(
          ChannelMode.values,
          asStringOrNull(json['channel']),
          ChannelMode.unknown,
        ),
        address: asStringOrNull(json['address']),
        hardware: json['hardware'] is Map<String, dynamic>
            ? HardwareInfo.fromJson(json['hardware'] as Map<String, dynamic>)
            : null,
      );
}
