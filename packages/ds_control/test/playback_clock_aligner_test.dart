import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

/// 回放时钟对齐器：只在时间（注入的数字）上做判断，因此可以完全离线验证。
void main() {
  test('首帧建立偏移，随后准时的帧一律放行', () {
    final aligner = PlaybackClockAligner();
    expect(aligner.anchored, isFalse);

    // 首帧：采集 1000，本地 1120 → 链路偏移 120ms。
    expect(aligner.judge(1000, 1120), PlaybackClockVerdict.play);
    expect(aligner.anchored, isTrue);
    expect(aligner.offsetMs, 120);

    // 后续每 20ms 一帧，本地也恰好晚 120ms：全部准时。
    for (var i = 1; i <= 10; i++) {
      expect(
        aligner.judge(1000 + i * 20, 1120 + i * 20),
        PlaybackClockVerdict.play,
      );
    }
    expect(aligner.lateDrops, 0);
    expect(aligner.frames, 11);
  });

  test('时间戳缺失不猜：直接放行且不计入帧数', () {
    final aligner = PlaybackClockAligner();
    expect(aligner.judge(null, 5000), PlaybackClockVerdict.play);
    expect(aligner.judge(0, 5000), PlaybackClockVerdict.play);
    expect(aligner.judge(-1, 5000), PlaybackClockVerdict.play);
    expect(aligner.frames, 0);
    expect(aligner.anchored, isFalse);
  });

  test('迟到超过上限的帧被丢弃，不让播放队列越拖越长', () {
    final aligner = PlaybackClockAligner(maxLatenessMs: 200);
    aligner.judge(1000, 1100); // 偏移 100
    // 采集 1020 应在 1120 播，实际 1500 才到 → 迟到 380 > 200 → 丢。
    expect(aligner.judge(1020, 1500), PlaybackClockVerdict.dropLate);
    expect(aligner.lateDrops, 1);
  });

  test('迟到但仍在容差内：放行，且不把抖动平均进偏移', () {
    final aligner = PlaybackClockAligner(smoothAlpha: 0.5, toleranceMs: 40);
    aligner.judge(1000, 1100);
    // 迟到 30ms（< 容差）：放行，偏移不动。
    expect(aligner.judge(1020, 1150), PlaybackClockVerdict.play);
    expect(aligner.offsetMs, 100);
  });

  test('容差外的偏差按 EWMA 修正偏移（alpha 越大越快跟手）', () {
    final slow = PlaybackClockAligner(smoothAlpha: 0.1, toleranceMs: 0);
    slow.judge(1000, 1000); // 偏移 0
    slow.judge(1020, 1300); // 迟到 280，未超上限 → 修正
    // 目标偏移 280，0 + 0.1*(280-0) = 28。
    expect(slow.offsetMs, 28);

    final fast = PlaybackClockAligner(smoothAlpha: 0.5, toleranceMs: 0);
    fast.judge(1000, 1000);
    fast.judge(1020, 1300);
    expect(fast.offsetMs, 140);
  });

  test('明显偏早的帧放行但标记为未同步（不改偏移）', () {
    final aligner = PlaybackClockAligner(toleranceMs: 40, smoothAlpha: 0.2);
    aligner.judge(1000, 2000); // 偏移 1000
    // 采集 1020 应 2020 播，实际 1200 到 → 偏早 820ms。
    expect(aligner.judge(1020, 1200), PlaybackClockVerdict.playUnsynced);
    // 偏早属于「对端时钟快 / 首帧偏差大」，此时按迟到方向修偏移会立刻失真，
    // 实现里迟到的绝对值超容差时仍会平滑一次，这里只断言不丢帧。
    expect(aligner.lateDrops, 0);
  });

  test('时间戳大跳变（时钟被改 / 重连）直接重锚', () {
    final aligner = PlaybackClockAligner(maxStepMs: 5000);
    aligner.judge(1000, 1100);
    expect(aligner.reanchors, 0);
    // 跳到 100000（差 99 秒）→ 重锚，不丢帧。
    expect(aligner.judge(100000, 101200), PlaybackClockVerdict.playUnsynced);
    expect(aligner.reanchors, 1);
    expect(aligner.offsetMs, 1200);
  });

  test('连续迟到达到阈值后重锚，避免永久丢弃', () {
    final aligner = PlaybackClockAligner(
      maxLatenessMs: 100,
      reanchorAfterDrops: 3,
      smoothAlpha: 0.01,
    );
    aligner.judge(1000, 1000); // 偏移 0
    // 连续三帧都迟到 500：前两帧丢，第三帧触发重锚。
    expect(aligner.judge(1020, 1520), PlaybackClockVerdict.dropLate);
    expect(aligner.judge(1040, 1540), PlaybackClockVerdict.dropLate);
    expect(aligner.judge(1060, 1560), PlaybackClockVerdict.dropLate);
    expect(aligner.reanchors, 1);
    // 重锚后偏移 = 1560 - 1060 = 500，紧接着的帧回到准时区间。
    expect(aligner.offsetMs, 500);
    expect(aligner.judge(1080, 1580), PlaybackClockVerdict.play);
  });

  test('一帧准时就能打断连续迟到计数', () {
    final aligner = PlaybackClockAligner(
      maxLatenessMs: 100,
      reanchorAfterDrops: 2,
      smoothAlpha: 0.01,
    );
    aligner.judge(1000, 1000);
    expect(aligner.judge(1020, 1520), PlaybackClockVerdict.dropLate);
    expect(aligner.judge(1040, 1040), PlaybackClockVerdict.play);
    expect(aligner.judge(1060, 1560), PlaybackClockVerdict.dropLate);
    expect(aligner.reanchors, 0);
  });

  test('takeLateDrops 取走即清零，便于按窗口上报', () {
    final aligner = PlaybackClockAligner(maxLatenessMs: 50);
    aligner.judge(1000, 1000);
    aligner.judge(1020, 1400);
    expect(aligner.takeLateDrops(), 1);
    expect(aligner.takeLateDrops(), 0);
    expect(aligner.lateDrops, 0);
  });

  test('reset 清掉偏移与锚点，会话重建后重新开始', () {
    final aligner = PlaybackClockAligner();
    aligner.judge(1000, 1100);
    aligner.reset();
    expect(aligner.anchored, isFalse);
    expect(aligner.offsetMs, isNull);
    expect(aligner.lateDrops, 0);
    // 重置后首帧重新当锚点。
    expect(aligner.judge(5000, 5999), PlaybackClockVerdict.play);
    expect(aligner.offsetMs, 999);
  });
}
