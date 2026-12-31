import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('默认计划与侧车默认一致', () {
    final governor = VideoQualityGovernor();
    expect(governor.plan, const VideoQualityPlan(jpegQuality: 60, maxFps: 10));
    expect(kDefaultVideoQuality.jpegQuality, 60);
    expect(kDefaultVideoQuality.maxFps, 10);
  });

  test('持续掉帧满确认次数才降档，且一次只走一步', () {
    final governor = VideoQualityGovernor();
    // 前两次坏样本：只是攒计数，不下发。
    expect(governor.observe(fps: 3, dropRate: 0.2), isNull);
    expect(governor.observe(fps: 3, dropRate: 0.2), isNull);
    final first = governor.observe(fps: 3, dropRate: 0.2);
    expect(first, const VideoQualityPlan(jpegQuality: 50, maxFps: 8));
    expect(governor.plan, first);

    // 继续坏：又是三次才再降。
    governor.observe(fps: 1, dropRate: 0.4);
    governor.observe(fps: 1, dropRate: 0.4);
    final second = governor.observe(fps: 1, dropRate: 0.4);
    expect(second, const VideoQualityPlan(jpegQuality: 40, maxFps: 6));
  });

  test('降到地板后不再下发（避免无意义的循环命令）', () {
    final governor = VideoQualityGovernor(
      jpegQuality: VideoQualityGovernor.minQuality + 10,
      maxFps: VideoQualityGovernor.minFps + 2,
      confirmations: 1,
    );
    expect(
      governor.observe(fps: 0, dropRate: 1),
      const VideoQualityPlan(jpegQuality: 30, maxFps: 6),
    );
    for (var i = 0; i < 10; i++) {
      expect(governor.observe(fps: 0, dropRate: 1), isNull);
    }
  });

  test('干净链路要攒到两倍确认次数才升档，且升得比降慢', () {
    final governor = VideoQualityGovernor(confirmations: 2);
    for (var i = 0; i < 3; i++) {
      expect(governor.observe(fps: 10, dropRate: 0), isNull);
    }
    final up = governor.observe(fps: 10, dropRate: 0);
    expect(up, const VideoQualityPlan(jpegQuality: 65, maxFps: 11));
  });

  test('中间地带清零计数，偶发抖动不会被攒成降档', () {
    final governor = VideoQualityGovernor(confirmations: 2);
    // 坏 → 中间 → 坏 → 中间：计数一直被清零，永远降不下来。
    expect(governor.observe(fps: 2, dropRate: 0.5), isNull);
    expect(governor.observe(fps: 9, dropRate: 0.02), isNull);
    expect(governor.observe(fps: 2, dropRate: 0.5), isNull);
    expect(governor.observe(fps: 9, dropRate: 0.02), isNull);
    expect(governor.plan, const VideoQualityPlan(jpegQuality: 60, maxFps: 10));
  });

  test('上限封顶：升到 80% / 15fps 后不再变', () {
    final governor = VideoQualityGovernor(
      jpegQuality: VideoQualityGovernor.maxQuality,
      maxFps: VideoQualityGovernor.maxFpsCeiling,
      confirmations: 1,
    );
    for (var i = 0; i < 6; i++) {
      expect(governor.observe(fps: 15, dropRate: 0), isNull);
    }
    expect(governor.plan.jpegQuality, VideoQualityGovernor.maxQuality);
    expect(governor.plan.maxFps, VideoQualityGovernor.maxFpsCeiling);
  });

  test('reset 回到指定计划并清空计数', () {
    final governor = VideoQualityGovernor(confirmations: 1);
    governor.observe(fps: 1, dropRate: 1);
    expect(governor.plan,
        isNot(const VideoQualityPlan(jpegQuality: 60, maxFps: 10)));
    governor.reset();
    expect(governor.plan.jpegQuality, 50);
    // 计数已清零：再喂一次坏样本才降档。
    expect(governor.observe(fps: 1, dropRate: 1), isNotNull);
  });

  test('label 人话可读', () {
    expect(
      const VideoQualityPlan(jpegQuality: 55, maxFps: 9).label,
      'JPEG 55% · 9fps',
    );
  });
}
