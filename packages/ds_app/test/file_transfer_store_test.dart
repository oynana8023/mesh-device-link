import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/file_transfer/file_transfer_store.dart';

FileTransferTask _task(String id,
        {TransferStatus status = TransferStatus.queued}) =>
    FileTransferTask(
      taskId: id,
      name: 'f-$id',
      remotePath: '/tmp/$id',
      direction: TransferDirection.download,
      status: status,
    );

void main() {
  test('upsertTransfer：新任务追加，同 ID 替换更新', () {
    final store = FileTransferStore();
    store.upsertTransfer(_task('t1'));
    store.upsertTransfer(_task('t2'));
    expect(store.transfers.map((t) => t.taskId), ['t1', 't2']);

    store.upsertTransfer(_task('t1', status: TransferStatus.done));
    expect(store.transfers.length, 2);
    expect(store.transfers.first.status, TransferStatus.done);
  });

  test('目录按对端替换，dirOf 未命中返回 null', () {
    final store = FileTransferStore();
    expect(store.dirOf('p1'), isNull);

    store.loadDir('p1', const DirListing(path: '/sd'));
    expect(store.dirOf('p1')?.path, '/sd');
    expect(store.dirOf('p2'), isNull);
  });

  test('removePeer 清目录清单，传输任务保留', () {
    final store = FileTransferStore();
    store.upsertTransfer(_task('t1'));
    store.loadDir('p1', const DirListing(path: '/sd'));

    store.removePeer('p1');

    expect(store.dirOf('p1'), isNull);
    expect(store.transfers.single.taskId, 't1');
  });

  test('同对端目录二次浏览整体替换旧清单，不叠加条目', () {
    final store = FileTransferStore();
    store.loadDir('p1', const DirListing(path: '/old'));
    store.loadDir('p1', const DirListing(path: '/new'));
    expect(store.dirOf('p1')?.path, '/new');
  });

  test('传输任务返回不可变视图，外部修改抛错', () {
    final store = FileTransferStore();
    store.upsertTransfer(_task('t1'));
    expect(
      () => store.transfers.add(_task('t2')),
      throwsUnsupportedError,
    );
  });
}
