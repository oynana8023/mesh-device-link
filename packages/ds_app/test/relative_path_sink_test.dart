import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_app/file_transfer/inbound_file_sink.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id, {PermissionSet? permissions}) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: permissions ?? PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

class _StubControlChannel extends ControlChannel {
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
    sent.add({'peerId': peerId, 'kind': kind, 'payload': payload});
  }
}

MeshRepository _repo(_StubControlChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1',
        permissions: PermissionSet.from(
            <Permission>[Permission.viewTelemetry, Permission.fileCopy])),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_relpath_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  group('InboundFileSink 相对目录', () {
    test('带相对路径时落进收件箱下的子目录，文件名取最后一段', () async {
      final root = Directory('${tempRoot.path}/inbox');
      final sink = InboundFileSink(
        taskId: 't1',
        name: 'photos_2024_b.jpg',
        directory: root,
        relativePath: 'photos/2024/b.jpg',
        expectedTotalSize: 3,
      );

      expect(sink.safeDirs, ['photos', '2024']);
      expect(sink.safeName, 'b.jpg');
      expect(sink.finalPath,
          '${root.path}${Platform.pathSeparator}photos${Platform.pathSeparator}2024${Platform.pathSeparator}b.jpg');

      await sink.prepare(totalSize: 3);
      expect(await Directory('${root.path}/photos/2024').exists(), isTrue);
      await sink.abort();
    });

    test('路径穿越段被丢弃，落点仍在收件箱内部', () async {
      final root = Directory('${tempRoot.path}/inbox2');
      final sink = InboundFileSink(
        taskId: 't2',
        name: 'passwd',
        directory: root,
        relativePath: '../../etc/passwd',
      );

      expect(sink.safeDirs, ['etc']);
      expect(sink.safeName, 'passwd');
      expect(sink.finalPath.startsWith(root.path), isTrue);
      expect(sink.finalPath.contains('..'), isFalse);
    });

    test('绝对路径与盘符被削成相对段', () {
      final sink = InboundFileSink(
        taskId: 't3',
        name: 'evil.dll',
        directory: Directory('${tempRoot.path}/inbox3'),
        relativePath: 'C:\\Windows\\System32\\evil.dll',
      );
      expect(sink.safeDirs, ['Windows', 'System32']);
      expect(sink.safeName, 'evil.dll');
      expect(sink.finalPath.contains('C:'), isFalse);
    });

    test('目录层数限深 4 层：更深的段被丢掉，文件名保留', () {
      final sink = InboundFileSink(
        taskId: 't4',
        name: 'deep.txt',
        directory: Directory('${tempRoot.path}/inbox4'),
        relativePath: 'a/b/c/d/e/f/deep.txt',
      );
      expect(sink.safeDirs, ['a', 'b', 'c', 'd']);
      expect(sink.safeName, 'deep.txt');
      expect(sink.finalPath.startsWith('${tempRoot.path}/inbox4'), isTrue);
    });

    test('相对路径为空时行为与旧版一致：平铺进收件箱', () {
      final sink = InboundFileSink(
        taskId: 't5',
        name: '../../逃逸.bin',
        directory: Directory('${tempRoot.path}/inbox5'),
      );
      expect(sink.safeDirs, isEmpty);
      expect(sink.safeName, '逃逸.bin');
    });
  });

  group('同名文件不互相覆盖', () {
    test('resolveUniqueFileName 撞名时加序号，保留后缀', () {
      expect(resolveUniqueFileName('a.jpg', const []), 'a.jpg');
      expect(resolveUniqueFileName('a.jpg', const ['a.jpg']), 'a (1).jpg');
      expect(
        resolveUniqueFileName('a.jpg', const ['a.jpg', 'a (1).jpg']),
        'a (2).jpg',
      );
      expect(
        resolveUniqueFileName('无后缀', const ['无后缀']),
        '无后缀 (1)',
      );
      // 多段后缀按最后一个点切：`a.tar.gz` → `a.tar (1).gz`
      expect(
        resolveUniqueFileName('a.tar.gz', const ['a.tar.gz']),
        'a.tar (1).gz',
      );
    });

    test('大小写不敏感口径：A.JPG 与 a.jpg 视为同一个文件', () {
      expect(
        resolveUniqueFileName('a.jpg', const ['A.JPG'], caseInsensitive: true),
        'a (1).jpg',
      );
      expect(
        resolveUniqueFileName('a.jpg', const ['A.JPG'], caseInsensitive: false),
        'a.jpg',
      );
    });

    test('落盘时同目录已有同名文件，就写成 name (1).ext', () async {
      final root = Directory('${tempRoot.path}/inbox_dup')
        ..createSync(recursive: true);
      File('${root.path}${Platform.pathSeparator}报告.pdf')
          .writeAsStringSync('old');

      final sink = InboundFileSink(
        taskId: 'dup1',
        name: '报告.pdf',
        directory: root,
        expectedTotalSize: 3,
      );
      await sink.prepare();
      expect(
        sink.finalPath.endsWith('报告 (1).pdf'),
        isTrue,
        reason: '同目录已有同名文件时不能覆盖',
      );
    });

    test('有同名 .part 时沿用原名续传，不另起一份', () async {
      final root = Directory('${tempRoot.path}/inbox_resume')
        ..createSync(recursive: true);
      File('${root.path}${Platform.pathSeparator}大文件.zip.part')
          .writeAsBytesSync(List<int>.filled(5, 1));

      final sink = InboundFileSink(
        taskId: 'resume1',
        name: '大文件.zip',
        directory: root,
        expectedTotalSize: 20,
      );
      final offset = await sink.prepare();
      expect(offset, 5);
      expect(sink.finalPath.endsWith('大文件.zip'), isTrue);
    });
  });

  test('文件夹发送：仓库把 relPath 带进 probe 与分片，接收端保留层级', () async {
    final channel = _StubControlChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox');

    final payload = Uint8List.fromList(List<int>.generate(16, (i) => i + 1));
    final frame = encodeFileChunk(
      taskId: 'dir-1',
      offset: 0,
      totalSize: payload.length,
      first: true,
      last: true,
      payload: payload,
    );

    await repo.handleInboundFileChunk('p1', {
      'taskId': 'dir-1',
      'name': 'photos_2024_b.bin',
      'relPath': 'photos/2024/b.bin',
      'totalBytes': payload.length,
      'data': base64Encode(frame),
    });

    final written = File('${tempRoot.path}/inbox/photos/2024/b.bin');
    expect(await written.exists(), isTrue);
    expect(await written.readAsBytes(), payload);

    final task = repo.transfers.firstWhere((t) => t.taskId == 'dir-1');
    expect(task.status, TransferStatus.done);
    expect(task.remotePath, written.path);
    repo.dispose();
  });

  test('文件夹发送：probe 宣告里带上 relPath，供对端建目录', () async {
    final channel = _StubControlChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox-probe');

    final source = File('${tempRoot.path}/src.bin');
    await source.writeAsBytes(Uint8List(8));

    // probe 会等回执超时 400ms，这里用不等待的方式断言发帧内容即可。
    unawaited(repo.sendFileToPeer('p1', source.path,
        remoteName: 'photos_a.bin', remoteRelPath: 'photos/a.bin'));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final probe = channel.sent.firstWhere(
        (e) => e['kind'] == MeshMessageKind.fileProbe,
        orElse: () => <String, dynamic>{});
    expect(probe, isNotEmpty);
    final payload = (probe['payload'] as Map).cast<String, Object?>();
    expect(payload['name'], 'photos_a.bin');
    expect(payload['relPath'], 'photos/a.bin');

    // 不传相对路径时，帧里不带这个键（旧对端完全不受影响）。
    channel.sent.clear();
    unawaited(repo.sendFileToPeer('p1', source.path));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final flat = channel.sent.firstWhere(
        (e) => e['kind'] == MeshMessageKind.fileProbe,
        orElse: () => <String, dynamic>{});
    expect((flat['payload'] as Map).containsKey('relPath'), isFalse);

    repo.dispose();
  });
}

void unawaited(Future<void> future) {}
