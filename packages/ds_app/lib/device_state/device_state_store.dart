import 'package:ds_protocol/ds_protocol.dart';

/// 设备状态快照子域：按对端聚合的只读状态快照（外设显示、媒体、
/// 系统摘要、往返延迟）。
///
/// 从 `MeshRepository` 抽出的第二批子域：仓库门面只保留转发，
/// 快照的写入、查询与对端清理内聚在此。与追加式的审计/收件列表不同，
/// 这里均为「整体替换」式快照，不做追加与容量裁剪。
class DeviceStateStore {
  final Map<String, List<DisplayInfo>> _displays = {};
  final Map<String, MediaState> _media = {};
  final Map<String, SystemSummary> _summary = {};
  final Map<String, int> _latencyMs = {};

  /// 某对端上报的外设显示列表；无则空列表。
  List<DisplayInfo> displaysOf(String peerId) =>
      List.unmodifiable(_displays[peerId] ?? const []);

  /// 某对端当前媒体状态；无则返回 null。
  MediaState? mediaOf(String peerId) => _media[peerId];

  /// 某对端系统摘要；无则返回 null。
  SystemSummary? summaryOf(String peerId) => _summary[peerId];

  /// 到某对端最新往返延迟（毫秒）；未知返回 null。
  int? latencyOf(String peerId) => _latencyMs[peerId];

  /// 整体替换某对端的外设显示列表。
  void replaceDisplays(String peerId, List<DisplayInfo> displays) {
    _displays[peerId] = List.unmodifiable(displays);
  }

  /// 整体替换某对端的媒体状态。
  void replaceMedia(String peerId, MediaState state) {
    _media[peerId] = state;
  }

  /// 整体替换某对端的系统摘要。
  void replaceSummary(String peerId, SystemSummary summary) {
    _summary[peerId] = summary;
  }

  /// 记录到某对端的最新往返延迟（毫秒）。
  void setLatency(String peerId, int latencyMs) {
    _latencyMs[peerId] = latencyMs;
  }

  /// 移除某对端的全部状态快照。
  void removePeer(String peerId) {
    _displays.remove(peerId);
    _media.remove(peerId);
    _summary.remove(peerId);
    _latencyMs.remove(peerId);
  }
}
