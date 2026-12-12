import 'package:ds_protocol/ds_protocol.dart';

/// 收件列表容量上限：超出后丢弃最旧（尾部），避免长会话无限增长。
const int maxInboxEntries = 200;

/// 收件子域：持有对端同步过来的剪贴板条目与系统通知。
///
/// 从 `MeshRepository` 抽出的第三批子域：仓库门面只保留转发，
/// 两类收件的追加、容量裁剪与对端清理内聚在此。均为「追加式最新在前」，
/// 与整体替换式的设备状态快照相区分。
class InboxLog {
  final List<ClipboardEntry> _clipboard = [];
  final List<DeviceNotification> _notifications = [];

  /// 剪贴板条目只读视图，最新在前。
  List<ClipboardEntry> get clipboard => List.unmodifiable(_clipboard);

  /// 通知只读视图，最新在前。
  List<DeviceNotification> get notifications =>
      List.unmodifiable(_notifications);

  /// 追加一条剪贴板条目（最新在前）；超容量淘汰最旧。
  void addClipboard(ClipboardEntry entry) {
    _clipboard.insert(0, entry);
    _cap(_clipboard);
  }

  /// 追加一条通知（最新在前）；超容量淘汰最旧。
  void addNotification(DeviceNotification notification) {
    _notifications.insert(0, notification);
    _cap(_notifications);
  }

  /// 移除某对端的全部剪贴板条目与通知。
  void removePeer(String peerId) {
    _clipboard.removeWhere((e) => e.deviceId == peerId);
    _notifications.removeWhere((e) => e.deviceId == peerId);
  }

  void _cap<T>(List<T> list) {
    while (list.length > maxInboxEntries) list.removeLast();
  }
}
