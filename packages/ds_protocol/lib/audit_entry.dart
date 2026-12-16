import 'enum_decode.dart';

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
        timestamp: asNonNegativeInt(json['timestamp'], 0),
        actorDeviceId: asStringOrNull(json['actorDeviceId']) ?? '',
        targetDeviceId: asStringOrNull(json['targetDeviceId']) ?? '',
        action: asStringOrNull(json['action']) ?? '',
        permission: asStringOrNull(json['permission']),
        result: decodeEnum(
          AuditResult.values,
          asStringOrNull(json['result']),
          AuditResult.failed,
        ),
        errorCode: asStringOrNull(json['errorCode']),
        channel: asStringOrNull(json['channel']) ?? 'unknown',
        summary: asStringOrNull(json['summary']),
        requestId: asStringOrNull(json['requestId']),
      );
}
