/// 审计执行结果。
enum AuditResult {
  success,
  denied,
  failed,
}

/// 一条跨设备操作审计记录（端侧本地留存，可按设备/动作/时间筛选）。
class AuditEntry {
  /// 时间戳（Unix 毫秒）。
  final int timestamp;

  /// 发起方设备 ID。
  final String actorDeviceId;

  /// 被控方设备 ID。
  final String targetDeviceId;

  /// 动作 / 命令名，如 `ringPhone`、`fileCopy`。
  final String action;

  /// 用到的权限位名称。
  final String? permission;

  final AuditResult result;
  final String? errorCode;

  /// 通道类型：lan / relay / unknown。
  final String channel;

  /// 参数摘要（不含敏感明文）。
  final String? summary;

  /// 幂等请求 ID。
  final String? requestId;

  const AuditEntry({
    required this.timestamp,
    required this.actorDeviceId,
    required this.targetDeviceId,
    required this.action,
    this.permission,
    required this.result,
    this.errorCode,
    this.channel = 'unknown',
    this.summary,
    this.requestId,
  });

  Map<String, dynamic> toJson() => {
        'timestamp': timestamp,
        'actorDeviceId': actorDeviceId,
        'targetDeviceId': targetDeviceId,
        'action': action,
        'permission': permission,
        'result': result.name,
        'errorCode': errorCode,
        'channel': channel,
        'summary': summary,
        'requestId': requestId,
      };

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
        timestamp: (json['timestamp'] as num? ?? 0).toInt(),
        actorDeviceId: json['actorDeviceId'] as String? ?? '',
        targetDeviceId: json['targetDeviceId'] as String? ?? '',
        action: json['action'] as String? ?? '',
        permission: json['permission'] as String?,
        result: AuditResult.values.byName(
          json['result'] as String? ?? AuditResult.failed.name,
        ),
        errorCode: json['errorCode'] as String?,
        channel: json['channel'] as String? ?? 'unknown',
        summary: json['summary'] as String?,
        requestId: json['requestId'] as String?,
      );
}
