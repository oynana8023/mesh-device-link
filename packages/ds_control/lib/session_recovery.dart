/// 断链恢复策略：纯算术，不含定时器与网络。
///
/// 起因：链路在线态翻转时，仓库只把外设会话标成「重连中 / 恢复」，
/// 但**从不真的重新下发 `peripheralStart`**——对端侧车可能已经把采集停了，
/// 本地却写回 active，卡片一片绿，实际没有声音没有画面。
/// 这里给出「隔多久重试 / 什么时候该死心」的判定，重发与计数的接线在仓库层。
library;

/// 恢复节奏参数。
class RecoveryPolicy {
  /// 最多尝试次数（含首次重发）；达到即放弃并落 error。
  final int maxAttempts;

  /// 首次重试延时（毫秒）。
  final int baseDelayMs;

  /// 退避倍数：第 n 次延时不小于 base * factor^(n-1)。
  final double backoffFactor;

  /// 单次延时上限（毫秒），防止退避跑成几分钟。
  final int maxDelayMs;

  const RecoveryPolicy({
    this.maxAttempts = 4,
    this.baseDelayMs = 800,
    this.backoffFactor = 2,
    this.maxDelayMs = 8000,
  });

  /// 第 [attempt] 次重试前应等待的毫秒数（[attempt] 从 1 起算）。
  int delayForAttempt(int attempt) {
    final n = attempt < 1 ? 1 : attempt;
    final raw = baseDelayMs * _pow(backoffFactor, n - 1);
    final capped = raw > maxDelayMs ? maxDelayMs.toDouble() : raw;
    return capped < 0 ? 0 : capped.round();
  }

  /// 已经失败 [failures] 次时是否应当放弃。
  ///
  /// 语义是「这一轮最多真正重发 maxAttempts 次」：失败次数达到上限即放弃。
  bool shouldGiveUp(int failures) => failures >= maxAttempts;
}

double _pow(double base, int exponent) {
  var result = 1.0;
  for (var i = 0; i < exponent; i++) {
    result *= base;
  }
  return result;
}

/// 一次恢复判定的结果。
class RecoveryDecision {
  /// 应该等多久再重发；放弃时为 null。
  final int? delayMs;

  /// 本轮放弃（不再自动重试）。
  final bool giveUp;

  /// 本次重发的序号（从 1 起算）；放弃时为 null。
  final int? nextAttempt;

  const RecoveryDecision.giveUp()
      : delayMs = null,
        giveUp = true,
        nextAttempt = null;

  const RecoveryDecision.retry({
    required this.delayMs,
    required this.nextAttempt,
  }) : giveUp = false;
}

/// 按策略与已失败次数给出下一步：继续等 [RecoveryDecision.delayMs] 重发，或放弃。
RecoveryDecision planRecovery(RecoveryPolicy policy, int failures) {
  final done = failures < 0 ? 0 : failures;
  if (policy.shouldGiveUp(done)) return const RecoveryDecision.giveUp();
  final next = done + 1;
  return RecoveryDecision.retry(
    delayMs: policy.delayForAttempt(next),
    nextAttempt: next,
  );
}
