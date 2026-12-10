/// 通知类别。
enum NotificationKind { message, call, alert, media, other }

/// 一条来自对端设备的通知 / 提醒（只读）。
///
/// 仅在 [Permission.readNotification] 授予后同步；不提供回复、删除入口。
class DeviceNotification {
  final int timestamp;
  final String deviceId;

  /// 发起应用名。
  final String appName;

  final String title;
  final String body;
  final NotificationKind kind;

  const DeviceNotification({
    required this.timestamp,
    required this.deviceId,
    required this.appName,
    required this.title,
    this.body = '',
    this.kind = NotificationKind.other,
  });

  DeviceNotification copyWith({
    int? timestamp,
    String? deviceId,
    String? appName,
    String? title,
    String? body,
    NotificationKind? kind,
  }) =>
      DeviceNotification(
        timestamp: timestamp ?? this.timestamp,
        deviceId: deviceId ?? this.deviceId,
        appName: appName ?? this.appName,
        title: title ?? this.title,
        body: body ?? this.body,
        kind: kind ?? this.kind,
      );

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'deviceId': deviceId,
        'appName': appName,
        'title': title,
        'body': body,
        'kind': kind.name,
      };

  factory DeviceNotification.fromJson(Map<String, dynamic> json) =>
      DeviceNotification(
        timestamp: (json['timestamp'] as num? ?? 0).toInt(),
        deviceId: json['deviceId'] as String? ?? '',
        appName: json['appName'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        kind: NotificationKind.values.byName(
          json['kind'] as String? ?? NotificationKind.other.name,
        ),
      );
}
