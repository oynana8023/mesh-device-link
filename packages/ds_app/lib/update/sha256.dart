import 'dart:convert';
import 'dart:typed_data';

/// 纯 Dart 的 SHA-256。
///
/// 为什么不引 `crypto` 包：自动更新要对下载下来的安装包做完整性校验，这一步
/// 是安全链路上的一环；多一个第三方依赖就多一份「哪天它改了实现」的风险，
/// 而 SHA-256 本身只有一百多行，自己写能逐字节对照公开测试向量。
///
/// 用法两种：一次性 [sha256Hex]，或者边下边喂 [add] 的增量式（大文件不必
/// 整个读进内存）。
class Sha256 {
  Sha256();

  static const List<int> _k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  final List<int> _h = <int>[
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];

  final List<int> _pending = <int>[];
  final Uint32List _w = Uint32List(64);

  int _totalBytes = 0;
  Uint8List? _digestCache;

  /// 喂一段数据（可以是任意长度，内部自己攒块）。
  void add(List<int> data) {
    if (data.isEmpty) return;
    if (_digestCache != null) {
      throw StateError('digest 之后不能再 add，请新建一个 Sha256');
    }
    _totalBytes += data.length;
    var offset = 0;
    if (_pending.isNotEmpty) {
      final need = 64 - _pending.length;
      final take = need < data.length ? need : data.length;
      _pending.addAll(data.sublist(0, take));
      offset = take;
      if (_pending.length == 64) {
        _compress(_pending, 0);
        _pending.clear();
      }
    }
    while (offset + 64 <= data.length) {
      _compress(data, offset);
      offset += 64;
    }
    if (offset < data.length) _pending.addAll(data.sublist(offset));
  }

  /// 收尾并返回 32 字节摘要；同一个实例只允许调一次。
  Uint8List digest() {
    final cached = _digestCache;
    if (cached != null) return cached;

    final bitLength = _totalBytes * 8;
    final tail = <int>[..._pending, 0x80];
    while (tail.length % 64 != 56) {
      tail.add(0);
    }
    // 8 字节大端长度；Dart int 是 64 位，高位仍要显式切。
    for (var shift = 56; shift >= 0; shift -= 8) {
      tail.add((bitLength >> shift) & 0xff);
    }
    for (var i = 0; i < tail.length; i += 64) {
      _compress(tail, i);
    }

    final out = Uint8List(32);
    for (var i = 0; i < 8; i++) {
      final word = _h[i];
      out[i * 4] = (word >> 24) & 0xff;
      out[i * 4 + 1] = (word >> 16) & 0xff;
      out[i * 4 + 2] = (word >> 8) & 0xff;
      out[i * 4 + 3] = word & 0xff;
    }
    _digestCache = out;
    return out;
  }

  /// 十六进制小写摘要，方便直接和 GitHub release 的 digest 比较。
  String digestHex() {
    final bytes = digest();
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;

  void _compress(List<int> block, int start) {
    final w = _w;
    for (var i = 0; i < 16; i++) {
      final b = start + i * 4;
      w[i] = ((block[b] << 24) |
              (block[b + 1] << 16) |
              (block[b + 2] << 8) |
              block[b + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }

    var a = _h[0];
    var b = _h[1];
    var c = _h[2];
    var d = _h[3];
    var e = _h[4];
    var f = _h[5];
    var g = _h[6];
    var h = _h[7];

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (h + s1 + ch + _k[i] + w[i]) & 0xffffffff;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }

    _h[0] = (_h[0] + a) & 0xffffffff;
    _h[1] = (_h[1] + b) & 0xffffffff;
    _h[2] = (_h[2] + c) & 0xffffffff;
    _h[3] = (_h[3] + d) & 0xffffffff;
    _h[4] = (_h[4] + e) & 0xffffffff;
    _h[5] = (_h[5] + f) & 0xffffffff;
    _h[6] = (_h[6] + g) & 0xffffffff;
    _h[7] = (_h[7] + h) & 0xffffffff;
  }
}

/// 一次性算完的便捷入口。
String sha256Hex(List<int> data) {
  final hasher = Sha256();
  hasher.add(data);
  return hasher.digestHex();
}

/// UTF-8 文本摘要，测试向量用得多。
String sha256OfText(String text) => sha256Hex(utf8.encode(text));
