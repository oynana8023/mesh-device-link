import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// 文件传输专用 TCP 链路：4 字节大端长度前缀 + 原始分片帧。
///
/// 为什么不复用音视频信封（`BinaryStreamChannel`）：信封带编解码枚举与序号语义，
/// 文件分片自带 `offset` / `totalSize` / `crc32`，再套一层序号只会互相打架。
/// 这里只做「一条可靠字节流上的定长切分」，分片语义全部留给
/// `file_chunk_codec.dart`，两端校验逻辑与信令通道那条路完全一致。
///
/// 为什么要有上限：对端是不可信输入，若不设上限，一个伪造的 2 GiB 长度前缀
/// 就能让本机把内存吃干净。
class FileTcpLink {
  FileTcpLink._(this._socket, {this.maxFrameBytes = 4 * 1024 * 1024}) {
    _socket.listen(_onData,
        onError: _fail, onDone: _onDone, cancelOnError: false);
  }

  /// 客户端模式：主动连到对端文件端口。
  static Future<FileTcpLink> connect({
    required String host,
    required int port,
    Duration timeout = const Duration(seconds: 3),
    int maxFrameBytes = 4 * 1024 * 1024,
  }) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    return FileTcpLink._(socket, maxFrameBytes: maxFrameBytes);
  }

  /// 服务端模式：接管一条已被 accept 的 socket。
  static FileTcpLink fromSocket(Socket socket,
          {int maxFrameBytes = 4 * 1024 * 1024}) =>
      FileTcpLink._(socket, maxFrameBytes: maxFrameBytes);

  /// 单帧长度上限；超出即视为协议错误并关闭链路。
  final int maxFrameBytes;

  final Socket _socket;
  final _incoming = StreamController<Uint8List>.broadcast();
  final _builder = BytesBuilder(copy: false);
  bool _closed = false;
  Object? _error;

  /// 收到的完整帧（已剥掉长度前缀）。
  Stream<Uint8List> get frames => _incoming.stream;

  /// 对端地址（诊断用）。
  String get remoteAddress =>
      '${_socket.remoteAddress.address}:${_socket.remotePort}';

  bool get isClosed => _closed;

  /// 链路错误（对端断开、帧长度越界等）；正常关闭为 null。
  Object? get error => _error;

  /// 发一帧：写 4 字节大端长度，再写帧体。
  Future<void> sendFrame(Uint8List frame) async {
    if (_closed) throw StateError('链路已关闭');
    if (frame.isEmpty) throw ArgumentError('空帧不发送');
    if (frame.length > maxFrameBytes) {
      throw StateError('帧过大：${frame.length} > $maxFrameBytes');
    }
    final header = Uint8List(4);
    ByteData.view(header.buffer).setUint32(0, frame.length, Endian.big);
    _socket.add(header);
    _socket.add(frame);
    await _socket.flush();
  }

  void _onData(Uint8List chunk) {
    _builder.add(chunk);
    // 逐帧剥离：4 字节长度 + 帧体。半包留在 buffer 里等下一次数据。
    while (true) {
      final bytes = _builder.toBytes();
      if (bytes.length < 4) {
        _rebuild(bytes);
        return;
      }
      final length = ByteData.view(bytes.buffer, bytes.offsetInBytes, 4)
          .getUint32(0, Endian.big);
      if (length == 0 || length > maxFrameBytes) {
        _fail(StateError('非法帧长度：$length'));
        return;
      }
      if (bytes.length < 4 + length) {
        _rebuild(bytes);
        return;
      }
      final frame = Uint8List.sublistView(bytes, 4, 4 + length);
      final rest = Uint8List.sublistView(bytes, 4 + length);
      _rebuild(Uint8List.fromList(rest));
      if (!_incoming.isClosed) _incoming.add(Uint8List.fromList(frame));
    }
  }

  void _rebuild(Uint8List rest) {
    _builder.clear();
    if (rest.isNotEmpty) _builder.add(rest);
  }

  void _fail(Object error) {
    _error = error;
    if (!_incoming.isClosed) _incoming.addError(error);
    _closeQuietly();
  }

  void _onDone() {
    // 半帧残留视为截断：报错而不是静默丢弃。
    if (_builder.length > 0) _error ??= StateError('链路在对端中途关闭');
    _closeQuietly();
  }

  void _closeQuietly() {
    if (_closed) return;
    _closed = true;
    _socket.destroy();
    _incoming.close();
  }

  /// 立刻断开，不刷缓冲：用于「用户取消」这种不需要保证末尾分片的场景。
  ///
  /// 阻塞中的 [sendFrame] 会立刻抛错，调用方据此收尾；重复调用无害。
  void abort() => _closeQuietly();

  /// 关闭链路：先把缓冲刷给对端再断开，避免末尾分片丢在发送缓冲里。
  Future<void> close() async {
    if (_closed) return;
    try {
      await _socket.flush();
    } catch (_) {
      // 对端已断开时 flush 可能失败，这里不掩盖真实状态，直接收尾。
    }
    _closeQuietly();
  }
}
