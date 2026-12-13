import 'package:ds_protocol/ds_protocol.dart';

/// 告警列表容量上限：超出后丢弃最旧（尾部），避免长会话无限增长。
const int maxAlertEntries = 200;

/// 告警子域：持有触发的告警事件与冷却去重时间戳。
///
/// 从 `MeshRepository` 抽出的第六批子域：仓库门面只保留转发，
/// 告警的追加、容量裁剪、冷却标记与对端清理内聚在此。
/// 阈值规则判定仍留在仓库（`_evaluateAlerts`），本类只负责状态存储。
class AlertStore {
  final List<AlertEvent> _alerts = [];
  final Map<String, int> _lastAlertAt = {};

  /// 告警事件只读视图，最新在前。
  List<AlertEvent> get alerts => List.unmodifiable(_alerts);

  /// 追加一条告警（最新在前）；超容量淘汰最旧。
  void add(AlertEvent event) {
    _alerts.insert(0, event);
    while (_alerts.length > maxAlertEntries) {
      _alerts.removeLast();
    }
  }

  /// 某冷却键上次告警时间（毫秒）；未记录返回 null。
  int? lastAlertAt(String cooldownKey) => _lastAlertAt[cooldownKey];

  /// 记录某冷却键在当前时刻已告警。
  void markAlerted(String cooldownKey, int now) {
    _lastAlertAt[cooldownKey] = now;
  }

  /// 移除某对端的告警事件及其冷却项。
  void removePeer(String peerId) {
    _alerts.removeWhere((e) => e.deviceId == peerId);
    _lastAlertAt.removeWhere((k, _) => k.startsWith('$peerId:'));
  }

  /// 清空冷却记录（dispose 时调用；告警列表不随 dispose 清空，与原语义一致）。
  void clearCooldown() => _lastAlertAt.clear();
}
