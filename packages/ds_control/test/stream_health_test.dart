import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('会话未激活：不判定，返回 null', () {
    expect(
      evaluateStreamHealth(
          active: false, lastFrameAgeMs: null, sinceActiveMs: 0),
      isNull,
    );
    expect(
      evaluateStreamHealth(
          active: false, lastFrameAgeMs: 12000, sinceActiveMs: 60000),
      isNull,
    );
  });

  test('刚激活、还没首帧：宽限期内算「等首帧」', () {
    final health = evaluateStreamHealth(
        active: true, lastFrameAgeMs: null, sinceActiveMs: 800);
    expect(health!.state, StreamHealthState.waitingFirstFrame);
    expect(health.silentMs, 800);
    expect(health.needsAttention, isFalse);
  });

  test('一直没首帧、超过宽限期：转沉默，时长按激活时长算', () {
    final health = evaluateStreamHealth(
        active: true, lastFrameAgeMs: null, sinceActiveMs: 9500);
    expect(health!.state, StreamHealthState.silent);
    expect(health.silentMs, 9500);
    expect(health.needsAttention, isTrue);
  });

  test('有帧在流：正常', () {
    final health = evaluateStreamHealth(
        active: true, lastFrameAgeMs: 60, sinceActiveMs: 60000);
    expect(health!.state, StreamHealthState.flowing);
    expect(health.silentMs, 60);
  });

  test('曾有帧但超过阈值没来：判沉默，且时长取「距上一帧」', () {
    final health = evaluateStreamHealth(
        active: true, lastFrameAgeMs: 6000, sinceActiveMs: 60000);
    expect(health!.state, StreamHealthState.silent);
    expect(health.silentMs, 6000);
  });

  test('阈值边界：正好等于阈值仍算流动，超过才沉默', () {
    final at = evaluateStreamHealth(
        active: true,
        lastFrameAgeMs: streamSilenceThresholdMs,
        sinceActiveMs: 9000);
    expect(at!.state, StreamHealthState.flowing);
    final over = evaluateStreamHealth(
        active: true,
        lastFrameAgeMs: streamSilenceThresholdMs + 1,
        sinceActiveMs: 9000);
    expect(over!.state, StreamHealthState.silent);
  });

  test('负值一律按 0 处理（时钟异常不产出负时长）', () {
    final health = evaluateStreamHealth(
        active: true, lastFrameAgeMs: -50, sinceActiveMs: -800);
    expect(health!.state, StreamHealthState.flowing);
    expect(health.silentMs, 0);
  });

  test('可自定义阈值：宽限期与沉默阈值都能按角色调', () {
    final health = evaluateStreamHealth(
      active: true,
      lastFrameAgeMs: null,
      sinceActiveMs: 1200,
      firstFrameGraceMs: 1000,
    );
    expect(health!.state, StreamHealthState.silent);
  });
}
