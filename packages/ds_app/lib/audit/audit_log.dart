import 'package:ds_protocol/ds_protocol.dart';

/// 审计记录容量上限：超出后丢弃最旧（尾部），避免长会话无限增长。
const int maxAuditEntries = 500;

/// 审计记录子域：持有本机跨设备操作记录，供操作面板与链路诊断读取。
///
/// 从 `MeshRepository` 抽出的第一批子域样板：仓库门面只保留转发，
/// 列表的追加、查询与容量裁剪内聚在此。
class AuditLog {
  final List<AuditEntry> _entries = [];

  /// 只读视图，最新记录在前。
  List<AuditEntry> get entries => List.unmodifiable(_entries);

  /// 追加一条审计记录（最新在前）；超容量淘汰最旧。
  void add(AuditEntry entry) {
    _entries.insert(0, entry);
    while (_entries.length > maxAuditEntries) {
      _entries.removeLast();
    }
  }

  /// 取某对端最近一条失败审计；无则返回 null。
  AuditEntry? lastFailedFor(String peerId) {
    for (final a in _entries) {
      if (a.targetDeviceId == peerId && a.result == AuditResult.failed) {
        return a;
      }
    }
    return null;
  }

  /// 清空全部记录。
  void clear() => _entries.clear();
}
