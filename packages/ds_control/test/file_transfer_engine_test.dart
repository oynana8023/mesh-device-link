import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _source(int length) =>
    Uint8List.fromList(List<int>.generate(length, (i) => (i * 31 + 11) & 0xFF));

/// 内存目标文件：按偏移写入，越界即报错（真机上写坏文件就是这样暴露的）。
class _MemoryTarget {
  _MemoryTarget(this.size);

  final int size;
  final Uint8List buffer = Uint8List(0);
  late final Uint8List data = Uint8List(size);

  Future<void> writeAt(int offset, Uint8List bytes) async {
    if (offset < 0 || offset + bytes.length > size) {
      throw StateError('写入越界：$offset + ${bytes.length} > $size');
    }
    data.setRange(offset, offset + bytes.length, bytes);
  }
}

void main() {
  group('FileChunkSender + FileChunkReceiver 回环', () {
    test('完整文件往返一致，进度单调递增', () async {
      final source = _source(50 * 1024 + 3);
      final target = _MemoryTarget(source.length);
      final receiver = FileChunkReceiver(
        taskId: 'loop',
        write: target.writeAt,
        expectedTotalSize: source.length,
      );

      final progress = <int>[];
      final sender = FileChunkSender(
        taskId: 'loop',
        totalSize: source.length,
        reader: (offset, length) async =>
            Uint8List.sublistView(source, offset, offset + length),
        sink: (frame) async {
          final result = await receiver.accept(frame);
          expect(result.outcome, ChunkOutcome.accepted);
        },
      );

      final sent = await sender.send(onProgress: progress.add);

      expect(sent, source.length);
      expect(receiver.isComplete, isTrue);
      expect(receiver.receivedBytes, source.length);
      expect(target.data, source);
      expect(progress.last, source.length);
      // 进度必须单调递增，UI 进度条才不会跳回去。
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i] > progress[i - 1], isTrue);
      }
    });

    test('空文件：发一片零长首末片即可收尾', () async {
      final receiver = FileChunkReceiver(
        taskId: 'empty',
        write: (offset, bytes) async {},
        expectedTotalSize: 0,
      );
      final sender = FileChunkSender(
        taskId: 'empty',
        totalSize: 0,
        reader: (offset, length) async => Uint8List(0),
        sink: receiver.accept,
      );

      final sent = await sender.send();

      expect(sent, 0);
      expect(receiver.isComplete, isTrue);
    });

    test('断点续传：从一半开始发，接收端 resumeFrom 同一偏移即接上', () async {
      final source = _source(40 * 1024);
      final target = _MemoryTarget(source.length);
      final half = 20 * 1024;
      // 模拟「前半段已经传过」：先把已有部分落进目标。
      await target.writeAt(0, Uint8List.sublistView(source, 0, half));

      final receiver = FileChunkReceiver(
        taskId: 'resume',
        write: target.writeAt,
        expectedTotalSize: source.length,
      )..resumeFrom(half);

      final sender = FileChunkSender(
        taskId: 'resume',
        totalSize: source.length,
        reader: (offset, length) async =>
            Uint8List.sublistView(source, offset, offset + length),
        sink: receiver.accept,
      );

      final sent = await sender.send(startOffset: half);

      expect(sent, source.length);
      expect(receiver.isComplete, isTrue);
      expect(target.data, source);
    });

    test('取消后返回当前偏移，重发可接续', () async {
      final source = _source(30 * 1024);
      final target = _MemoryTarget(source.length);
      final receiver = FileChunkReceiver(
        taskId: 'cancel',
        write: target.writeAt,
        expectedTotalSize: source.length,
      );

      var frames = 0;
      final sender = FileChunkSender(
        taskId: 'cancel',
        totalSize: source.length,
        chunkBytes: 4096,
        reader: (offset, length) async =>
            Uint8List.sublistView(source, offset, offset + length),
        sink: receiver.accept,
      );

      final stoppedAt = await sender.send(shouldCancel: () => ++frames > 2);
      expect(stoppedAt, 2 * 4096);
      expect(receiver.isComplete, isFalse);

      final first = FileChunkSender(
        taskId: 'cancel',
        totalSize: source.length,
        chunkBytes: 4096,
        reader: (offset, length) async =>
            Uint8List.sublistView(source, offset, offset + length),
        sink: receiver.accept,
      );
      final finished = await first.send(startOffset: stoppedAt);

      expect(finished, source.length);
      expect(receiver.isComplete, isTrue);
      expect(target.data, source);
    });

    test('源读取字节数不足时报错而不是发出错位分片', () async {
      final sender = FileChunkSender(
        taskId: 'short',
        totalSize: 1024,
        reader: (offset, length) async => Uint8List(10),
        sink: (frame) async {},
      );
      expect(() => sender.send(), throwsStateError);
    });

    test('起始偏移越界直接报错', () async {
      final sender = FileChunkSender(
        taskId: 'range',
        totalSize: 8,
        reader: (offset, length) async => Uint8List(length),
        sink: (frame) async {},
      );
      expect(() => sender.send(startOffset: -1), throwsArgumentError);
      expect(() => sender.send(startOffset: 9), throwsArgumentError);
    });

    test('分片大小非正时报错', () {
      expect(
        () => FileChunkSender(
          taskId: 'bad',
          totalSize: 1,
          chunkBytes: 0,
          reader: (offset, length) async => Uint8List(length),
          sink: (frame) async {},
        ),
        throwsArgumentError,
      );
    });

    test('乱序帧被接收端判为 outOfOrder，并给出可续传的进度', () async {
      final source = _source(8192);
      final receiver = FileChunkReceiver(
        taskId: 'order',
        write: (offset, bytes) async {},
        expectedTotalSize: source.length,
      );

      final firstFrame = encodeFileChunk(
        taskId: 'order',
        offset: 0,
        totalSize: source.length,
        first: true,
        last: false,
        payload: Uint8List.sublistView(source, 0, 4096),
      );
      final skippedFrame = encodeFileChunk(
        taskId: 'order',
        offset: 4096 * 2,
        totalSize: source.length,
        first: false,
        last: true,
        payload: Uint8List(0),
      );

      expect(
          (await receiver.accept(firstFrame)).outcome, ChunkOutcome.accepted);
      final skipped = await receiver.accept(skippedFrame);
      expect(skipped.outcome, ChunkOutcome.outOfOrder);
      expect(receiver.receivedBytes, 4096);
    });

    test('格式非法的帧抛 FormatException，不写坏文件', () async {
      final receiver = FileChunkReceiver(
        taskId: 'bad-frame',
        write: (offset, bytes) async {
          fail('非法帧不应触发写盘');
        },
      );
      expect(
        () => receiver.accept(Uint8List.fromList(List<int>.filled(30, 0))),
        throwsFormatException,
      );
    });
  });
}
