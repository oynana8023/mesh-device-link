import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _bytes(int length, [int seed = 0]) => Uint8List.fromList(
    List<int>.generate(length, (i) => (i * 7 + seed) & 0xFF));

void main() {
  group('crc32Of', () {
    test('空载荷为 0', () {
      expect(crc32Of(const <int>[]), 0);
    });

    test('已知向量：123456789 → 0xCBF43926', () {
      // IEEE 802.3 标准校验值，双端必须一致，否则分片永远对不上。
      final ascii = '123456789'.codeUnits;
      expect(crc32Of(ascii), 0xCBF43926);
    });

    test('同内容不同实例结果一致，改一个字节即变', () {
      final a = _bytes(256, 1);
      final b = Uint8List.fromList(a);
      expect(crc32Of(a), crc32Of(b));
      b[10] = b[10] ^ 0xFF;
      expect(crc32Of(a) != crc32Of(b), isTrue);
    });
  });

  group('分片编解码', () {
    test('往返保留偏移、总大小、首末标记与载荷', () {
      final payload = _bytes(1024, 3);
      final raw = encodeFileChunk(
        taskId: 'task-1',
        offset: 4096,
        totalSize: 8192,
        first: false,
        last: true,
        payload: payload,
      );
      final chunk = decodeFileChunk(raw);
      expect(chunk, isNotNull);
      expect(chunk!.taskId, 'task-1');
      expect(chunk.offset, 4096);
      expect(chunk.totalSize, 8192);
      expect(chunk.first, isFalse);
      expect(chunk.last, isTrue);
      expect(chunk.end, 4096 + payload.length);
      expect(chunk.crc32, crc32Of(payload));
      expect(chunk.payload, payload);
    });

    test('中文任务 ID 往返不丢字节', () {
      final raw = encodeFileChunk(
        taskId: '任务-中文',
        offset: 0,
        totalSize: 4,
        first: true,
        last: true,
        payload: _bytes(4),
      );
      final chunk = decodeFileChunk(raw);
      expect(chunk?.taskId, '任务-中文');
    });

    test('魔数错、版本错、长度不足、任务 ID 空都返回 null', () {
      final good = encodeFileChunk(
        taskId: 't',
        offset: 0,
        totalSize: 1,
        first: true,
        last: true,
        payload: _bytes(1),
      );

      final badMagic = Uint8List.fromList(good)..[0] = 0x00;
      expect(decodeFileChunk(badMagic), isNull);

      final badVersion = Uint8List.fromList(good)..[2] = 9;
      expect(decodeFileChunk(badVersion), isNull);

      expect(decodeFileChunk(Uint8List(10)), isNull);

      final zeroId = Uint8List.fromList(good)..[4] = 0;
      expect(decodeFileChunk(zeroId), isNull);
    });

    test('载荷超上限与空任务 ID 在编码阶段就被拒', () {
      expect(
        () => encodeFileChunk(
          taskId: 't',
          offset: 0,
          totalSize: maxFileChunkBytes + 1,
          first: true,
          last: true,
          payload: _bytes(maxFileChunkBytes + 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeFileChunk(
          taskId: '',
          offset: 0,
          totalSize: 1,
          first: true,
          last: true,
          payload: _bytes(1),
        ),
        throwsArgumentError,
      );
      expect(
        () => encodeFileChunk(
          taskId: 't',
          offset: -1,
          totalSize: 1,
          first: true,
          last: true,
          payload: _bytes(1),
        ),
        throwsArgumentError,
      );
    });
  });

  group('planFileChunks', () {
    test('空文件也规划一片首且末的零长分片', () {
      final plans = planFileChunks(totalSize: 0);
      expect(plans, hasLength(1));
      expect(plans.single.offset, 0);
      expect(plans.single.length, 0);
      expect(plans.single.first, isTrue);
      expect(plans.single.last, isTrue);
    });

    test('恰好一片时首末同为真', () {
      final plans = planFileChunks(totalSize: maxFileChunkBytes);
      expect(plans, hasLength(1));
      expect(plans.single.first, isTrue);
      expect(plans.single.last, isTrue);
    });

    test('多片：偏移连续、末片补齐余量', () {
      final total = maxFileChunkBytes * 2 + 123;
      final plans = planFileChunks(totalSize: total);
      expect(plans, hasLength(3));
      expect(plans[0].offset, 0);
      expect(plans[1].offset, maxFileChunkBytes);
      expect(plans[2].offset, maxFileChunkBytes * 2);
      expect(plans[2].length, 123);
      expect(plans.where((p) => p.first), hasLength(1));
      expect(plans.where((p) => p.last), hasLength(1));
      final sum = plans.fold<int>(0, (acc, p) => acc + p.length);
      expect(sum, total);
    });

    test('负大小直接报错', () {
      expect(() => planFileChunks(totalSize: -5), throwsArgumentError);
    });
  });

  group('FileChunkAssembler', () {
    FileChunk chunkAt(int offset, List<int> data,
            {required int total, bool first = false, bool last = false}) =>
        FileChunk(
          taskId: 't1',
          offset: offset,
          totalSize: total,
          crc32: crc32Of(data),
          first: first,
          last: last,
          payload: Uint8List.fromList(data),
        );

    test('顺序喂入直到末片收完', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      final first = chunkAt(0, _bytes(4, 1), total: 8, first: true);
      final second = chunkAt(4, _bytes(4, 2), total: 8, last: true);

      expect(assembler.feed(first).outcome, ChunkOutcome.accepted);
      expect(assembler.receivedBytes, 4);
      expect(assembler.remainingBytes, 4);

      final done = assembler.feed(second);
      expect(done.outcome, ChunkOutcome.accepted);
      expect(done.complete, isTrue);
      expect(assembler.isComplete, isTrue);
      expect(assembler.receivedBytes, 8);
      expect(assembler.remainingBytes, 0);
    });

    test('偏移跳跃拒收且不推进进度', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      assembler.feed(chunkAt(0, _bytes(4), total: 12, first: true));
      final jump = assembler.feed(chunkAt(8, _bytes(4), total: 12));
      expect(jump.outcome, ChunkOutcome.outOfOrder);
      expect(assembler.receivedBytes, 4);
    });

    test('CRC 不匹配拒收，修复后同偏移可重发', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      assembler.feed(chunkAt(0, _bytes(4), total: 8, first: true));

      final bad = FileChunk(
        taskId: 't1',
        offset: 4,
        totalSize: 8,
        crc32: 0xDEADBEEF,
        first: false,
        last: true,
        payload: Uint8List.fromList(_bytes(4)),
      );
      expect(assembler.feed(bad).outcome, ChunkOutcome.checksumMismatch);
      expect(assembler.receivedBytes, 4);

      final retry = chunkAt(4, _bytes(4), total: 8, last: true);
      expect(assembler.feed(retry).outcome, ChunkOutcome.accepted);
      expect(assembler.isComplete, isTrue);
    });

    test('任务 ID 不匹配拒收', () {
      final assembler = FileChunkAssembler(taskId: 'other');
      final fed = assembler
          .feed(chunkAt(0, _bytes(2), total: 2, first: true, last: true));
      expect(fed.outcome, ChunkOutcome.wrongTask);
      expect(assembler.receivedBytes, 0);
    });

    test('收完之后迟到的重复片按 alreadyComplete 丢弃', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      assembler.feed(chunkAt(0, _bytes(2), total: 2, first: true, last: true));
      final late = assembler
          .feed(chunkAt(0, _bytes(2), total: 2, first: true, last: true));
      expect(late.outcome, ChunkOutcome.alreadyComplete);
    });

    test('末片但总大小对不上时不收尾', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      assembler.feed(chunkAt(0, _bytes(4), total: 10, first: true));
      final premature =
          assembler.feed(chunkAt(4, _bytes(4), total: 10, last: true));
      expect(premature.outcome, ChunkOutcome.incomplete);
      expect(assembler.isComplete, isFalse);
      expect(assembler.receivedBytes, 8);
    });

    test('越过文件末尾的脏片被拒收', () {
      final assembler = FileChunkAssembler(taskId: 't1', expectedTotalSize: 4);
      final overflow =
          assembler.feed(chunkAt(0, _bytes(8), total: 4, first: true));
      expect(overflow.outcome, ChunkOutcome.overflowsFile);
      expect(assembler.receivedBytes, 0);
    });

    test('首片重置进度，支持对端整体重传', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      assembler.feed(chunkAt(0, _bytes(4), total: 8, first: true));
      assembler.feed(chunkAt(4, _bytes(4), total: 8));
      expect(assembler.receivedBytes, 8);

      final restart =
          assembler.feed(chunkAt(0, _bytes(4), total: 8, first: true));
      expect(restart.outcome, ChunkOutcome.accepted);
      expect(assembler.receivedBytes, 4);
      expect(assembler.isComplete, isFalse);
    });

    test('resumeFrom 断点续传：从中途接上只接受后续片', () {
      final assembler = FileChunkAssembler(taskId: 't1', expectedTotalSize: 8);
      assembler.resumeFrom(4);
      expect(assembler.receivedBytes, 4);
      expect(assembler.remainingBytes, 4);

      final early = assembler.feed(chunkAt(0, _bytes(4), total: 8));
      expect(early.outcome, ChunkOutcome.outOfOrder);

      final tail = assembler.feed(chunkAt(4, _bytes(4), total: 8, last: true));
      expect(tail.outcome, ChunkOutcome.accepted);
      expect(assembler.isComplete, isTrue);
    });

    test('resumeFrom 拒绝负偏移与超出总大小的偏移', () {
      final assembler = FileChunkAssembler(taskId: 't1', expectedTotalSize: 4);
      expect(() => assembler.resumeFrom(-1), throwsArgumentError);
      expect(() => assembler.resumeFrom(5), throwsArgumentError);
    });

    test('关闭校验时 CRC 错也能收（调试用途）', () {
      final assembler =
          FileChunkAssembler(taskId: 't1', validateChecksum: false);
      final bad = FileChunk(
        taskId: 't1',
        offset: 0,
        totalSize: 2,
        crc32: 1,
        first: true,
        last: true,
        payload: Uint8List.fromList(_bytes(2)),
      );
      expect(assembler.feed(bad).outcome, ChunkOutcome.accepted);
    });

    test('总大小未知时 remainingBytes 为 null，收到首片后回填', () {
      final assembler = FileChunkAssembler(taskId: 't1');
      expect(assembler.remainingBytes, isNull);
      assembler.feed(chunkAt(0, _bytes(2), total: 6, first: true));
      expect(assembler.remainingBytes, 4);
    });
  });

  test('端到端：规划 → 编码 → 解码 → 装配，字节还原', () {
    final source = _bytes(200 * 1024 + 7, 5);
    final plans = planFileChunks(totalSize: source.length);
    final assembler = FileChunkAssembler(taskId: 'e2e');
    final restored = <int>[];

    for (final plan in plans) {
      final piece = source.sublist(plan.offset, plan.offset + plan.length);
      final raw = encodeFileChunk(
        taskId: 'e2e',
        offset: plan.offset,
        totalSize: source.length,
        first: plan.first,
        last: plan.last,
        payload: piece,
      );
      final chunk = decodeFileChunk(raw)!;
      final assembled = assembler.feed(chunk);
      expect(assembled.outcome, ChunkOutcome.accepted);
      restored.addAll(assembled.bytes!);
    }

    expect(assembler.isComplete, isTrue);
    expect(restored.length, source.length);
    expect(crc32Of(restored), crc32Of(source));
  });
}
