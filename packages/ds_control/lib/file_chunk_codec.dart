import 'dart:typed_data';

/// 单个文件分片载荷上限（64 KiB）。
///
/// 分片太小会让每片固定头部占比过高、往返确认次数太多；太大则在弱网下
/// 单次重传代价高。64 KiB 是「一条 TCP 段能装下、失败重传也不心疼」的折中。
const int maxFileChunkBytes = 64 * 1024;

/// 分片头部固定长度：magic(2) + version(1) + flags(1) + taskIdLen(1) +
/// offset(8) + totalSize(8) + crc32(4)。
const int fileChunkHeaderBytes = 25;

/// 任务 ID 最大字节数；超出即视为脏帧，不做截断。
const int maxFileTaskIdBytes = 64;

const int _magic0 = 0x44; // 'D'
const int _magic1 = 0x46; // 'F'
const int _version = 1;

/// flags 位 0：首片（接收端据此重置续传基点）。
const int _flagFirst = 0x01;

/// flags 位 1：末片（接收端据此校验总长度并收尾）。
const int _flagLast = 0x02;

/// 一片文件数据。
///
/// 设计要点：
/// - **自带 `offset`**：允许乱序到达、允许断点续传（重连后从 offset 继续发），
///   接收端不必依赖序号连续性。
/// - **自带 `totalSize`**：接收端能提前知道预期字节数，末片缺失时能判定「没传完」。
/// - **自带 `crc32`**：分片级别校验，坏了只重传这一片，不必整文件重来。
class FileChunk {
  /// 传输任务 ID（两端一致的字符串，由发起端生成）。
  final String taskId;

  /// 本片载荷在文件中的起始偏移（字节）。
  final int offset;

  /// 文件总字节数；未知时为 -1。
  final int totalSize;

  /// 载荷 CRC32。
  final int crc32;

  /// 是否为文件首片。
  final bool first;

  /// 是否为文件末片。
  final bool last;

  /// 载荷字节。
  final Uint8List payload;

  const FileChunk({
    required this.taskId,
    required this.offset,
    required this.totalSize,
    required this.crc32,
    required this.first,
    required this.last,
    required this.payload,
  });

  /// 本片结束位置（不含）。
  int get end => offset + payload.length;
}

/// CRC32（IEEE 802.3，多项式 0xEDB88320）查表实现。
///
/// 只依赖整数运算，双端与纯函数测试结果一致；不用 dart:io 的 gzip 之类
/// 平台相关实现，避免 Android / Windows 结果不可比。
int crc32Of(List<int> bytes, [int seed = 0]) {
  var crc = seed ^ 0xFFFFFFFF;
  for (final byte in bytes) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >>> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

final List<int> _crcTable = List<int>.generate(256, (i) {
  var c = i;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
  }
  return c;
}, growable: false);

/// 编码一片文件数据。
Uint8List encodeFileChunk({
  required String taskId,
  required int offset,
  required int totalSize,
  required bool first,
  required bool last,
  required List<int> payload,
}) {
  if (offset < 0) {
    throw ArgumentError.value(offset, 'offset', '偏移不能为负');
  }
  if (payload.length > maxFileChunkBytes) {
    throw ArgumentError('分片载荷超出 $maxFileChunkBytes 字节上限');
  }
  final idBytes = _utf8Bytes(taskId);
  if (idBytes.isEmpty || idBytes.length > maxFileTaskIdBytes) {
    throw ArgumentError('任务 ID 长度须在 1..$maxFileTaskIdBytes 字节之间');
  }
  final out = Uint8List(fileChunkHeaderBytes + idBytes.length + payload.length);
  final bd = ByteData.sublistView(out);
  var flags = 0;
  if (first) flags |= _flagFirst;
  if (last) flags |= _flagLast;
  out[0] = _magic0;
  out[1] = _magic1;
  out[2] = _version;
  out[3] = flags;
  out[4] = idBytes.length;
  out.setRange(5, 5 + idBytes.length, idBytes);
  var cursor = 5 + idBytes.length;
  // taskId 变长，头部其余字段紧跟其后：读的时候也按 taskIdLen 顺延。
  bd.setInt64(cursor, offset, Endian.big);
  cursor += 8;
  bd.setInt64(cursor, totalSize, Endian.big);
  cursor += 8;
  bd.setUint32(cursor, crc32Of(payload), Endian.big);
  cursor += 4;
  out.setRange(cursor, cursor + payload.length, payload);
  return out;
}

