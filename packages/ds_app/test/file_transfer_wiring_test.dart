import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/file_transfer/inbound_file_sink.dart';
import 'package:ds_app/mesh_repository.dart';
import 'package:ds_control/ds_control.dart';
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

MeshRepository _repoWithPeer(_StubControlChannel channel,
    {PermissionSet? permissions}) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1', permissions: permissions),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_tx_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  group('发送文件', () {
    test('分片走 fileChunk 通道，回环装配后字节完全一致', () async {
      final source = File('${tempRoot.path}/payload.bin');
      final bytes = Uint8List.fromList(
          List<int>.generate(40 * 1024 + 17, (i) => (i * 13 + 5) & 0xFF));
      await source.writeAsBytes(bytes);

      final channel = _StubControlChannel();
      final repo = _repoWithPeer(channel);

      final task = await repo.sendFileToPeer('p1', source.path);

      expect(task, isNotNull);
      expect(task!.status, TransferStatus.done);
      expect(task.totalBytes, bytes.length);
      expect(task.transferredBytes, bytes.length);
      expect(task.direction, TransferDirection.upload);
      expect(task.finishedAt, isNotNull);

      final chunks = channel.sent
          .where((m) => m['kind'] == MeshMessageKind.fileChunk)
          .toList();
      expect(chunks.length, greaterThan(1));
      expect(channel.sent.every((m) => m['peerId'] == 'p1'), isTrue);

      // 真实回环：把发出去的每一片 base64 解回帧，重新装配成文件比对内容。
      final target = _MemoryTarget(bytes.length);
      final receiver = FileChunkReceiver(
        taskId: task.taskId,
        write: target.writeAt,
        expectedTotalSize: bytes.length,
      );
      for (final message in chunks) {
        final payload = message['payload'] as Map<String, dynamic>;
        expect(payload['taskId'], task.taskId);
        expect(payload['name'], 'payload.bin');
        final frame = base64Decode(payload['data'] as String);
        final assembled = await receiver.accept(frame);
        expect(assembled.outcome, ChunkOutcome.accepted);
      }
      expect(receiver.isComplete, isTrue);
      expect(target.data, bytes);
    });

    test('空文件也能发完（一片零长首末片）', () async {
      final source = File('${tempRoot.path}/empty.txt');
      await source.writeAsBytes(const <int>[]);
      final channel = _StubControlChannel();
      final repo = _repoWithPeer(channel);

      final task = await repo.sendFileToPeer('p1', source.path);

      expect(task?.status, TransferStatus.done);
      expect(task?.totalBytes, 0);
      // 先探测续传位点，再发那一片零长首末片。
      final chunks = channel.sent
          .where((m) => m['kind'] == MeshMessageKind.fileChunk)
          .toList();
      expect(chunks, hasLength(1));
    });

    test('源文件不存在：返回 null，不留假任务', () async {
      final channel = _StubControlChannel();
      final repo = _repoWithPeer(channel);

      final task = await repo.sendFileToPeer('p1', '${tempRoot.path}/nope.bin');

      expect(task, isNull);
      expect(repo.transfers, isEmpty);
      expect(channel.sent, isEmpty);
    });

    test('对端离线：返回 null，不发任何分片', () async {
      final source = File('${tempRoot.path}/x.bin');
      await source.writeAsBytes(Uint8List(16));
      final channel = _StubControlChannel();
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        status: ConnectionStatus.disconnected,
      ));

      final task = await repo.sendFileToPeer('p1', source.path);

      expect(task, isNull);
      expect(channel.sent, isEmpty);
    });

    test('无通道时返回 null，不抛异常', () async {
      final source = File('${tempRoot.path}/y.bin');
      await source.writeAsBytes(Uint8List(8));
      final repo = MeshRepository(localDeviceId: 'local');

      expect(await repo.sendFileToPeer('p1', source.path), isNull);
    });
  });

  group('入站分片', () {
    test('未授权 fileCopy 时不落盘、不入队', () async {
      final channel = _StubControlChannel();
      final repo = _repoWithPeer(channel);
      final inbox = Directory('${tempRoot.path}/inbox');
      repo.configureTransferInbox(inbox.path);

      final frame = encodeFileChunk(
        taskId: 'in-1',
        offset: 0,
        totalSize: 4,
        first: true,
        last: true,
        payload: Uint8List.fromList(<int>[1, 2, 3, 4]),
      );
      await repo.handleInboundFileChunk('p1', {
        'taskId': 'in-1',
        'name': 'evil.bin',
        'totalBytes': 4,
        'data': base64Encode(frame),
      });

      expect(repo.transfers, isEmpty);
      expect(await inbox.exists(), isFalse);
    });

    test('已授权 fileCopy：收齐后写入收件目录并改名去掉 .part', () async {
      final channel = _StubControlChannel();
      final repo = _repoWithPeer(
        channel,
        permissions: PermissionSet.from(
            <Permission>[Permission.viewTelemetry, Permission.fileCopy]),
      );
      final inbox = Directory('${tempRoot.path}/inbox');
      repo.configureTransferInbox(inbox.path);

      final payload = Uint8List.fromList(List<int>.generate(8, (i) => i + 1));
      final frame = encodeFileChunk(
        taskId: 'in-2',
        offset: 0,
        totalSize: payload.length,
        first: true,
        last: true,
        payload: payload,
      );
      await repo.handleInboundFileChunk('p1', {
        'taskId': 'in-2',
        'name': '../../逃逸.bin',
        'totalBytes': payload.length,
        'data': base64Encode(frame),
      });

      // 文件名被清洗：取末段、去掉 `..`，落点固定在收件目录内。
      final written = File('${inbox.path}/逃逸.bin');
      expect(await written.exists(), isTrue);
      expect(await written.readAsBytes(), payload);
      expect(await File('${inbox.path}/逃逸.bin.part').exists(), isFalse);

      final task = repo.transfers.firstWhere((t) => t.taskId == 'in-2');
      expect(task.status, TransferStatus.done);
      expect(task.direction, TransferDirection.download);
      expect(task.transferredBytes, payload.length);
    });

    test('脏载荷（base64 非法 / 缺字段）直接丢弃，不抛异常', () async {
      final channel = _StubControlChannel();
      final repo = _repoWithPeer(
        channel,
        permissions: PermissionSet.from(
            <Permission>[Permission.viewTelemetry, Permission.fileCopy]),
      );
      repo.configureTransferInbox('${tempRoot.path}/inbox');

      await repo.handleInboundFileChunk('p1', {'taskId': 'x', 'data': '!!!'});
      await repo.handleInboundFileChunk('p1', {'data': 'AAAA'});
      await repo.handleInboundFileChunk('p1', {'taskId': 'y'});

      expect(repo.transfers, isEmpty);
    });
  });

  group('InboundFileSink 文件名清洗', () {
    test('路径分隔符与 .. 都被剥掉', () {
      expect(sanitizeIncomingName('../../etc/passwd'), 'passwd');
      expect(sanitizeIncomingName('C:\\Windows\\evil.dll'), 'evil.dll');
      expect(sanitizeIncomingName('..'), 'received.bin');
      expect(sanitizeIncomingName('   '), 'received.bin');
      expect(sanitizeIncomingName('正常名字.txt'), '正常名字.txt');
    });

    test('控制字符被剔除，超长名被截断', () {
      expect(sanitizeIncomingName('a\u0000b\u0007c.txt'), 'abc.txt');
      final long = 'n' * 300;
      expect(sanitizeIncomingName(long).length, 120);
    });

    test('prepare 接上已有 .part 时返回其长度；超过总大小则删除重来', () async {
      final dir = Directory('${tempRoot.path}/part');
      await dir.create(recursive: true);
      final sink = InboundFileSink(
          taskId: 't', name: 'f.bin', directory: dir, expectedTotalSize: 100);

      await File(sink.partPath).writeAsBytes(Uint8List(30));
      expect(await sink.prepare(), 30);

      await File(sink.partPath).writeAsBytes(Uint8List(120));
      expect(await sink.prepare(), 0);
      expect(await File(sink.partPath).exists(), isFalse);
    });
  });
}

/// 内存目标：按偏移写入并检测越界。
class _MemoryTarget {
  final int size;
  final Uint8List data;

  _MemoryTarget(this.size) : data = Uint8List(size);

  Uint8List get _buffer => data;

  Future<void> writeAt(int offset, Uint8List bytes) async {
    if (offset < 0 || offset + bytes.length > size) {
      throw StateError('写入越界');
    }
    _buffer.setRange(offset, offset + bytes.length, bytes);
  }
}
