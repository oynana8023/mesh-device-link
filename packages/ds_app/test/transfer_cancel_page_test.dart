import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:material_ui/material_ui.dart';

class _StubChannel extends ControlChannel {
  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

MeshRepository _repo() {
  final repo = MeshRepository(localDeviceId: 'local', channel: _StubChannel());
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  repo.selectPeer('p1');
  return repo;
}

Widget _app(MeshRepository repo) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      // 真机上仓库变更会触发整页重建；测试里照这个结构包一层才看得到新状态。
      home: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => Scaffold(body: FilesPage(repository: repo)),
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('上传中的任务有「取消」，点了提示会在分片边界停下', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    repo.upsertTransfer(FileTransferTask(
      taskId: 'up-1',
      name: 'video.mp4',
      remotePath: '/tmp/video.mp4',
      direction: TransferDirection.upload,
      status: TransferStatus.transferring,
      totalBytes: 100,
      transferredBytes: 40,
    ));

    await tester.pumpWidget(_app(repo));
    await _settle(tester);

    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await _settle(tester);

    expect(find.textContaining('上传停在分片边界'), findsOneWidget);
    repo.dispose();
  });

  testWidgets('下载中的任务也能「取消」：不再只给上传开这一刀', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    repo.upsertTransfer(FileTransferTask(
      taskId: 'dl-1',
      name: 'receiving.bin',
      remotePath: '/tmp/receiving.bin',
      direction: TransferDirection.download,
      status: TransferStatus.transferring,
      totalBytes: 100,
      transferredBytes: 30,
    ));

    await tester.pumpWidget(_app(repo));
    await _settle(tester);

    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await _settle(tester);

    expect(find.textContaining('下载会叫停对端'), findsOneWidget);
    final task = repo.transfers.single;
    expect(task.status, TransferStatus.canceled);
    repo.dispose();
  });

  testWidgets('有已结束记录时出现「清理已完成」，点了只剩在传的', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    repo.upsertTransfer(FileTransferTask(
      taskId: 'done-1',
      name: 'done.bin',
      remotePath: '/tmp/done.bin',
      direction: TransferDirection.download,
      status: TransferStatus.done,
      totalBytes: 10,
      transferredBytes: 10,
    ));
    repo.upsertTransfer(FileTransferTask(
      taskId: 'up-2',
      name: 'running.bin',
      remotePath: '/tmp/running.bin',
      direction: TransferDirection.upload,
      status: TransferStatus.transferring,
      totalBytes: 100,
      transferredBytes: 10,
    ));

    await tester.pumpWidget(_app(repo));
    await _settle(tester);

    expect(find.text('清理已完成'), findsOneWidget);
    await tester.tap(find.text('清理已完成'));
    await _settle(tester);

    expect(find.text('已清理 1 条记录'), findsOneWidget);
    expect(repo.transfers.map((t) => t.taskId).toList(), ['up-2']);
    // 正在传的那条还在，也从它的卡片上撤走了「清理」入口之外的按钮集。
    expect(find.text('running.bin'), findsOneWidget);
    expect(find.text('done.bin'), findsNothing);
    repo.dispose();
  });

  testWidgets('没有已结束记录时不显示「清理已完成」', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _repo();
    repo.upsertTransfer(FileTransferTask(
      taskId: 'up-3',
      name: 'still.bin',
      remotePath: '/tmp/still.bin',
      direction: TransferDirection.upload,
      status: TransferStatus.transferring,
      totalBytes: 100,
      transferredBytes: 5,
    ));

    await tester.pumpWidget(_app(repo));
    await _settle(tester);

    expect(find.text('清理已完成'), findsNothing);
    repo.dispose();
  });
}
