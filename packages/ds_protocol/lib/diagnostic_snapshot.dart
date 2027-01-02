/// 诊断快照：把本机环境、链路状态、对端会话、遥测/告警/审计/外设等
/// 可聚合信息打包为结构化 JSON，供真机导出日志后回传排查。
///
/// 本模型只做结构化承载与序列化；具体从仓储各子域读取并填充在应用层。
/// 敏感项（如中继密钥）由组装层脱敏后再写入 [settings]。
library diagnostic_snapshot;

import 'enum_decode.dart';

/// 诊断快照结构版本；后续字段变更时递增，便于回传解析时判别口径。
const String diagnosticSnapshotSchemaVersion = '1.0';

/// 一条导出的诊断快照。
class DiagnosticSnapshot {
  /// 快照结构版本，见 [diagnosticSnapshotSchemaVersion]。
  final String schemaVersion;

  /// 采集时间（Unix 毫秒）。
  final int capturedAt;

  /// 运行平台（desktop / android / ios）。
  final String platform;

  /// 应用版本号；未知为空串。
  final String appVersion;

  /// 本机身份、硬件、链路与权限概览。
  final Map<String, dynamic> local;

  /// 在册对端会话快照（含设备身份、能力、心跳、外设会话）。
  final List<Map<String, dynamic>> peers;

  /// 待确认 / 已发起的配对邀请快照。
  final List<Map<String, dynamic>> pendingPairings;

  /// 本地告警事件快照。
  final List<Map<String, dynamic>> alerts;

  /// 审计条目快照。
  final List<Map<String, dynamic>> audits;

  /// 文件传输任务快照。
  final List<Map<String, dynamic>> transfers;

  /// 收到的通知快照。
  final List<Map<String, dynamic>> notifications;

  /// 收到的剪贴板条目快照。
  final List<Map<String, dynamic>> clipboard;

  /// 本机快捷动作快照。
  final List<Map<String, dynamic>> quickActions;

  /// 外设串流会话快照。
  final List<Map<String, dynamic>> peripheralSessions;

  /// 流媒体运行时指标（重排闸门等待、链路时延、迟到丢帧）。
  ///
  /// 与 [peripheralSessions] 的区别：那边写的是「会话协商成什么样」，
  /// 这边写的是「跑起来之后链路实际表现如何」——听感问题的第一手证据。
  final List<Map<String, dynamic>> streamRuntime;

  /// 每个对端最近一次下发命令的往返表现（命令名、结果、耗时、对端回读值）。
  ///
  /// 用户反馈「点了没反应 / 调了没生效」时，这一条能直接区分是
  /// 回执没回来（耗时长、失败）、还是回来了但值不对（回读对不上）。
  final List<Map<String, dynamic>> commandTraces;

  /// 脱敏后的应用设置（不含中继密钥明文）。
  final Map<String, dynamic> settings;

  /// 原生侧车回传的环境信息（OS 版本 / 机型 / 原生错误缓冲等）；
  /// 原生未落地或读取失败时为 null。
  final Map<String, dynamic>? nativeEnv;

  const DiagnosticSnapshot({
    required this.capturedAt,
    required this.platform,
    required this.local,
    this.schemaVersion = diagnosticSnapshotSchemaVersion,
    this.appVersion = '',
    this.peers = const [],
    this.pendingPairings = const [],
    this.alerts = const [],
    this.audits = const [],
    this.transfers = const [],
    this.notifications = const [],
    this.clipboard = const [],
    this.quickActions = const [],
    this.peripheralSessions = const [],
    this.streamRuntime = const [],
    this.commandTraces = const [],
    this.settings = const {},
    this.nativeEnv,
  });

  Map<String, dynamic> toJson() => {
        'schemaVersion': schemaVersion,
        'capturedAt': capturedAt,
        'platform': platform,
        'appVersion': appVersion,
        'local': Map<String, dynamic>.of(local),
        'peers': _listOf(peers),
        'pendingPairings': _listOf(pendingPairings),
        'alerts': _listOf(alerts),
        'audits': _listOf(audits),
        'transfers': _listOf(transfers),
        'notifications': _listOf(notifications),
        'clipboard': _listOf(clipboard),
        'quickActions': _listOf(quickActions),
        'peripheralSessions': _listOf(peripheralSessions),
        'streamRuntime': _listOf(streamRuntime),
        'commandTraces': _listOf(commandTraces),
        'settings': Map<String, dynamic>.of(settings),
        if (nativeEnv != null) 'nativeEnv': Map<String, dynamic>.of(nativeEnv!),
      };

  factory DiagnosticSnapshot.fromJson(Map<String, dynamic> json) =>
      DiagnosticSnapshot(
        schemaVersion: asStringOrNull(json['schemaVersion']) ??
            diagnosticSnapshotSchemaVersion,
        capturedAt: asNonNegativeInt(json['capturedAt'], 0),
        platform: asStringOrNull(json['platform']) ?? '',
        appVersion: asStringOrNull(json['appVersion']) ?? '',
        local: _mapOf(json['local']),
        peers: _listOfJson(json['peers']),
        pendingPairings: _listOfJson(json['pendingPairings']),
        alerts: _listOfJson(json['alerts']),
        audits: _listOfJson(json['audits']),
        transfers: _listOfJson(json['transfers']),
        notifications: _listOfJson(json['notifications']),
        clipboard: _listOfJson(json['clipboard']),
        quickActions: _listOfJson(json['quickActions']),
        peripheralSessions: _listOfJson(json['peripheralSessions']),
        streamRuntime: _listOfJson(json['streamRuntime']),
        commandTraces: _listOfJson(json['commandTraces']),
        settings: _mapOf(json['settings']),
        nativeEnv: json['nativeEnv'] is Map ? _mapOf(json['nativeEnv']) : null,
      );

