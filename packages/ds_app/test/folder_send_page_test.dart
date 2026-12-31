import 'dart:io';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _StubChannel extends ControlChannel {
  final List<Map<String, dynamic>> sent = [];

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
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'kind': kind, 'payload': payload});
  }
}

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

MeshRepository _repo(_StubChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  repo.selectPeer('p1');
  return repo;
}

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_folder_page');
  });

  tearDown(() async {
    LocalFolderPicker.override = null;
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  // 注意：widget 测试跑在 fake-async 下，测试体内不能碰真实磁盘 I/O（会挂死），
  // 所以目录扫描与发送都注入假实现，真实递归行为由 folder_send_plan_test 覆盖。
  testWidgets('发送文件夹：递归展开后逐个发出，名字走拍平后的 remoteName', (tester) async {
    LocalFolderPicker.override = () async => '${tempRoot.path}/photos';

    final plan = FolderSendPlan(
      rootName: 'photos',
      entries: [
        FolderSendEntry(
          localPath: '${tempRoot.path}/photos/a.jpg',
          remoteName: 'photos_a.jpg',
          relativePath: 'photos/a.jpg',
          sizeBytes: 3,
        ),
        FolderSendEntry(
          localPath: '${tempRoot.path}/photos/2024/b.jpg',
          remoteName: 'photos_2024_b.jpg',
          relativePath: 'photos/2024/b.jpg',
          sizeBytes: 2,
        ),
      ],
      skippedCount: 0,
      totalBytes: 5,
    );
    final captured = <(String, String, String)>[];
    final sendNamed = (String peerId, String path, String remoteName,
        String relativePath) async {
      captured.add((path, remoteName, relativePath));
      return FileTransferTask(
        taskId: 'tx-$remoteName',
        name: remoteName,
        remotePath: path,
        direction: TransferDirection.upload,
        status: TransferStatus.queued,
        totalBytes: 3,
        transferredBytes: 0,
      );
    };

    final repo = _repo(_StubChannel());
    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(
        repository: repo,
        sendNamed: sendNamed,
        scanFolder: (rootPath) async => plan,
      ),
    )));

    await tester.tap(find.text('发送文件夹'));
    await _settle(tester);

    expect(captured, hasLength(2));
    expect(
      captured.map((e) => e.$2).toSet(),
      {'photos_a.jpg', 'photos_2024_b.jpg'},
    );
    // 新版本对端还会收到保留层级的相对路径，旧对端忽略这个字段。
    expect(
      captured.map((e) => e.$3).toSet(),
      {'photos/a.jpg', 'photos/2024/b.jpg'},
    );
    expect(find.textContaining('已开始发送（2 个文件）'), findsOneWidget);
  });

  testWidgets('空目录：提示没有可发送文件，不进发送链路', (tester) async {
    LocalFolderPicker.override = () async => '${tempRoot.path}/void';

    var calls = 0;
    var scans = 0;
    final repo = _repo(_StubChannel());
    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(
        repository: repo,
        sendNamed: (peerId, path, remoteName, relativePath) async {
          calls += 1;
          return null;
        },
        scanFolder: (rootPath) async {
          scans += 1;
          return const FolderSendPlan(
            rootName: 'void',
            entries: [],
            skippedCount: 0,
            totalBytes: 0,
          );
        },
      ),
    )));

    await tester.tap(find.text('发送文件夹'));
    await _settle(tester);

    expect(scans, 1);
    expect(calls, 0);
    expect(find.textContaining('没有可发送的文件'), findsOneWidget);
  });

  testWidgets('取消选择目录：不发、不提示', (tester) async {
    LocalFolderPicker.override = () async => null;

    var calls = 0;
    final repo = _repo(_StubChannel());
    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(
        repository: repo,
        sendNamed: (peerId, path, remoteName, relativePath) async {
          calls += 1;
          return null;
        },
      ),
    )));

    await tester.tap(find.text('发送文件夹'));
    await _settle(tester);

    expect(calls, 0);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('跳过与截断都如实提示，不默默少发', (tester) async {
    LocalFolderPicker.override = () async => tempRoot.path;

    final repo = _repo(_StubChannel());
    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(
        repository: repo,
        sendNamed: (peerId, path, remoteName, relativePath) async =>
            FileTransferTask(
          taskId: remoteName,
          name: remoteName,
          remotePath: path,
          direction: TransferDirection.upload,
          status: TransferStatus.queued,
          totalBytes: 1,
          transferredBytes: 0,
        ),
        scanFolder: (rootPath) async => const FolderSendPlan(
          rootName: 'big',
          entries: [
            FolderSendEntry(
              localPath: '/tmp/big/a.bin',
              remoteName: 'big_a.bin',
              relativePath: 'big/a.bin',
              sizeBytes: 1,
            ),
          ],
          skippedCount: 2,
          totalBytes: 1,
          truncated: true,
        ),
      ),
    )));

    await tester.tap(find.text('发送文件夹'));
    await _settle(tester);

    expect(find.textContaining('已开始发送（1 个文件）'), findsOneWidget);
    expect(find.textContaining('2 项已跳过'), findsOneWidget);
    expect(find.textContaining('已达数量上限'), findsOneWidget);
  });

  testWidgets('目录选择器不可用：提示平台限制，不假装发出', (tester) async {
    LocalFolderPicker.override = () async => throw StateError('no impl');

    var calls = 0;
    final repo = _repo(_StubChannel());
    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(
        repository: repo,
        sendNamed: (peerId, path, remoteName, relativePath) async {
          calls += 1;
          return null;
        },
      ),
    )));

    await tester.tap(find.text('发送文件夹'));
    await _settle(tester);

    expect(calls, 0);
    expect(find.textContaining('当前平台打不开目录选择器'), findsOneWidget);
  });
}
