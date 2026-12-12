import 'dart:async';
import 'dart:typed_data';

import 'package:ds_protocol/ds_protocol.dart';

import 'audio_stream_codec.dart';
import 'peripheral_stream.dart';

/// 基于二进制帧的真实码流通道。
///
/// 与 JSON 信令通道分离：出站把原生采集 / 编码得到的音频块加帧头写出；
/// 入站按二进制帧拆包后把载荷流出，交给对端原生解码回放。底层字节源与
/// 写出口可注入（测试桩）；真机装配时接 `Socket` 的数据流与 sink。
///
/// 本类只负责成帧 / 拆帧 / 转发，不做音频采集、编码、解码与播放——这些
/// 由平台侧车承接，通道层不伪造可运行媒体管线。
class BinaryStreamChannel implements StreamChannel {
  BinaryStreamChannel({
    this.codec = AudioEncoding.pcm16,
    Stream<List<int>>? inbound,
    this.writer,
  }) : _inboundSource = inbound;

  /// 出站载荷的编码格式；与原生采集 / 编码器约定一致。
  final AudioEncoding codec;

  /// 二进制写出口；真机为 socket sink，未注入时出站静默丢弃。
  final void Function(Uint8List bytes)? writer;

  final Stream<List<int>>? _inboundSource;
  StreamSubscription<List<int>>? _sub;
  final StreamController<Uint8List> _inbound =
      StreamController<Uint8List>.broadcast();
  final AudioFrameDecoder _decoder = AudioFrameDecoder();
  int _seq = 0;
  bool _open = false;

  @override
  bool get isOpen => _open;

  @override
  Stream<Uint8List> get inbound => _inbound.stream;

  @override
  Future<void> open() async {
    if (_open) return;
    _open = true;
    final source = _inboundSource;
    if (source == null) return;
    _sub = source.listen(
      (chunk) {
        for (final frame in _decoder.addChunk(chunk)) {
          if (!_inbound.isClosed) _inbound.add(frame.payload);
        }
      },
      onError: (Object e) {
        if (!_inbound.isClosed) _inbound.addError(e);
      },
    );
  }

  @override
  Future<void> send(Uint8List frame) async {
    if (!_open || writer == null || frame.isEmpty) return;
    final bytes = encodeAudioFrame(
      seq: _seq++,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
      codec: codec,
      payload: frame,
    );
    writer!(bytes);
  }

  @override
  Future<void> close() async {
    _open = false;
    await _sub?.cancel();
    if (!_inbound.isClosed) await _inbound.close();
  }
}
