import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 测试宿主：挂业务本地化 delegate 与支持语言，并固定中文，使文案断言与
/// 双端 `MaterialApp` 装配一致。
Widget buildTestApp(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

void main() {
  MeshRepository buildRepo() => MeshRepository(
        localDeviceId: 'local',
        platform: AppPlatformKind.desktop,
      );

  /// 直接挂载单个页面，绕开骨架导航在 IndexedStack 下的同名定位歧义；
  /// 监听仓库变更以驱动重建（与骨架内订阅一致）。
  Future<void> pumpPage(
      WidgetTester tester, MeshRepository repo, Widget page) async {
    await tester.pumpWidget(buildTestApp(
      Scaffold(
        body: ListenableBuilder(listenable: repo, builder: (_, __) => page),
      ),
    ));
  }

  testWidgets('设备网格恒含本机卡片，对端加入后并列展示', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    expect(find.text('本机'), findsWidgets);
    expect(find.text('设备 p1'), findsOneWidget);
  });

  testWidgets('本机卡片不提供解除配对与权限面板', (tester) async {
    final repo = buildRepo();
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    expect(find.byType(PermissionPanel), findsNothing);
    expect(find.byIcon(Icons.link_off), findsNothing);
  });

  testWidgets('点选对端与本机切换选中对象', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await pumpPage(tester, repo, DevicesPage(repository: repo));

    await tester.tap(find.text('设备 p1'));
    await tester.pump();
    expect(repo.selectedPeerId, 'p1');

    await tester.tap(find.text('本机').first);
    await tester.pump();
    expect(repo.selectedPeerId, isNull);
  });

  testWidgets('概览设备切换条列出本机与对端', (tester) async {
    final repo = buildRepo();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await tester.pumpWidget(
        buildTestApp(MeshHomeScaffold(repository: repo, appTitle: '测试')));

    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('本机'), findsWidgets);
    expect(find.text('设备 p1'), findsWidgets);
  });

  testWidgets('设置开关翻转后即时同步仓库与界面，无需切页', (tester) async {
    final repo = buildRepo();
    await tester.pumpWidget(
        buildTestApp(MeshHomeScaffold(repository: repo, appTitle: '测试')));

    await tester.tap(find.text('设置'));
    await tester.pump();

    // [0] 开机自启为禁用占位，[1] 遥测共享为首个可交互开关。
    final toggles = tester.widgetList<DSToggle>(find.byType(DSToggle)).toList();
    expect(toggles.length, greaterThan(1));
    final before = toggles[1].value;
    expect(repo.settings.telemetryShare, before);

    await tester.tap(find.byType(DSToggle).at(1));
    await tester.pump();

    expect(repo.settings.telemetryShare, isNot(before));
    final after =
        tester.widgetList<DSToggle>(find.byType(DSToggle)).toList()[1];
    expect(after.value, isNot(before));
  });

  testWidgets('入站配对邀请在提示条与设备页卡片即时可见', (tester) async {
    final repo = buildRepo();
    await tester.pumpWidget(
        buildTestApp(MeshHomeScaffold(repository: repo, appTitle: '测试')));

    expect(find.textContaining('请求配对'), findsNothing);
    repo.submitPairingInvite(PairingRequest(
      requestId: 'pair-x',
      peerId: 'p1',
      displayName: '手机',
      deviceType: DeviceType.android,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      status: PairingStatus.pending,
      channelHint: 'lan',
    ));
    await tester.pump();

    // 概览页（index 0）顶部应出现待确认提示条。
    expect(find.textContaining('请求配对'), findsOneWidget);

    await tester.tap(find.text('设备'));
    await tester.pump();
    expect(find.text('手机 请求加入网格'), findsOneWidget);
    expect(find.text('接受'), findsOneWidget);
    expect(find.text('拒绝'), findsOneWidget);
  });

  testWidgets('文件页空态：目录 / 传输 / 剪贴板均提示空占位', (tester) async {
    final repo = buildRepo();
    await pumpPage(tester, repo, FilesPage(repository: repo));

    expect(find.text('暂无目录内容'), findsOneWidget);
    expect(find.text('暂无文件传输任务'), findsOneWidget);
    expect(find.text('暂无剪贴板内容'), findsOneWidget);
  });

  testWidgets('文件页传输任务展示方向 / 字节量 / 失败原因', (tester) async {
    final repo = buildRepo();
    repo.upsertTransfer(const FileTransferTask(
      taskId: 't1',
      name: 'demo.mp4',
      remotePath: '/sd/demo.mp4',
      direction: TransferDirection.upload,
      status: TransferStatus.failed,
      transferredBytes: 512000,
      totalBytes: 1048576,
      error: '连接中断',
    ));
    await pumpPage(tester, repo, FilesPage(repository: repo));

    expect(find.text('demo.mp4'), findsOneWidget);
    expect(find.textContaining('上传'), findsOneWidget);
    expect(find.textContaining('500.0 KB / 1.0 MB'), findsOneWidget);
    expect(find.text('连接中断'), findsOneWidget);
  });

  testWidgets('文件页显示接收目录，失败的上行任务可重发', (tester) async {
    final repo = buildRepo();
    repo.configureTransferInbox('/tmp/mesh_inbox_test');
    repo.upsertTransfer(const FileTransferTask(
      taskId: 't2',
      name: 'clip.mp4',
      remotePath: '/sdcard/clip.mp4',
      direction: TransferDirection.upload,
      status: TransferStatus.failed,
      transferredBytes: 1024,
      totalBytes: 4096,
      error: '对端离线',
    ));
    await pumpPage(tester, repo, FilesPage(repository: repo));

    expect(find.textContaining('/tmp/mesh_inbox_test'), findsOneWidget);
    expect(find.text('重发'), findsOneWidget);

    // 收件方向的失败任务不给重发：重发只对「本机源文件」有意义。
    repo.upsertTransfer(const FileTransferTask(
      taskId: 't3',
      name: 'incoming.bin',
      remotePath: '/tmp/inbox/incoming.bin',
      direction: TransferDirection.download,
      status: TransferStatus.failed,
      error: '校验失败',
    ));
    await pumpPage(tester, repo, FilesPage(repository: repo));
    expect(find.text('重发'), findsOneWidget);
  });

  testWidgets('告警页空态：无通知与告警时居中提示', (tester) async {
    final repo = buildRepo();
    await pumpPage(tester, repo, AlertsPage(repository: repo));

    expect(find.text('暂无提醒'), findsOneWidget);
  });

  testWidgets('触控屏无选中对端时降级渲染，标题与触控区提示上屏不崩溃', (tester) async {
    final repo = buildRepo();
    await pumpPage(tester, repo, TouchpadScreen(repository: repo));

    expect(find.text('触摸板模式'), findsOneWidget);
    expect(find.textContaining('滑动控制指针'), findsOneWidget);
  });
}
