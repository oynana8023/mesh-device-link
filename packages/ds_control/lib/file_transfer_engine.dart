import 'dart:async';
import 'dart:typed_data';

import 'file_chunk_codec.dart';

/// 从源文件读一段字节；由调用方用 `RandomAccessFile` / 内存缓冲实现，
/// 传输引擎不碰平台文件 API。
typedef FileChunkReader = Future<Uint8List> Function(int offset, int length);

/// 把一片已编码的分片发出去；真实实现是写 socket / 走信令通道，
/// 测试里是内存回环。
typedef FileChunkSink = Future<void> Function(Uint8List frame);

/// 把一片载荷写到目标文件的指定偏移（接收端实现）。
typedef FileChunkWriter = Future<void> Function(int offset, Uint8List bytes);

/// 分片发送器：按偏移顺序切分、编码、交给 [FileChunkSink] 发出。
///
/// 与传输层解耦，因此同一份逻辑既能跑在「二进制直连」上，也能跑在
/// 「信令通道 + base64」上——后者需要更小的片，用 [chunkBytes] 调。
///
/// 断点续传由 [startOffset] 表达：从中途开始发，接收端用
/// [FileChunkAssembler.resumeFrom] 对上进度即可接上，不必整文件重来。
class FileChunkSender {
  FileChunkSender({
    required this.taskId,
    required this.totalSize,
    required this.reader,
    required this.sink,
    this.chunkBytes = maxFileChunkBytes,
    this.validateChunkBytes = true,
  }) {
    if (validateChunkBytes && chunkBytes <= 0) {
      throw ArgumentError.value(chunkBytes, 'chunkBytes', '分片大小必须为正');
    }
  }

  final String taskId;
  final int totalSize;
  final FileChunkReader reader;
  final FileChunkSink sink;

  /// 每片载荷字节数；信令通道（JSON + base64）请传 8 KiB 左右。
  final int chunkBytes;

  final bool validateChunkBytes;

  /// 已发送字节数（不含 failed 重试前的部分）。
  int get sentBytes => _sent;

  int _sent = 0;

  /// 逐个分片发送。
  ///
  /// - [startOffset]：从该偏移开始发（断点续传）；接收端须已 `resumeFrom` 同一偏移。
  /// - [onProgress]：每片发出后回调累计已发字节。
  /// - [shouldCancel]：返回 true 时中断并返回当前进度（不抛异常，便于 UI 显示「已暂停」）。
  ///
  /// 返回实际已发送到的偏移。
  Future<int> send({
    int startOffset = 0,
    void Function(int sent)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    if (startOffset < 0 || startOffset > totalSize) {
      throw ArgumentError.value(startOffset, 'startOffset', '起始偏移超出文件范围');
    }
    _sent = startOffset;
    var offset = startOffset;
    if (totalSize == 0) {
      // 空文件：仍需发出一片「首且末」零长分片，接收端才知道传输结束。
      final frame = encodeFileChunk(
        taskId: taskId,
        offset: 0,
        totalSize: 0,
        first: true,
        last: true,
        payload: const <int>[],
      );
      await sink(frame);
      onProgress?.call(0);
      return 0;
    }
    while (offset < totalSize) {
      if (shouldCancel?.call() ?? false) break;
      final remaining = totalSize - offset;
      final length = remaining > chunkBytes ? chunkBytes : remaining;
      final piece = await reader(offset, length);
      // 读到的字节数与计划不符（文件被截断 / 读失败）：不发出错位分片。
      if (piece.length != length) {
        throw StateError('读取字节数与计划不一致：预期 $length，实际 ${piece.length}');
      }
      final frame = encodeFileChunk(
        taskId: taskId,
        offset: offset,
        totalSize: totalSize,
        first: offset == 0,
        last: offset + length >= totalSize,
        payload: piece,
      );
      await sink(frame);
      offset += length;
      _sent = offset;
      onProgress?.call(offset);
    }
    return offset;
  }
}

/// 分片接收器：解码 → 校验 → 按偏移落盘 → 收尾。
///
/// 把 [`FileChunkAssembler`] 的判定与真正的写盘动作合成一步，调用方只需
/// 把收到的每一帧喂进 [accept]，并根据返回的 outcome 决定是否要求对端重发。
class FileChunkReceiver {
  FileChunkReceiver({
    required String taskId,
    required this.write,
    this.expectedTotalSize,
    this.validateChecksum = true,
  }) : assembler = FileChunkAssembler(
          taskId: taskId,
          expectedTotalSize: expectedTotalSize,
          validateChecksum: validateChecksum,
        );

  final FileChunkWriter write;
  final FileChunkAssembler assembler;
  final int? expectedTotalSize;
  final bool validateChecksum;

  /// 已落盘字节数。
  int get receivedBytes => assembler.receivedBytes;

  /// 是否收完。
  bool get isComplete => assembler.isComplete;

  /// 剩余字节数。
  int? get remainingBytes => assembler.remainingBytes;

  /// 接收端重启后接上旧临时文件：把已落盘字节数告知装配器。
  void resumeFrom(int offset) => assembler.resumeFrom(offset);

  /// 喂入一帧原始字节（已解码或未解码都可以）。
  ///
  /// 返回值里的 [AssembledChunk.outcome] 决定后续动作：
  /// - `accepted`：已落盘，继续等下一片；
  /// - `outOfOrder`：对端应把 `assembler.receivedBytes` 作为新的 startOffset 重发；
  /// - `checksumMismatch`：只需重发这一片；
  /// - `incomplete`：末片到了但总长不足，继续等缺失片。
  Future<AssembledChunk> accept(Uint8List frame) async {
    final chunk = decodeFileChunk(frame);
    if (chunk == null) {
      throw const FormatException('文件分片格式不合法');
    }
    final assembled = assembler.feed(chunk);
    if (assembled.accepted && assembled.bytes != null) {
      await write(chunk.offset, assembled.bytes!);
    }
    return assembled;
  }
}
