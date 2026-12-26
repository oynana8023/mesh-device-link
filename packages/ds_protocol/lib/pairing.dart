import 'device_info.dart';
import 'enum_decode.dart';

/// 配对请求状态。
enum PairingStatus {
  pending,
  accepted,
  declined,
  expired,
}

/// 一条配对请求 / 配对记录。
class PairingRequest {
  final String requestId;
  final String peerId;
  final String displayName;
  final DeviceType deviceType;
  final int createdAt;
  final PairingStatus status;

  /// 通道提示（lan / relay / unknown）。
  final String channelHint;

  const PairingRequest({
    required this.requestId,
    required this.peerId,
    required this.displayName,
    required this.deviceType,
    required this.createdAt,
    this.status = PairingStatus.pending,
    this.channelHint = 'unknown',
  });

  PairingRequest copyWith({
    String? peerId,
    PairingStatus? status,
    String? channelHint,
  }) =>
      PairingRequest(
        requestId: requestId,
        peerId: peerId ?? this.peerId,
        displayName: displayName,
        deviceType: deviceType,
        createdAt: createdAt,
        status: status ?? this.status,
        channelHint: channelHint ?? this.channelHint,
      );

  Map<String, dynamic> toJson() => {
        'requestId': requestId,
        'peerId': peerId,
        'displayName': displayName,
        'deviceType': deviceType.name,
        'createdAt': createdAt,
        'status': status.name,
        'channelHint': channelHint,
      };

  factory PairingRequest.fromJson(Map<String, dynamic> json) => PairingRequest(
        requestId: asStringOrNull(json['requestId']) ?? '',
        peerId: asStringOrNull(json['peerId']) ?? '',
        displayName: asStringOrNull(json['displayName']) ?? '',
        deviceType: decodeEnum(
          DeviceType.values,
          asStringOrNull(json['deviceType']),
          DeviceType.unknown,
        ),
        // 兼容旧拼写 `createAt`（老插件 / 桌面端历史互通）；toJson 仍写 `createdAt`。
        createdAt: asNonNegativeInt(json['createdAt'] ?? json['createAt'], 0),
        status: decodeEnum(
          PairingStatus.values,
          asStringOrNull(json['status']),
          PairingStatus.pending,
        ),
        channelHint: asStringOrNull(json['channelHint']) ?? 'unknown',
      );
}