/// 解码一片文件数据；格式不合法返回 null（不抛异常，脏帧直接丢）。
FileChunk? decodeFileChunk(Uint8List raw) {
  if (raw.length < fileChunkHeaderBytes) return null;
  if (raw[0] != _magic0 || raw[1] != _magic1) return null;
  if (raw[2] != _version) return null;
  final flags = raw[3];
  final idLen = raw[4];
  if (idLen == 0 || idLen > maxFileTaskIdBytes) return null;
  final headerEnd = 5 + idLen + 20;
  if (raw.length < headerEnd) return null;
  final taskId = _utf8Decode(Uint8List.sublistView(raw, 5, 5 + idLen));
  final bd = ByteData.sublistView(raw);
  var cursor = 5 + idLen;
  final offset = bd.getInt64(cursor, Endian.big);
  cursor += 8;
  final totalSize = bd.getInt64(cursor, Endian.big);
  cursor += 8;
  final checksum = bd.getUint32(cursor, Endian.big);
  cursor += 4;
  if (offset < 0) return null;
  final payload = Uint8List.sublistView(raw, cursor);
  if (payload.length > maxFileChunkBytes) return null;
  return FileChunk(
    taskId: taskId,
    offset: offset,
    totalSize: totalSize,
    crc32: checksum,
    first: flags & _flagFirst != 0,
    last: flags & _flagLast != 0,
    payload: payload,
  );
}

/// 分片接收 / 续传状态机。
///
/// 与传输通道解耦：调用方把每片 [FileChunk] 喂进来，由本类判定
/// 「接不接受、写到哪个偏移、还差多少、什么时候可以收尾」。
///
/// 关键约定（这是断点续传真正生效的地方）：
/// - 只接受**连续**的分片：`offset` 必须等于已写入字节数。乱序 / 回退 / 跳跃的片
///   一律拒收并回报 [`ChunkOutcome.outOfOrder`]，让对端按当前进度重发，
///   而不是把错位数据写花文件。
/// - 首片（`first`）会重置进度，用于「对端重传整个文件」这种重新开始的情况。
/// - CRC 不匹配拒收，不推进进度。
/// - 进度只按「已通过校验并写入」的字节累加，前端看到的进度条不会虚高。
class FileChunkAssembler {
  FileChunkAssembler({
    required this.taskId,
    this.expectedTotalSize,
    this.validateChecksum = true,
  });

  /// 本接收器认领的任务 ID。
  final String taskId;

  /// 预期总字节数；未知传 null，收到首片后按片内 `totalSize` 回填。
  int? expectedTotalSize;

  /// 是否校验分片 CRC（测试 / 调试可关，生产必须开）。
  final bool validateChecksum;

  int _received = 0;
  bool _finished = false;

  /// 已接收并通过校验的字节数。
  int get receivedBytes => _received;

  /// 是否已收完（末片通过校验）。
  bool get isComplete => _finished;

  /// 剩余字节数；总大小未知时返回 null。
  int? get remainingBytes {
    final total = expectedTotalSize;
    if (total == null || total < 0) return null;
    final left = total - _received;
    return left < 0 ? 0 : left;
  }

  /// 喂入一片，返回处理结果与「本次应写入的字节」。
  ///
  /// 调用方只在 `outcome == accepted` 时把 `bytes` 落盘到 `chunk.offset`。
  AssembledChunk feed(FileChunk chunk) {
    if (chunk.taskId != taskId) {
      return AssembledChunk.rejected(ChunkOutcome.wrongTask, chunk);
    }
    if (_finished) {
      return AssembledChunk.rejected(ChunkOutcome.alreadyComplete, chunk);
    }
    if (chunk.totalSize >= 0 && expectedTotalSize == null) {
      expectedTotalSize = chunk.totalSize;
    }
    if (chunk.first) {
      // 对端从头重发：进度归零，避免半途错位后越写越乱。
      _received = 0;
    }
    if (chunk.offset != _received) {
      return AssembledChunk.rejected(ChunkOutcome.outOfOrder, chunk);
    }
    if (validateChecksum && crc32Of(chunk.payload) != chunk.crc32) {
      return AssembledChunk.rejected(ChunkOutcome.checksumMismatch, chunk);
    }
    final total = expectedTotalSize;
    if (total != null && total >= 0 && chunk.end > total) {
      return AssembledChunk.rejected(ChunkOutcome.overflowsFile, chunk);
    }
    _received = chunk.end;
    if (chunk.last) {
      // 末片声明了总大小就必须对得上，否则当作「还没传完」，不收尾。
      if (total != null && total >= 0 && _received != total) {
        return AssembledChunk.rejected(ChunkOutcome.incomplete, chunk);
      }
      _finished = true;
    }
    return AssembledChunk(
      outcome: ChunkOutcome.accepted,
      chunk: chunk,
      bytes: chunk.payload,
      complete: _finished,
    );
  }

  /// 从断点续传：把已落盘的字节数喂给接收器，令其从该偏移继续接受分片。
  ///
  /// 只在「接收端重启后接上旧临时文件」时调用；`offset` 不能超过预期总大小。
  void resumeFrom(int offset) {
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', '续传偏移不能为负');
    }
    final total = expectedTotalSize;
    if (total != null && total >= 0 && offset > total) {
      throw ArgumentError.value(offset, 'offset', '续传偏移超出文件总大小');
    }
    _received = offset;
    _finished = false;
  }
}

