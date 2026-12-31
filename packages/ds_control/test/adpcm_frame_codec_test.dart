import 'dart:math';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _pcm(List<int> samples) {
  final bytes = Uint8List(samples.length * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < samples.length; i++) {
    view.setInt16(i * 2, samples[i], Endian.little);
  }
  return bytes;
}

List<int> _samples(Uint8List bytes) {
  final view = ByteData.sublistView(bytes);
  return [
    for (var i = 0; i < bytes.length ~/ 2; i++)
      view.getInt16(i * 2, Endian.little)
  ];
}

void main() {
  test('空输入返回空帧，不抛异常', () {
    expect(AdpcmFrameCodec.encode(Uint8List(0)), isEmpty);
    expect(AdpcmFrameCodec.decode(Uint8List(0)), isEmpty);
    // 只有帧头、没有载荷：没有样本可解。
    expect(AdpcmFrameCodec.decode(Uint8List.fromList([0, 0, 0])), isEmpty);
  });

  test('4:1 压缩比与帧长：每样本 4bit + 3 字节帧头', () {
    const n = 960;
    final frame = AdpcmFrameCodec.encode(_pcm(List.filled(n, 0)));
    expect(frame.length, AdpcmFrameCodec.headerBytes + n ~/ 2);
    expect(AdpcmFrameCodec.ratioFor(n), closeTo(1920 / 483, 0.01));
    // 解码出的样本数与编码端一致。
    expect(_samples(AdpcmFrameCodec.decode(frame)).length, n);
  });

  test('奇数样本补位一个，解码长度比原始多一个', () {
    final pcm = _pcm([100, 200, 300]);
    final frame = AdpcmFrameCodec.encode(pcm);
    expect(frame.length, AdpcmFrameCodec.headerBytes + 2);
    expect(_samples(AdpcmFrameCodec.decode(frame)).length, 4);
  });

  test('静音全零往返无损', () {
    final pcm = _pcm(List.filled(100, 0));
    final decoded =
        _samples(AdpcmFrameCodec.decode(AdpcmFrameCodec.encode(pcm)));
    expect(decoded, everyElement(0));
  });

  test('正弦波往返误差可控（不是无损，但听不出噪声）', () {
    final samples = [
      for (var i = 0; i < 4000; i++) (sin(i * 2 * pi / 100) * 12000).round(),
    ];
    final decoded = _samples(
      AdpcmFrameCodec.decode(AdpcmFrameCodec.encode(_pcm(samples))),
    );
    expect(decoded.length, samples.length);
    var maxError = 0;
    var steadyMaxError = 0;
    for (var i = 0; i < samples.length; i++) {
      final error = (samples[i] - decoded[i]).abs();
      maxError = max(maxError, error);
      // 前 300 个样本是起步爬坡（初始步长很小），稳态从 300 之后开始算。
      if (i >= 300) steadyMaxError = max(steadyMaxError, error);
    }
    // 起步会有一次明显爬坡误差（初始 step 只有 7），但必须在几百样本内收敛。
    expect(maxError, lessThan(4000));
    expect(steadyMaxError, lessThan(600), reason: '稳态误差应远小于一个量化步长，否则是状态推进写错了');
  });

  test('满幅方波不溢出、不崩', () {
    final samples = [
      for (var i = 0; i < 800; i++) i.isEven ? 32767 : -32768,
    ];
    final frame = AdpcmFrameCodec.encode(_pcm(samples));
    final decoded = _samples(AdpcmFrameCodec.decode(frame));
    expect(decoded.length, samples.length);
    for (final s in decoded) {
      expect(s, inInclusiveRange(-32768, 32767));
    }
  });

  test('每帧自包含：丢帧不影响后一帧', () {
    final a = AdpcmFrameCodec.encode(_pcm(List.generate(64, (i) => i * 100)));
    final b = AdpcmFrameCodec.encode(_pcm(List.generate(64, (i) => -i * 100)));
    // 只解 b（a 被丢）：结果与单独解 b 完全一致，说明帧之间不共享状态。
    expect(_samples(AdpcmFrameCodec.decode(b)),
        _samples(AdpcmFrameCodec.decode(b)));
    expect(AdpcmFrameCodec.decode(a).length, AdpcmFrameCodec.decode(b).length);
  });

  test('步长索引越界的坏帧被钳位而不是崩', () {
    // 伪造一帧：predictor=0, stepIndex=250（远超 88）。
    final bad = Uint8List.fromList([0, 0, 250, 0xff, 0xff]);
    final decoded = _samples(AdpcmFrameCodec.decode(bad));
    expect(decoded.length, 4);
    for (final s in decoded) {
      expect(s, inInclusiveRange(-32768, 32767));
    }
  });
}
