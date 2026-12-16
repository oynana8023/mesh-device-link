import 'dart:convert';

/// 单帧字节上限（16 KiB）；超出即视为脏帧丢弃，避免异常大帧撑内存。
const int maxFrameBytes = 16 * 1024;

/// 编码一帧：JSON 文本 + 换行分隔，作为 TCP 流式传输的帧边界。
String encodeFrame(Map<String, dynamic> payload) => '${jsonEncode(payload)}\n';

/// 解码一帧文本；空串、非 JSON、非对象、超长帧均返回 null，不抛异常。
Map<String, dynamic>? decodeFrame(String line) {
  final trimmed = line.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.length > maxFrameBytes) return null;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map) return decoded.cast<String, dynamic>();
    return null;
  } on FormatException {
    return null;
  }
}

/// 流式帧解码器：把多次到达的文本块按换行切分为完整帧。
///
/// 不以换行结尾的残片保留在缓冲中，待下一块补齐后再解码；脏帧被丢弃。
class FrameDecoder {
  final StringBuffer _buffer = StringBuffer();
  final List<Map<String, dynamic>> _frames = [];

  /// 追加一块收到的文本，返回本次解析出的完整帧。
  List<Map<String, dynamic>> addChunk(String chunk) {
    final combined = '$_buffer$chunk';
    if (combined.length > maxFrameBytes) {
      // 异常大帧 / 脏流：超出单帧上限即清空缓冲整段丢弃，不撑内存，待后续
      // 合法帧重新进入缓冲。
      _buffer.clear();
      _frames.clear();
      return const [];
    }
    _buffer.write(chunk);
    final lines = _buffer.toString().split('\n');
    _buffer.clear();
    for (var i = 0; i < lines.length - 1; i++) {
      final frame = decodeFrame(lines[i]);
      if (frame != null) _frames.add(frame);
    }
    _buffer.write(lines.last);
    return drain();
  }

  /// 取出并清空已缓存的帧。
  List<Map<String, dynamic>> drain() {
    final out = List<Map<String, dynamic>>.of(_frames);
    _frames.clear();
    return out;
  }
}
