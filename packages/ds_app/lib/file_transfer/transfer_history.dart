import 'dart:convert';

import 'package:ds_protocol/ds_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 传输历史的读写口子：默认落到 SharedPreferences，测试里换成内存实现。
typedef TransferHistoryRead = Future<String?> Function();
typedef TransferHistoryWrite = Future<void> Function(String json);

/// 传输历史的落盘仓：只存「已结束」的任务，重启后还能看见上次传了什么。
///
/// 只存结束项是有意的：正在传的任务靠的是内存里的句柄与对端会话，重启后那半截
/// 传输早已失效，把它当「正在传」摆出来只会骗人。`.part` 仍在磁盘上，重发时
/// `fileProbe` 会按它续传。
class TransferHistoryStore {
  TransferHistoryStore({
    TransferHistoryRead? read,
    TransferHistoryWrite? write,
    this.maxEntries = 50,
  })  : _read = read ?? _readPrefs,
        _write = write ?? _writePrefs;

  /// 存储键；历史记录与设置分开存，互不影响。
  static const String key = 'transfer_history';

  /// 最多保留多少条：历史上限只影响列表观感，不影响磁盘上的收件箱文件。
  final int maxEntries;

  final TransferHistoryRead _read;
  final TransferHistoryWrite _write;

  static Future<String?> _readPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
  }

  static Future<void> _writePrefs(String json) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, json);
  }

  /// 读回历史；没有记录、内容损坏、结构不对都回落空列表，不抛给上层。
  Future<List<FileTransferTask>> load() async {
    String? raw;
    try {
      raw = await _read();
    } catch (_) {
      return const [];
    }
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final tasks = <FileTransferTask>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final task = FileTransferTask.fromJson(item.cast<String, dynamic>());
        if (task.taskId.isEmpty || !isFinished(task)) continue;
        tasks.add(task);
      }
      return tasks;
    } catch (_) {
      return const [];
    }
  }

  /// 写入历史：过滤掉未结束的任务、按结束时间倒序、按 taskId 去重、截到上限。
  ///
  /// 写失败静默吞掉：历史只是好看的台账，不能因为它没写成功就打断正在传的文件。
  Future<void> save(Iterable<FileTransferTask> tasks) async {
    final kept = <String, FileTransferTask>{};
    for (final task in tasks) {
      if (!isFinished(task) || task.taskId.isEmpty) continue;
      kept[task.taskId] = task;
    }
    final ordered = kept.values.toList()
      ..sort((a, b) => _sortKey(b).compareTo(_sortKey(a)));
    final capped =
        ordered.length > maxEntries ? ordered.sublist(0, maxEntries) : ordered;
    final payload = jsonEncode(capped.map((t) => t.toJson()).toList());
    try {
      await _write(payload);
    } catch (_) {
      // 历史写不进去不影响传输本身。
    }
  }

  /// 是否已结束（完成 / 失败 / 取消）。
  static bool isFinished(FileTransferTask task) =>
      task.status == TransferStatus.done ||
      task.status == TransferStatus.failed ||
      task.status == TransferStatus.canceled;

  static int _sortKey(FileTransferTask task) =>
      task.finishedAt ?? task.startedAt ?? 0;
}
