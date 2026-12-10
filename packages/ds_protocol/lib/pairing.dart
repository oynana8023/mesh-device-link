import 'device_info.dart';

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
    PairingStatus? status,
    String? channelHint,
  }) =>
      PairingRequest(
        requestId: requestId,
        peerId: peerId,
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
        requestId: json['requestId'] as String? ?? '',
        peerId: json['peerId'] as String? ?? '',
        displayName: json['displayName'] as String? ?? '',
        deviceType: DeviceType.values.byName(
          json['deviceType'] as String? ?? DeviceType.unknown.name,
        ),
        createdAt: (json['createdAt'] as num? ?? 0).toInt(),
        status: PairingStatus.values.byName(
          json['status'] as String? ?? PairingStatus.pending.name,
        ),
        channelHint: json['channelHint'] as String? ?? 'unknown',
      );
}