  static List<Map<String, dynamic>> _listOf(List<Map<String, dynamic>> list) =>
      List<Map<String, dynamic>>.of(list);

  static Map<String, dynamic> _mapOf(Object? value) => value is Map
      ? Map<String, dynamic>.from(value.cast<String, dynamic>())
      : const {};

  static List<Map<String, dynamic>> _listOfJson(Object? value) =>
      value is List ? value.whereType<Map>().map(_mapOf).toList() : const [];
}

/// 把快照转成易读的分段文本，用于导出前在对话框预览 / 复制。
///
/// 完整结构化内容以 [DiagnosticSnapshot.toJson] 为准；本文本只做摘要呈现。
String diagnosticSnapshotToText(DiagnosticSnapshot snapshot) {
  final buf = StringBuffer();
  void section(String title, Iterable list) {
    buf.writeln('## $title（${list.length}）');
    if (list.isEmpty) buf.writeln('（无）');
    buf.writeln();
  }

  final dt = DateTime.fromMillisecondsSinceEpoch(snapshot.capturedAt);
  buf.writeln('DeviceMesh 诊断日志');
  buf.writeln('版本：${snapshot.schemaVersion}　平台：${snapshot.platform}　'
      '应用：${snapshot.appVersion.isEmpty ? "未知" : snapshot.appVersion}');
  buf.writeln('采集时间：${dt.toIso8601String()}');
  buf.writeln();

  buf.writeln('## 本机');
  snapshot.local.forEach((k, v) => buf.writeln('$k: $v'));
  buf.writeln();

  section('对端会话', snapshot.peers);
  for (final peer in snapshot.peers) {
    final device = peer['device'] is Map ? peer['device'] as Map : const {};
    final info = device['info'] is Map ? device['info'] as Map : const {};
    buf.writeln('- ${info['displayName'] ?? device['deviceId'] ?? "未知"}'
        '（在线 ${device['online']}，状态 ${peer['status'] ?? "?"}）');
  }
  section('告警事件', snapshot.alerts);
  section('审计条目', snapshot.audits);
  section('文件传输任务', snapshot.transfers);
  section('通知', snapshot.notifications);
  section('剪贴板条目', snapshot.clipboard);
  section('快捷动作', snapshot.quickActions);
  section('外设串流会话', snapshot.peripheralSessions);
  section('流媒体运行时', snapshot.streamRuntime);
  for (final line in snapshot.streamRuntime) {
    buf.writeln(
      '- ${line['role'] ?? '?'} / ${line['direction'] ?? '?'}'
      '（${line['state'] ?? '?'}）'
      ' · 闸门等待 ${line['gateWaitMs'] ?? '-'}ms'
      ' · 链路时延 ${line['linkDelayMs'] ?? '-'}ms'
      ' · 迟到丢帧 ${line['lateDrops'] ?? 0}'
      ' · 静默 ${line['silentMs'] ?? '-'}ms',
    );
  }

  section('最近下发命令', snapshot.commandTraces);
  for (final trace in snapshot.commandTraces) {
    final report = trace['report'] is Map ? trace['report'] as Map : const {};
    final reportText = report.isEmpty
        ? '无回读'
        : report.entries.map((e) => '${e.key}=${e.value}').join(', ');
    buf.writeln(
      '- ${trace['peerId'] ?? '?'} · ${trace['command'] ?? '?'}'
      ' → ${trace['success'] == true ? "成功" : "失败"}'
      '${trace['errorCode'] == null ? '' : '（${trace['errorCode']}）'}'
      ' · 往返 ${trace['latencyMs'] ?? '-'}ms'
      ' · 回读 $reportText',
    );
  }

  buf.writeln('## 设置（脱敏）');
  snapshot.settings.forEach((k, v) => buf.writeln('$k: $v'));
  buf.writeln();

  if (snapshot.nativeEnv != null) {
    buf.writeln('## 原生环境');
    snapshot.nativeEnv!.forEach((k, v) {
      if (k == 'probes') return;
      buf.writeln('$k: $v');
    });

    final probes = snapshot.nativeEnv!['probes'];
    if (probes is List && probes.isNotEmpty) {
      buf.writeln();
      buf.writeln('## 原生接口探测（${probes.length}）');
      buf.writeln('状态：ok=读到值 / empty=接口存在但无数据 / error=调用失败或无权限');
      for (final raw in probes) {
        if (raw is! Map) continue;
        final key = raw['key'] ?? raw['interface'] ?? '?';
        final status = raw['status'] ?? '?';
        final value = raw['value'];
        final message = raw['message'];
        final interfaceName = raw['interface'];
        final line = StringBuffer('[$status] $key');
        if (interfaceName != null) line.write(' · $interfaceName');
        if (value != null) line.write(' · value: $value');
        if (message != null && '$message'.isNotEmpty) line.write(' · $message');
        buf.writeln(line.toString());
      }
    }
  }

  return buf.toString();
}
