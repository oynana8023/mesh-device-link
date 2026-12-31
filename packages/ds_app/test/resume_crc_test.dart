import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.from(
          <Permission>[Permission.viewTelemetry, Permission.fileCopy]),
      channel: ChannelMode.lan,
    );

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
    sent.add({'peerId': peerId, 'kind': kind, 'payload': payload});
  }
}

MeshRepository _repo(ControlChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  return repo;
}

Future<void> _waitUntil(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

List<Map<String, dynamic>> _framesOf(_StubChannel channel, String kind) =>
    channel.sent
        .where((e) => e['kind'] == kind)
        .map((e) => (e['payload'] as Map).cast<String, dynamic>())
        .toList();

void main() {
  late Directory tempRoot;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('mesh_crc_test');
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  group('prefixCrc32', () {
    test('同一段内容算出同一个值，改一个字节就变', () async {
      final a = File('${tempRoot.path}/a.bin');
      final b = File('${tempRoot.path}/b.bin');
      await a.writeAsBytes(
          Uint8List.fromList(List<int>.generate(4096, (i) => i % 251)));
      await b.writeAsBytes(
          Uint8List.fromList(List<int>.generate(4096, (i) => i % 251)));
      final crcA = await prefixCrc32(a, 4096);
      final crcB = await prefixCrc32(b, 4096);
      expect(crcA, crcB);
      expect(crcA, greaterThan(0));

      final bytes = await b.readAsBytes();
      bytes[2048] = (bytes[2048] + 1) % 256;
      await b.writeAsBytes(bytes);
      expect(await prefixCrc32(b, 4096), isNot(crcA));
    });

    test('长度为 0 返回 0（没有已收字节，用不着校验）', () async {
      final f = File('${tempRoot.path}/zero.bin');
      await f.writeAsBytes(Uint8List.fromList([1, 2, 3]));
      expect(await prefixCrc32(f, 0), 0);
      expect(await prefixCrc32(f, -5), 0);
    });

    test('超过文件实际长度时按实际内容算，不抛异常', () async {
      final f = File('${tempRoot.path}/short.bin');
      await f.writeAsBytes(Uint8List.fromList([9, 8, 7]));
      final crc = await prefixCrc32(f, 1024);
      expect(crc, greaterThan(0));
    });

    test('只采样头尾窗口：中间改动不影响结果，尾部改动一定影响', () async {
      final size = prefixCrcWindow * 4;
      final f = File('${tempRoot.path}/big.bin');
      await f.writeAsBytes(Uint8List.fromList(List<int>.filled(size, 7)));
      final before = await prefixCrc32(f, size);

      final bytes = await f.readAsBytes();
      bytes[prefixCrcWindow * 2] = 1; // 中间：不在采样窗口内
      await f.writeAsBytes(bytes);
      expect(await prefixCrc32(f, size), before);

      bytes[size - 1] = 2; // 尾部窗口内
      await f.writeAsBytes(bytes);
      expect(await prefixCrc32(f, size), isNot(before));
    });
  });

  test('接收端探测应答带上 .part 的采样 CRC', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox');

    final dir = Directory('${tempRoot.path}/inbox');
    await dir.create(recursive: true);
    final part = File('${dir.path}/movie.bin.part');
    await part.writeAsBytes(
        Uint8List.fromList(List<int>.generate(2048, (i) => i % 97)));

    await repo.handleFileProbe('p1', {
      'taskId': 'up-1',
      'name': 'movie.bin',
      'totalBytes': 8192,
    });

    final reply = _framesOf(channel, MeshMessageKind.fileProgress).single;
    expect(reply['receivedBytes'], 2048);
    expect(reply['partCrc'], await prefixCrc32(part, 2048));
    repo.dispose();
  });

  test('探测带 reset 时清掉半截文件，回答 0 且不再报 CRC', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);
    repo.configureTransferInbox('${tempRoot.path}/inbox2');

    final dir = Directory('${tempRoot.path}/inbox2');
    await dir.create(recursive: true);
    final part = File('${dir.path}/movie.bin.part');
    await part.writeAsBytes(Uint8List.fromList(List<int>.filled(1024, 3)));

    await repo.handleFileProbe('p1', {
      'taskId': 'up-2',
      'name': 'movie.bin',
      'totalBytes': 4096,
      'reset': true,
    });

    expect(await part.exists(), isFalse);
    final reply = _framesOf(channel, MeshMessageKind.fileProgress).single;
    expect(reply['receivedBytes'], 0);
    expect(reply.containsKey('partCrc'), isFalse);
    repo.dispose();
  });

  test('续传前缀 CRC 对不上：发送端请对端清空，从 0 重新发', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);

    final source = File('${tempRoot.path}/src.bin');
    await source.writeAsBytes(
        Uint8List.fromList(List<int>.generate(20 * 1024, (i) => i % 251)));

    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => _framesOf(channel, MeshMessageKind.fileProbe).isNotEmpty);
    final firstProbe = _framesOf(channel, MeshMessageKind.fileProbe).first;
    final taskId = firstProbe['taskId'] as String;
    expect(firstProbe.containsKey('reset'), isFalse);

    // 假对端：说「我收了 12 KiB」，但 CRC 与源文件对不上（半截是别的内容）。
    repo.handleFileProgress('p1', {
      'taskId': taskId,
      'receivedBytes': 12 * 1024,
      'partCrc': 0xDEADBEEF,
    });

    await _waitUntil(
        () => _framesOf(channel, MeshMessageKind.fileProbe).length >= 2);
    final secondProbe = _framesOf(channel, MeshMessageKind.fileProbe).last;
    expect(secondProbe['reset'], isTrue);

    repo.handleFileProgress('p1', {'taskId': taskId, 'receivedBytes': 0});
    final done = await sending;

    final chunks = _framesOf(channel, MeshMessageKind.fileChunk);
    expect(chunks, isNotEmpty);
    final firstOffset =
        decodeFileChunk(base64Decode(chunks.first['data'] as String))!.offset;
    expect(firstOffset, 0);
    expect(done!.transferredBytes, 20 * 1024);
    repo.dispose();
  });

  test('续传前缀 CRC 一致时按原偏移续发，不重传已收部分', () async {
    final channel = _StubChannel();
    final repo = _repo(channel);

    final source = File('${tempRoot.path}/src2.bin');
    await source.writeAsBytes(
        Uint8List.fromList(List<int>.generate(20 * 1024, (i) => i % 197)));

    final sending = repo.sendFileToPeer('p1', source.path);
    await _waitUntil(
        () => _framesOf(channel, MeshMessageKind.fileProbe).isNotEmpty);
    final taskId =
        _framesOf(channel, MeshMessageKind.fileProbe).first['taskId'] as String;

    const resumeAt = 12 * 1024;
    repo.handleFileProgress('p1', {
      'taskId': taskId,
      'receivedBytes': resumeAt,
      'partCrc': await prefixCrc32(source, resumeAt),
    });

    final done = await sending;
    final chunks = _framesOf(channel, MeshMessageKind.fileChunk);
    final firstOffset =
        decodeFileChunk(base64Decode(chunks.first['data'] as String))!.offset;
    expect(firstOffset, resumeAt);
    expect(_framesOf(channel, MeshMessageKind.fileProbe).length, 1);
    expect(done!.transferredBytes, 20 * 1024);
    repo.dispose();
  });
}