/// 单片的处理结果。
enum ChunkOutcome {
  /// 接受，调用方应把 `bytes` 写到 `chunk.offset`。
  accepted,

  /// 任务 ID 不匹配（不属于本接收器）。
  wrongTask,

  /// 该任务已收完，迟到的重复片直接丢。
  alreadyComplete,

  /// 偏移不连续：需要按当前进度重发。
  outOfOrder,

  /// CRC 不匹配：只重传这一片。
  checksumMismatch,

  /// 本片会越过文件末尾：脏数据，丢弃。
  overflowsFile,

  /// 末片到了但总字节数对不上：判定未传完。
  incomplete,
}

/// [FileChunkAssembler.feed] 的返回值。
class AssembledChunk {
  final ChunkOutcome outcome;
  final FileChunk chunk;

  /// 本次应落盘的字节；仅在 [outcome] 为 accepted 时有值。
  final Uint8List? bytes;

  /// 喂入后是否已收完整个文件。
  final bool complete;

  const AssembledChunk({
    required this.outcome,
    required this.chunk,
    this.bytes,
    this.complete = false,
  });

  factory AssembledChunk.rejected(ChunkOutcome outcome, FileChunk chunk) =>
      AssembledChunk(outcome: outcome, chunk: chunk);

  /// 是否为可落盘的接受结果。
  bool get accepted => outcome == ChunkOutcome.accepted;
}

/// 按 [maxFileChunkBytes] 把整块数据切成待发送的分片。
///
/// 只做切分规划（偏移、是否首/末片），不复制数据——真正发送时由调用方
/// 用 [encodeFileChunk] 逐片编码，避免大文件一次性铺满内存。
List<FileChunkPlan> planFileChunks({required int totalSize}) {
  if (totalSize < 0) {
    throw ArgumentError.value(totalSize, 'totalSize', '文件大小不能为负');
  }
  if (totalSize == 0) {
    // 空文件也要发一片「首且末」的零长分片，否则对端不知道传输已结束。
    return const [FileChunkPlan(offset: 0, length: 0, first: true, last: true)];
  }
  final plans = <FileChunkPlan>[];
  var offset = 0;
  while (offset < totalSize) {
    final length = (totalSize - offset > maxFileChunkBytes)
        ? maxFileChunkBytes
        : totalSize - offset;
    plans.add(FileChunkPlan(
      offset: offset,
      length: length,
      first: offset == 0,
      last: offset + length >= totalSize,
    ));
    offset += length;
  }
  return plans;
}

/// 一片的发送计划。
class FileChunkPlan {
  final int offset;
  final int length;
  final bool first;
  final bool last;

  const FileChunkPlan({
    required this.offset,
    required this.length,
    required this.first,
    required this.last,
  });
}

Uint8List _utf8Bytes(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    if (rune < 0x80) {
      out.add(rune);
    } else if (rune < 0x800) {
      out.add(0xC0 | (rune >> 6));
      out.add(0x80 | (rune & 0x3F));
    } else if (rune < 0x10000) {
      out.add(0xE0 | (rune >> 12));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    } else {
      out.add(0xF0 | (rune >> 18));
      out.add(0x80 | ((rune >> 12) & 0x3F));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    }
  }
  return Uint8List.fromList(out);
}

String _utf8Decode(Uint8List bytes) {
  final buf = StringBuffer();
  var i = 0;
  while (i < bytes.length) {
    final b = bytes[i];
    int? codePoint;
    int consume = 1;
    if (b < 0x80) {
      codePoint = b;
    } else if (b & 0xE0 == 0xC0 && i + 1 < bytes.length) {
      codePoint = ((b & 0x1F) << 6) | (bytes[i + 1] & 0x3F);
      consume = 2;
    } else if (b & 0xF0 == 0xE0 && i + 2 < bytes.length) {
      codePoint = ((b & 0x0F) << 12) |
          ((bytes[i + 1] & 0x3F) << 6) |
          (bytes[i + 2] & 0x3F);
      consume = 3;
    } else if (b & 0xF8 == 0xF0 && i + 3 < bytes.length) {
      codePoint = ((b & 0x07) << 18) |
          ((bytes[i + 1] & 0x3F) << 12) |
          ((bytes[i + 2] & 0x3F) << 6) |
          (bytes[i + 3] & 0x3F);
      consume = 4;
    } else {
      // 非法字节：用替换字符占位，不整帧丢弃（任务 ID 只要两端一致即可）。
      codePoint = 0xFFFD;
    }
    buf.writeCharCode(codePoint);
    i += consume;
  }
  return buf.toString();
}
