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
      permissions: permissions ??
          PermissionSet.from([Permission.viewTelemetry, Permission.fileCopy]),
      channel: ChannelMode.lan,
    );

/// 桩通道：可以在收到 `fileProbe` 时立刻「回话」，模拟对端报进度。
class _StubChannel extends ControlChannel {
  _StubChannel({this.replyProgressBytes});

  /// 非 null 时，收到探测即以这个字节数回 `fileProgress`。
  final int? replyProgressBytes;

  /// 回话要投给哪个仓库（仓库本身当对端）。
  MeshRepository? repo;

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
    final bytes = replyProgressBytes;
    if (kind == MeshMessageKind.fileProbe && bytes != null) {
      final map = (payload as Map).cast<String, dynamic>();
      repo?.handleFileProgress(peerId, {
        'taskId': map['taskId'],
        'receivedBytes': bytes,
      });
    }
  }

  Iterable<Map<String, dynamic>> of(String kind) =>
      sent.where((m) => m['kind'] == kind).map((m) => m);
}

MeshRepository _repo(_StubChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  channel.repo = repo;
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

Uint8List _payload(int length) =>
    Uint8List.fromList(List<int>.generate(length, (i) => (i * 7 + 11) & 0xFF));

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_resume_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  group('续传探测', () {
    test('对端报已收 8 KiB：首片从 8192 起发，不重发前面的字节', () async {
      final source = File('${tempRoot.path}/big.bin');
      final bytes = _payload(32 * 1024);
      await source.writeAsBytes(bytes);

      final channel = _StubChannel(replyProgressBytes: 8 * 1024);
      final repo = _repo(channel);

      final task = await repo.sendFileToPeer('p1', source.path);
      expect(task, isNotNull);
      expect(task!.status, TransferStatus.done);

      final probes = channel.of(MeshMessageKind.fileProbe).toList();
      expect(probes.length, 1);
      expect((probes.single['payload'] as Map)['totalBytes'], bytes.length);

      final chunks = channel.of(MeshMessageKind.fileChunk).map((m) {
        final payload = (m['payload'] as Map).cast<String, dynamic>();
        return decodeFileChunk(base64Decode(payload['data'] as String))!;
      }).toList();
      expect(chunks, isNotEmpty);
      expect(chunks.first.offset, 8 * 1024);
      final covered = chunks.fold<int>(0, (sum, c) => sum + c.payload.length);
      expect(covered, bytes.length - 8 * 1024);
    });

    test('对端不回话：探测超时后从 0 开始发，不把传输卡死', () async {
      final source = File('${tempRoot.path}/no_reply.bin');
      await source.writeAsBytes(_payload(9 * 1024));

      final channel = _StubChannel();
      final repo = _repo(channel);

      final task = await repo.sendFileToPeer('p1', source.path);
      expect(task!.status, TransferStatus.done);

      final first = channel.of(MeshMessageKind.fileChunk).first;
      final frame = base64Decode((first['payload'] as Map)['data'] as String);
      expect(decodeFileChunk(frame)!.offset, 0);
    });

    test('对端报的偏移大于总长：按总长截断，直接判完成不再发', () async {
      final source = File('${tempRoot.path}/done.bin');
      final bytes = _payload(4 * 1024);
      await source.writeAsBytes(bytes);

      final channel = _StubChannel(replyProgressBytes: bytes.length);
      final repo = _repo(channel);

      final task = await repo.sendFileToPeer('p1', source.path);
      expect(task!.status, TransferStatus.done);
      expect(task.transferredBytes, bytes.length);
      // 已经收全的场景不必再发分片。
      expect(channel.of(MeshMessageKind.fileChunk), isEmpty);
    });
  });

  group('应答对端探测', () {
    test('收件目录已有 .part：回报真实已收字节', () async {
      final inbox = Directory('${tempRoot.path}/inbox');
      await inbox.create(recursive: true);

      final channel = _StubChannel();
      final repo = _repo(channel);
      repo.configureTransferInbox(inbox.path);

      final sink = InboundFileSink(
        taskId: 't-probe',
        name: '报告.pdf',
        directory: inbox,
        expectedTotalSize: 64 * 1024,
      );
      await File(sink.partPath).writeAsBytes(_payload(16 * 1024));

      await repo.handleFileProbe('p1', {
        'taskId': 't-probe',
        'name': '报告.pdf',
        'totalBytes': 64 * 1024,
      });

      final replies = channel.of(MeshMessageKind.fileProgress).toList();
      expect(replies.length, 1);
      final payload =
          (replies.single['payload'] as Map).cast<String, dynamic>();
      expect(payload['taskId'], 't-probe');
      expect(payload['receivedBytes'], 16 * 1024);
    });

    test('.part 已等于总长：直接收尾改名，回报收满', () async {
      final inbox = Directory('${tempRoot.path}/inbox2');
      await inbox.create(recursive: true);

      final channel = _StubChannel();
      final repo = _repo(channel);
      repo.configureTransferInbox(inbox.path);

      final sink = InboundFileSink(
        taskId: 't-full',
        name: 'movie.mp4',
        directory: inbox,
        expectedTotalSize: 8 * 1024,
      );
      await File(sink.partPath).writeAsBytes(_payload(8 * 1024));

      await repo.handleFileProbe('p1', {
        'taskId': 't-full',
        'name': 'movie.mp4',
        'totalBytes': 8 * 1024,
      });

      final payload =
          (channel.of(MeshMessageKind.fileProgress).single['payload'] as Map)
              .cast<String, dynamic>();
      expect(payload['receivedBytes'], 8 * 1024);
      expect(await File(sink.partPath).exists(), isFalse);
      expect(await File(sink.finalPath).exists(), isTrue);
    });

    test('没有 fileCopy 权限：谢绝探测，不泄露目录状态', () async {
      final channel = _StubChannel();
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      channel.repo = repo;
      repo.upsertPeer(PeerSession(
        device: _peer('p1', permissions: PermissionSet.defaults()),
        status: ConnectionStatus.connected,
      ));

      await repo.handleFileProbe('p1', {
        'taskId': 't-denied',
        'name': 'x.bin',
        'totalBytes': 1024,
      });

      expect(channel.of(MeshMessageKind.fileProgress), isEmpty);
    });
  });
}
