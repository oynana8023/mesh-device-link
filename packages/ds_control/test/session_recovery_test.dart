import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('默认策略：首次重试等 base 延时', () {
    const policy = RecoveryPolicy();
    expect(policy.delayForAttempt(1), 800);
  });

  test('退避按倍数增长：第 2/3 次翻倍', () {
    const policy = RecoveryPolicy(baseDelayMs: 800, backoffFactor: 2);
    expect(policy.delayForAttempt(2), 1600);
    expect(policy.delayForAttempt(3), 3200);
  });

  test('退避有上限，不会跑成几分钟', () {
    const policy = RecoveryPolicy(baseDelayMs: 1000, maxDelayMs: 3000);
    expect(policy.delayForAttempt(5), 3000);
    expect(policy.delayForAttempt(99), 3000);
  });

  test('attempt 传 0 或负数按第一次算', () {
    const policy = RecoveryPolicy(baseDelayMs: 500);
    expect(policy.delayForAttempt(0), 500);
    expect(policy.delayForAttempt(-3), 500);
  });

  test('倍数 1 表示恒定间隔', () {
    const policy =
        RecoveryPolicy(baseDelayMs: 700, backoffFactor: 1, maxDelayMs: 99999);
    expect(policy.delayForAttempt(1), 700);
    expect(policy.delayForAttempt(4), 700);
  });

  test('失败次数到上限就放弃', () {
    const policy = RecoveryPolicy(maxAttempts: 3);
    expect(policy.shouldGiveUp(2), isFalse);
    expect(policy.shouldGiveUp(3), isTrue);
    expect(policy.shouldGiveUp(4), isTrue);
  });

  test('计划：未到上限时给出下一次序号与延时', () {
    const policy = RecoveryPolicy(maxAttempts: 3, baseDelayMs: 500);
    final d1 = planRecovery(policy, 0);
    expect(d1.giveUp, isFalse);
    expect(d1.nextAttempt, 1);
    expect(d1.delayMs, 500);

    final d2 = planRecovery(policy, 1);
    expect(d2.nextAttempt, 2);
    expect(d2.delayMs, 1000);
  });

  test('计划：到上限时放弃且不给延时', () {
    const policy = RecoveryPolicy(maxAttempts: 2);
    final d = planRecovery(policy, 2);
    expect(d.giveUp, isTrue);
    expect(d.delayMs, isNull);
    expect(d.nextAttempt, isNull);
  });

  test('计划：负数失败次数按 0 处理，不会卡住恢复', () {
    const policy = RecoveryPolicy(maxAttempts: 2, baseDelayMs: 300);
    final d = planRecovery(policy, -5);
    expect(d.giveUp, isFalse);
    expect(d.nextAttempt, 1);
    expect(d.delayMs, 300);
  });
}
