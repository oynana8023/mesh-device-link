import 'enum_decode.dart';

/// 外设复用角色：手机（或任一端）作为另一端的外置设备。
enum PeripheralRole {
  /// 外置摄像头（视频流回传）。
  camera,

  /// 外置麦克风（音频采集回传）。
  microphone,

  /// 外置喇叭（音频外放）。
  speaker,

  /// 收音 / 收音机扩展。
  radio,

  /// 副屏扩展：桌面画面推送到本机屏幕（本机为接收渲染方）。
  extendedScreen,
}

/// 某一端对某个外设角色的能力声明。
class PeripheralCapability {
  final PeripheralRole role;

  /// 当前设备是否支持该角色。
  final bool available;

  /// 不可用原因 / 备注（如"无后置摄像头""音频通道受限"）。
  final String? note;

  const PeripheralCapability({
    required this.role,
    this.available = false,
    this.note,
  });

  Map<String, dynamic> toJson() => {
        'role': role.name,
        'available': available,
        'note': note,
      };

  factory PeripheralCapability.fromJson(Map<String, dynamic> json) =>
      PeripheralCapability(
        role: decodeEnum(
          PeripheralRole.values,
          asStringOrNull(json['role']),
          PeripheralRole.camera,
        ),
        available: asBoolOr(json['available'], false),
        note: asStringOrNull(json['note']),
      );
}

/// 一条外设角色会话：某端把自己的某角色提供给对端使用。
class PeripheralSession {
  /// 会话 ID。
  final String sessionId;

  /// 提供的角色。
  final PeripheralRole role;

  /// 会话是否处于活跃状态。
  final bool active;

  /// 使用方（对端）设备 ID。
  final String? peerId;

  /// 开始时间（Unix 毫秒）。
  final int? startedAt;

  const PeripheralSession({
    required this.sessionId,
    required this.role,
    this.active = false,
    this.peerId,
    this.startedAt,
  });

  PeripheralSession copyWith({
    bool? active,
    String? peerId,
    int? startedAt,
  }) =>
      PeripheralSession(
        sessionId: sessionId,
        role: role,
        active: active ?? this.active,
        peerId: peerId ?? this.peerId,
        startedAt: startedAt ?? this.startedAt,
      );

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'role': role.name,
        'active': active,
        'peerId': peerId,
        'startedAt': startedAt,
      };

  factory PeripheralSession.fromJson(Map<String, dynamic> json) =>
      PeripheralSession(
        sessionId: asStringOrNull(json['sessionId']) ?? '',
        role: decodeEnum(
          PeripheralRole.values,
          asStringOrNull(json['role']),
          PeripheralRole.camera,
        ),
        active: asBoolOr(json['active'], false),
        peerId: asStringOrNull(json['peerId']),
        startedAt: (json['startedAt'] is num
            ? (json['startedAt'] as num).toInt()
            : null),
      );
}
