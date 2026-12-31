/// 音频重排等待时长的自适应调节。
///
/// 固定等待（旧实现 240ms）在两种网络下都不合适：
/// - 局域网抖动很小，240ms 纯属白等，说话先听到「慢半拍」；
/// - 4G / 弱 Wi-Fi 抖动大，240ms 又不够，缺口频繁超时被放弃 → 破音。
///
/// 思路是看「缺口超时率」：一段窗口内经常被迫放弃缺口，说明等得太短，加一档；
/// 一直不需要放弃、也没出现乱序，说明可以再紧凑一档。调节是纯逻辑、无定时器，
/// 时间与事件都由调用方注入，便于离线单测。

/// 音频重排等待时长调节器。
class AudioGateTuner {
  AudioGateTuner({
    this.minWaitMs = 60,
    this.maxWaitMs = 600,
    this.stepMs = 60,
    this.window = 16,
    this.giveUpRatioToRaise = 0.2,
    this.cleanWindowsToLower = 2,
  })  : _waitMs = 240,
        assert(minWaitMs > 0),
        assert(maxWaitMs >= minWaitMs),
        assert(stepMs > 0),
        assert(window > 0);

  /// 等待时长下限（毫秒）。
  final int minWaitMs;

  /// 等待时长上限（毫秒）。
  final int maxWaitMs;

  /// 每次调节的步长（毫秒）。
  final int stepMs;

  /// 统计窗口：每这么多次事件结算一次。
  final int window;

  /// 缺口超时占窗口的比例超过它就加一档。
  final double giveUpRatioToRaise;

  /// 连续多少个「全干净」窗口才降一档（避免来回抖）。
  final int cleanWindowsToLower;

  int _waitMs;
  int _events = 0;
  int _giveUps = 0;
  int _reorders = 0;
  int _cleanStreak = 0;

  /// 当前等待时长（毫秒），初值 240 与旧固定值一致。
  int get waitMs => _waitMs;

  /// 窗口内事件数（测试与诊断用）。
  int get pendingEvents => _events;

  /// 是否有过窗口内的缺口超时（诊断用）。
  int get pendingGiveUps => _giveUps;

  /// 记录一次交付事件，返回等待时长是否发生变化。
  ///
  /// [gaveUp] 表示这一次 poll 放弃了缺口帧；[reordered] 表示这次之前出现过乱序。
  /// 窗口未满时只累积，返回 false。
  bool onEvent({required bool gaveUp, bool reordered = false}) {
    _events++;
    if (gaveUp) _giveUps++;
    if (reordered) _reorders++;
    if (_events < window) return false;

    final ratio = _giveUps / _events;
    final clean = _giveUps == 0 && _reorders == 0;
    final events = _events;
    _events = 0;
    _giveUps = 0;
    _reorders = 0;

    if (ratio > giveUpRatioToRaise) {
      _cleanStreak = 0;
      final next = (_waitMs + stepMs).clamp(minWaitMs, maxWaitMs);
      final changed = next != _waitMs;
      _waitMs = next;
      return changed;
    }
    if (clean && events == window) {
      _cleanStreak++;
      if (_cleanStreak >= cleanWindowsToLower) {
        _cleanStreak = 0;
        final next = (_waitMs - stepMs).clamp(minWaitMs, maxWaitMs);
        final changed = next != _waitMs;
        _waitMs = next;
        return changed;
      }
    } else {
      _cleanStreak = 0;
    }
    return false;
  }

  /// 显式设定等待时长（用户手动改档 / 会话重建时复位）。
  void reset([int? waitMs]) {
    _waitMs = (waitMs ?? 240).clamp(minWaitMs, maxWaitMs);
    _events = 0;
    _giveUps = 0;
    _reorders = 0;
    _cleanStreak = 0;
  }
}
