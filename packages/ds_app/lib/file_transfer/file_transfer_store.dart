import 'package:ds_protocol/ds_protocol.dart';

/// 文件管理子域：持有跨设备传输任务队列与目录浏览清单。
///
/// 从 `MeshRepository` 抽出的第四批子域：仓库门面只保留转发，
/// 任务的按 ID 增量更新、目录的按对端替换与清理内聚在此。
class FileTransferStore {
  final List<FileTransferTask> _transfers = [];
  final Map<String, DirListing> _dirs = {};

  /// 传输任务只读视图。
  List<FileTransferTask> get transfers => List.unmodifiable(_transfers);

  /// 某对端当前目录浏览清单；无则返回 null。
  DirListing? dirOf(String peerId) => _dirs[peerId];

  /// 按任务 ID 增量更新：已存在则替换，否则追加。
  void upsertTransfer(FileTransferTask task) {
    final index = _transfers.indexWhere((t) => t.taskId == task.taskId);
    if (index >= 0) {
      _transfers[index] = task;
    } else {
      _transfers.add(task);
    }
  }

  /// 清掉已结束（完成 / 失败 / 取消）的任务记录，返回清掉条数。
  ///
  /// 只看「已结束」：正在传和排队中的不能被一起抹掉，否则用户会看不到还在跑的任务。
  int clearFinishedTransfers() {
    final before = _transfers.length;
    _transfers.removeWhere((t) =>
        t.status == TransferStatus.done ||
        t.status == TransferStatus.failed ||
        t.status == TransferStatus.canceled);
    return before - _transfers.length;
  }

  /// 整体替换某对端的目录浏览清单。
  void loadDir(String peerId, DirListing listing) {
    _dirs[peerId] = listing;
  }

  /// 移除某对端的目录清单；传输任务不随对端移除而清空（与原语义一致）。
  void removePeer(String peerId) {
    _dirs.remove(peerId);
  }
}
