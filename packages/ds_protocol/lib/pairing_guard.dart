/// 配对失败锁定守卫：连续失败达到阈值后锁定一段时间，防止暴力猜解配对码。
///
/// 纯本地状态，时钟可注入便于测试；不持久化——重启后计数清空，锁定窗口
/// 由会话内有效。真实凭据加密与防抽取由原生 Keystore / DPAPI 后端承接。
class PairingGuard {
  /// 最大允许连续失败次数，达到后锁定。
  final int maxAttempts;

  /// 锁定时长；超时后允许再次尝试。
  final Duration lockout;

  /// 当前累计连续失败次数。
  int _failures = 0;

  /// 锁定截止时间（Unix 毫秒）；未锁定为 null。
  int? _lockedUntil;

  /// 时钟出口，默认取系统时钟；测试可注入固定时间。
  final int Function() _now;

  PairingGuard({
    int maxAttempts = 5,
    Duration lockout = const Duration(minutes: 2),
    int Function()? now,
  })  : maxAttempts = maxAttempts < 1 ? 1 : maxAttempts,
        lockout = lockout.isNegative ? Duration.zero : lockout,
        _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  int get failures => _failures;

  /// 当前是否处于锁定窗口。
  bool get isLocked {
    final until = _lockedUntil;
    return until != null && _now() < until;
  }

  /// 剩余锁定时长；未锁定为 null。
  Duration? get remainingLockout {
    final until = _lockedUntil;
    if (until == null) return null;
    final left = until - _now();
    return left > 0 ? Duration(milliseconds: left) : null;
  }

  /// 当前是否还能发起配对尝试。
  bool get canAttempt => !isLocked;

  /// 记录一次成功：清空计数与锁定。
  void recordSuccess() {
    _failures = 0;
    _lockedUntil = null;
  }

  /// 记录一次失败；达到阈值进入锁定。
  void recordFailure() {
    _failures += 1;
    if (_failures >= maxAttempts) {
      lock();
    }
  }

  /// 主动锁定到 [lockout] 时长后。
  void lock() {
    _lockedUntil = _now() + lockout.inMilliseconds;
  }

  /// 提前解除锁定并清空计数。
  void reset() {
    _failures = 0;
    _lockedUntil = null;
  }
}
