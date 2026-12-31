import 'dart:convert';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 内存版落盘仓：读写都落在同一个字符串上，等价于真机的 prefs。
class _MemorySink {
  String? raw;
  int writes = 0;

  TransferHistoryStore store({int maxEntries = 50}) => TransferHistoryStore(
        maxEntries: maxEntries,
        read: () async => raw,
        write: (json) async {
          raw = json;
          writes++;
        },
      );
}

FileTransferTask _task(
  String id, {
  TransferStatus status = TransferStatus.done,
  int bytes = 10,
  int finished = 1000,
}) =>
    FileTransferTask(
      taskId: id,
      name: '$id.bin',
      remotePath: '/tmp/$id.bin',
      direction: TransferDirection.upload,
      status: status,
      transferredBytes: bytes,
      totalBytes: bytes,
      startedAt: 900,
      finishedAt: finished,
    );

void main() {
  group('TransferHistoryStore', () {
    test('只存已结束的任务：正在传 / 排队中的不落盘', () async {
      final sink = _MemorySink();
      final store = sink.store();
      await store.save([
        _task('done-1'),
        _task('fail-1', status: TransferStatus.failed),
        _task('cancel-1', status: TransferStatus.canceled),
        _task('live-1', status: TransferStatus.transferring),
        _task('queued-1', status: TransferStatus.queued),
      ]);

      final loaded = await store.load();
      expect(loaded.map((t) => t.taskId).toSet(),
          {'done-1', 'fail-1', 'cancel-1'});
    });

    test('按结束时间倒序、同 id 去重、超上限截断', () async {
      final sink = _MemorySink();
      final store = sink.store(maxEntries: 3);
      await store.save([
        _task('old', finished: 100),
        _task('new', finished: 300),
        _task('dup', finished: 200, bytes: 1),
        _task('dup', finished: 200, bytes: 9),
        _task('mid', finished: 250),
      ]);

      final loaded = await store.load();
      expect(loaded.map((t) => t.taskId).toList(), ['new', 'mid', 'dup']);
      expect(loaded.last.transferredBytes, 9);
      expect(loaded.length, 3);
    });

    test('内容损坏 / 不是列表 / 空串都回落空列表，不抛异常', () async {
      for (final raw in ['', '不是 JSON', '{"a":1}', '[1,2,3]']) {
        final store =
            TransferHistoryStore(read: () async => raw, write: (_) async {});
        expect(await store.load(), isEmpty, reason: raw);
      }
    });

    test('缺 taskId 或状态是未结束的脏条目被跳过', () async {
      final raw = jsonEncode([
        {'name': '没有 id', 'status': 'done'},
        {'taskId': 'live', 'status': 'transferring'},
        {'taskId': 'ok', 'status': 'done', 'name': 'ok.bin'},
      ]);
      final store =
          TransferHistoryStore(read: () async => raw, write: (_) async {});
      final loaded = await store.load();
      expect(loaded.map((t) => t.taskId).toList(), ['ok']);
    });

    test('写失败不抛给上层', () async {
      final store = TransferHistoryStore(
        read: () async => null,
        write: (_) async => throw StateError('磁盘写不进去'),
      );
      await store.save([_task('x')]);
    });
  });

  group('仓库接历史', () {
    _MemorySink sink() => _MemorySink();

    MeshRepository repoWith(TransferHistoryStore store) =>
        MeshRepository(localDeviceId: 'local', transferHistory: store);

    test('启动时把历史读回内存，不与本次会话的同 id 任务重复', () async {
      final s = sink();
      await s.store().save([_task('saved-1'), _task('saved-2')]);

      final repo = repoWith(s.store());
      // 会话里已经有 saved-2（比如刚好又传了一次）。
      repo.upsertTransfer(_task('saved-2', bytes: 99, finished: 5000));

      await repo.transferHistoryLoaded;
      final ids = repo.transfers.map((t) => t.taskId).toList();
      expect(ids.where((id) => id == 'saved-2').length, 1);
      expect(
          repo.transfers
              .firstWhere((t) => t.taskId == 'saved-2')
              .transferredBytes,
          99);
      expect(ids, contains('saved-1'));
      repo.dispose();
    });

    test('结束的任务攒一拍后落盘，未结束的不进去', () async {
      final s = sink();
      final repo = repoWith(s.store());

      repo.upsertTransfer(_task('done-a'));
      repo.upsertTransfer(_task('live-a', status: TransferStatus.transferring));
      await Future<void>.delayed(const Duration(milliseconds: 900));

      final saved = await s.store().load();
      expect(saved.map((t) => t.taskId), ['done-a']);
      expect(s.writes, greaterThan(0));
      repo.dispose();
    });

    test('清理已完成会立刻落盘，不留旧条目', () async {
      final s = sink();
      await s.store().save([_task('old-1')]);
      final repo = repoWith(s.store());
      await repo.transferHistoryLoaded;
      expect(repo.transfers, isNotEmpty);

      expect(repo.clearFinishedTransfers(), 1);
      // 不等防抖：清理后应当已经写空。
      final saved = await s.store().load();
      expect(saved, isEmpty);
      repo.dispose();
    });

    test('没注历史仓时不排定时器，功能一切照旧', () async {
      final repo = MeshRepository(localDeviceId: 'local');
      repo.upsertTransfer(_task('only-memory'));
      await repo.transferHistoryLoaded;
      expect(repo.transfers.single.taskId, 'only-memory');
      repo.dispose();
    });
  });
}
