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

Future<void> _pumpFiles(
  WidgetTester tester,
  MeshRepository repo, {
  Future<FileTransferTask?> Function(String, String)? sendFile,
}) async {
  await tester.pumpWidget(_app(
    Scaffold(body: FilesPage(repository: repo, sendFile: sendFile)),
  ));
}

/// 假发送：不碰磁盘，只记下收到的路径并回一个任务。
Future<FileTransferTask?> Function(String, String) _fakeSend(
    List<String> captured) {
  return (peerId, path) async {
    captured.add(path);
    return FileTransferTask(
      taskId: 'tx-test',
      name: path.split(Platform.pathSeparator).last,
      remotePath: path,
      direction: TransferDirection.upload,
      status: TransferStatus.queued,
      totalBytes: 1024,
      transferredBytes: 0,
    );
  };
}

/// 等异步发送链路走完：续传探测有 400ms 超时，SnackBar 有入场动画；
/// 用固定步进 pump 而不是 pumpAndSettle（页面上有持续动画时不收敛）。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_pick_test');
  });

  tearDown(() async {
    LocalFilePicker.override = null;
    LocalFilePicker.overrideMany = null;
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  testWidgets('选中文件后直接发，不再弹手填路径', (tester) async {
    final source = File('${tempRoot.path}/report.txt');
    LocalFilePicker.override = () async => source.path;
    final captured = <String>[];

    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: _fakeSend(captured));

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    // 没有弹「填路径」输入框，选中的路径直接进发送链路。
    expect(find.byType(TextField), findsNothing);
    expect(captured, [source.path]);
    expect(find.textContaining('已开始发送'), findsOneWidget);
  });

  testWidgets('选择器返回 null（用户取消）：不发、不提示、不弹路径框', (tester) async {
    LocalFilePicker.override = () async => null;
    final captured = <String>[];

    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: _fakeSend(captured));

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    expect(captured, isEmpty);
    expect(repo.transfers, isEmpty);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('平台缺实现端：退化成手填路径，输入后照常发出', (tester) async {
    LocalFilePicker.override = () async => throw StateError('no impl');

    final captured = <String>[];
    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: _fakeSend(captured));

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    // 兜底弹窗出现，填路径后点发送。
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '/tmp/fallback.bin');
    await tester.tap(find.text('开始发送'));
    await _settle(tester);

    expect(captured, ['/tmp/fallback.bin']);
  });

  testWidgets('未选对端时点发送：提示先选设备，不弹选择器', (tester) async {
    var picked = false;
    LocalFilePicker.override = () async {
      picked = true;
      return null;
    };

    final repo = MeshRepository(localDeviceId: 'local');
    await _pumpFiles(tester, repo);

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    expect(picked, isFalse);
    expect(find.text('请先在设备页选中一台在线设备'), findsOneWidget);
  });

  testWidgets('多选两个文件：逐个发出去，提示带上文件数', (tester) async {
    final a = File('${tempRoot.path}/a.txt');
    final b = File('${tempRoot.path}/b.txt');
    LocalFilePicker.overrideMany = () async => [a.path, b.path];
    final captured = <String>[];

    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: _fakeSend(captured));

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    expect(captured, [a.path, b.path]);
    expect(find.text('已开始发送（2 个文件）'), findsOneWidget);
  });

  testWidgets('多选里有的路径读不到：如实报几个失败', (tester) async {
    final ok = File('${tempRoot.path}/ok.txt');
    LocalFilePicker.overrideMany = () async => [ok.path, '/nope/missing.bin'];

    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: (peerId, path) async {
      if (path.contains('missing')) return null;
      return FileTransferTask(
        taskId: 'tx-\$path',
        name: path.split(Platform.pathSeparator).last,
        remotePath: path,
        direction: TransferDirection.upload,
        status: TransferStatus.queued,
        totalBytes: 1,
        transferredBytes: 0,
      );
    });

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    expect(find.text('已开始发送 1 个，1 个读取失败'), findsOneWidget);
  });

  testWidgets('多选取消（空列表）：不发也不提示', (tester) async {
    LocalFilePicker.overrideMany = () async => const <String>[];
    final captured = <String>[];

    final repo = _repo(_StubChannel());
    await _pumpFiles(tester, repo, sendFile: _fakeSend(captured));

    await tester.tap(find.text('发送本机文件'));
    await _settle(tester);

    expect(captured, isEmpty);
    expect(repo.transfers, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('传输卡标出链路与平均速率，未知链路不瞎标', (tester) async {
    final repo = _repo(_StubChannel());
    repo.upsertTransfer(const FileTransferTask(
      taskId: 'tx-tcp',
      name: 'movie.mkv',
      remotePath: '/tmp/movie.mkv',
      direction: TransferDirection.upload,
      status: TransferStatus.done,
      transferredBytes: 4 * 1024 * 1024,
      totalBytes: 4 * 1024 * 1024,
      carrier: TransferCarrier.directTcp,
      startedAt: 1000,
      finishedAt: 3000,
    ));
    repo.upsertTransfer(const FileTransferTask(
      taskId: 'tx-old',
      name: 'legacy.bin',
      remotePath: '/tmp/legacy.bin',
      direction: TransferDirection.download,
      status: TransferStatus.transferring,
      transferredBytes: 1024,
      totalBytes: 4096,
    ));

    await _pumpFiles(tester, repo);
    await tester.pump();

    expect(find.text('直连 TCP'), findsOneWidget);
    expect(find.textContaining('2.0 MB/s'), findsOneWidget);
    // 未知链路（旧对端）不显示误导性的标。
    expect(find.text('信令分片'), findsNothing);
    expect(find.text('直连 TCP'), findsOneWidget);
  });
}
