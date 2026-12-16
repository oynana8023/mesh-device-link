/// 连接诊断：对单个对端设备汇总链路可见性、通道类型、控制通道状态与
/// 最近错误，给出可操作的排查建议。纯本地模型，不发起新的网络请求。
library;

import 'channel.dart';
import 'enum_decode.dart';

/// 诊断问题严重级别。
enum DiagnosticSeverity { info, warn, error, ok }

/// 单条诊断问题 / 结论。
class DiagnosticIssue {
  /// 机器可读问题码（如 `peer-not-seen` / `no-control-channel`）。
  final String code;

  /// 面向用户的中文说明。
  final String message;

  /// 严重级别。
  final DiagnosticSeverity severity;

  const DiagnosticIssue({
    required this.code,
    required this.message,
    required this.severity,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'message': message,
        'severity': severity.name,
      };

  factory DiagnosticIssue.fromJson(Map<String, dynamic> json) =>
      DiagnosticIssue(
        code: asStringOrNull(json['code']) ?? '',
        message: asStringOrNull(json['message']) ?? '',
        severity: DiagnosticSeverity.values.firstWhere(
            (s) => s.name == json['severity'],
            orElse: () => DiagnosticSeverity.info),
      );

  @override
  bool operator ==(Object other) =>
      other is DiagnosticIssue &&
      other.code == code &&
      other.message == message &&
      other.severity == severity;

  @override
  int get hashCode => Object.hash(code, message, severity);
}

/// 单个对端的连接诊断结果。
class ConnectionDiagnostics {
  /// 对端设备 ID。
  final String peerId;

  /// 是否在局域网 / 中继发现过该设备。
  final bool peerSeen;

  /// 对端当前是否在线（设备在线标识）。
  final bool peerOnline;

  /// 当前使用的通道类型。
  final ChannelMode channel;

  /// 是否已建立可用控制通道。
  final bool hasControlChannel;

  /// 最近一次针对该对端的错误码（无则为 null）。
  final String? lastError;

  /// 诊断问题与结论列表。
  final List<DiagnosticIssue> issues;

  const ConnectionDiagnostics({
    required this.peerId,
    required this.peerSeen,
    required this.peerOnline,
    required this.channel,
    required this.hasControlChannel,
    required this.lastError,
    required this.issues,
  });

  /// 链路是否可视为正常：在线且有控制通道，且没有 error 级问题。
  bool get isHealthy =>
      peerOnline &&
      hasControlChannel &&
      !issues.any((i) => i.severity == DiagnosticSeverity.error);

  /// 最高严重级别（用于 UI 着色）。
  DiagnosticSeverity get worstSeverity {
    var worst = DiagnosticSeverity.ok;
    const order = {
      DiagnosticSeverity.ok: 0,
      DiagnosticSeverity.info: 1,
      DiagnosticSeverity.warn: 2,
      DiagnosticSeverity.error: 3,
    };
    for (final i in issues) {
      if (order[i.severity]! > order[worst]!) worst = i.severity;
    }
    return worst;
  }

  Map<String, dynamic> toJson() => {
        'peerId': peerId,
        'peerSeen': peerSeen,
        'peerOnline': peerOnline,
        'channel': channel.name,
        'hasControlChannel': hasControlChannel,
        'lastError': lastError,
        'issues': issues.map((i) => i.toJson()).toList(),
      };

  factory ConnectionDiagnostics.fromJson(Map<String, dynamic> json) =>
      ConnectionDiagnostics(
        peerId: asStringOrNull(json['peerId']) ?? '',
        peerSeen: asBoolOr(json['peerSeen'], false),
        peerOnline: asBoolOr(json['peerOnline'], false),
        channel: ChannelMode.values.firstWhere(
          (c) => c.name == json['channel'],
          orElse: () => ChannelMode.unknown,
        ),
        hasControlChannel: asBoolOr(json['hasControlChannel'], false),
        lastError: asStringOrNull(json['lastError']),
        issues: (json['issues'] is List ? json['issues'] as List : const [])
            .whereType<Map<String, dynamic>>()
            .map(DiagnosticIssue.fromJson)
            .toList(),
      );
}
