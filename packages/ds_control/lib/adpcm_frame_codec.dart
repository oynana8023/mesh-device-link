import 'dart:typed_data';

/// IMA-ADPCM（DVI4 同源算法）帧编解码：4:1 有损压缩，纯 Dart，无原生依赖。
///
/// 为什么是它而不是 Opus：
/// - Opus 需要 libopus 的原生绑定；云端环境拿不到、也不能交叉编译验证，写了也只是
///   一段没跑过的死代码。
/// - ADPCM 是纯算术：每个 16bit 样本压成 4bit，码率从约 1.4Mbps 降到约 350kbps，
///   弱网下这是「能不能出声」的差别。CPU 开销可以忽略，两端同构（都在 Dart 里跑，
///   不依赖平台），也不改变原生采集 / 回放的接口。
///
/// 帧格式（每帧自包含，丢帧不会连累后续帧）：
/// ```
/// [0..1] int16 LE  初始预测值 predictor
/// [2]    uint8     初始步长索引 stepIndex（0..88）
/// [3..]  4bit 半字节序列，先高后低；样本数为奇数时补一个重复样本凑整
/// ```
/// 因此解码出的样本数恒为 `(长度 - 3) * 2`，不需要额外传样本计数。
class AdpcmFrameCodec {
  /// 帧头字节数（predictor 2 + stepIndex 1）。
  static const int headerBytes = 3;

  /// 步长表索引上限（88 = 32767，再大就会溢出）。
  static const int maxStepIndex = 88;

  static const List<int> _indexTable = [
    -1,
    -1,
    -1,
    -1,
    2,
    4,
    6,
    8,
    -1,
    -1,
    -1,
    -1,
    2,
    4,
    6,
    8,
  ];

  static const List<int> _stepTable = [
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    16,
    17,
    19,
    21,
    23,
    25,
    28,
    31,
    34,
    37,
    41,
    45,
    50,
    55,
    60,
    66,
    73,
    80,
    88,
    97,
    107,
    118,
    130,
    143,
    157,
    173,
    190,
    209,
    230,
    253,
    279,
    307,
    337,
    371,
    408,
    449,
    494,
    544,
    598,
    658,
    724,
    796,
    876,
    963,
    1060,
    1166,
    1282,
    1411,
    1552,
    1707,
    1878,
    2066,
    2272,
    2499,
    2749,
    3024,
    3327,
    3660,
    4026,
    4428,
    4871,
    5358,
    5894,
    6484,
    7132,
    7845,
    8630,
    9493,
    10442,
    11487,
    12635,
    13899,
    15289,
    16818,
    18500,
    20350,
    22385,
    24623,
    27086,
    29794,
    32767,
  ];

  /// 压缩一帧 PCM16LE。输入为空返回空；样本数为奇数时最后一个样本重复一次。
  static Uint8List encode(Uint8List pcm16le) {
    final samples = pcm16le.length ~/ 2;
    if (samples == 0) return Uint8List(0);
    final view = ByteData.sublistView(pcm16le);
    final padded = samples.isOdd ? samples + 1 : samples;

    final out = Uint8List(headerBytes + (padded + 1) ~/ 2);
    var predictor = view.getInt16(0, Endian.little);
    var stepIndex = 0;
    out[0] = predictor & 0xff;
    out[1] = (predictor >> 8) & 0xff;
    out[2] = stepIndex & 0xff;

    var outPos = headerBytes;
    var highNibble = true;
    var code = 0;
    for (var i = 0; i < padded; i++) {
      // 奇数补位：重复最后一个样本，解码端听起来是「多一个采样」而非断裂。
      final sample =
          i < samples ? view.getInt16(i * 2, Endian.little) : predictor;
      final step = _encodeSample(sample, predictor, stepIndex);
      final nibble = step.$1;
      predictor = step.$2.predictor;
      stepIndex = step.$2.stepIndex;
      if (highNibble) {
        code = nibble << 4;
        out[outPos] = code;
        highNibble = false;
      } else {
        out[outPos] = code | nibble;
        outPos++;
        highNibble = true;
      }
    }
    // padded 恒为偶数，循环结束时一定写满整字节，不需要收尾。
    return out;
  }

  /// 解压一帧；长度不足帧头或为空时返回空。
  static Uint8List decode(Uint8List encoded) {
    if (encoded.length <= headerBytes) return Uint8List(0);
    var predictor = encoded[0] | (encoded[1] << 8);
    if (predictor >= 0x8000) predictor -= 0x10000; // int16 符号还原
    var stepIndex = encoded[2].clamp(0, maxStepIndex);
    final samples = (encoded.length - headerBytes) * 2;

    final out = Uint8List(samples * 2);
    final view = ByteData.sublistView(out);
    var outIndex = 0;
    for (var i = headerBytes; i < encoded.length; i++) {
      for (final nibble in [(encoded[i] >> 4) & 0xf, encoded[i] & 0xf]) {
        final next = _decodeNibble(nibble, predictor, stepIndex);
        predictor = next.$1;
        stepIndex = next.$2;
        view.setInt16(outIndex, predictor, Endian.little);
        outIndex += 2;
      }
    }
    return out;
  }

  /// 压缩比：4:1（每样本 4bit + 3 字节帧头）。
  static double ratioFor(int sampleCount) {
    if (sampleCount <= 0) return 1;
    final encoded = headerBytes + (sampleCount + 1) ~/ 2;
    return (sampleCount * 2) / encoded;
  }

  /// 单样本编码：返回 (4bit 码字, 编码后状态)。
  static (int, ({int predictor, int stepIndex})) _encodeSample(
    int sample,
    int predictor,
    int stepIndex,
  ) {
    final step = _stepTable[stepIndex];
    var diff = sample - predictor;
    var code = 0;
    if (diff < 0) {
      code = 8;
      diff = -diff;
    }
    var temp = step;
    if (diff >= temp) {
      code |= 4;
      diff -= temp;
    }
    temp >>= 1;
    if (diff >= temp) {
      code |= 2;
      diff -= temp;
    }
    temp >>= 1;
    if (diff >= temp) code |= 1;

    // 关键：编码器必须用与解码器完全相同的状态推进，否则误差会累积发散。
    final decoded = _decodeNibble(code, predictor, stepIndex);
    return (code, (predictor: decoded.$1, stepIndex: decoded.$2));
  }

  /// 单样本解码：返回 (重建样本, 新状态)。
  static (int, int) _decodeNibble(int code, int predictor, int stepIndex) {
    final step = _stepTable[stepIndex];
    var diff = step >> 3;
    if ((code & 1) != 0) diff += step >> 2;
    if ((code & 2) != 0) diff += step >> 1;
    if ((code & 4) != 0) diff += step;
    if ((code & 8) != 0) {
      predictor -= diff;
    } else {
      predictor += diff;
    }
    if (predictor > 32767) predictor = 32767;
    if (predictor < -32768) predictor = -32768;
    var next = stepIndex + _indexTable[code & 0xf];
    if (next < 0) next = 0;
    if (next > maxStepIndex) next = maxStepIndex;
    return (predictor, next);
  }
}
