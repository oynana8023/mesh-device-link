/// 回放时钟对齐：用采集时间戳判断「这一帧该不该现在播」。
///
/// 为什么需要：实时音频的帧是**采集时刻**的产物，而 Dart 侧收到就立刻交给原生
/// 播放。两机时钟不同步、网络时延还一直在变，于是「收到即播」实际播的是
/// 「到达时刻」而不是「采集时刻」——抖动被原样搬进扬声器，长时间当音响会
/// 出现声音越来越晚、迟到帧在原生播放队列里越堆越多。
///
/// 本类只做三件纯逻辑的事，不持定时器、不碰音频数据：
/// 1. **建立偏移**：首帧用 `本地到达时刻 - 采集时刻` 当作链路偏移的初值。
/// 2. **平滑吸收抖动**：后续帧用 EWMA 修正偏移；偏差在容差内的帧视为「准时」。
/// 3. **丢弃真迟到帧**：偏移修正后仍落后超过 [maxLatenessMs] 的帧直接丢，
///    宁可少一帧也不让队列越拖越长；连续异常（时钟跳变 / 重连）时重锚。
///
/// 时间与帧都由调用方注入，便于离线单测与确定性回归。

/// 单帧的时钟判定结果。
enum PlaybackClockVerdict {
  /// 该帧按当前时钟应立刻交付。
  play,

  /// 该帧明显早于当前时钟（对端时钟快 / 首帧偏移偏大），仍交付但不参与平滑，
  /// 避免把一次异常拖进长期偏移。
  playUnsynced,

  /// 迟到过多，丢弃。
  dropLate,
}

/// 音频回放时钟对齐器。
class PlaybackClockAligner {
  PlaybackClockAligner({
    this.maxLatenessMs = 1500,
    this.smoothAlpha = 0.1,
    this.toleranceMs = 40,
    this.reanchorAfterDrops = 4,
    this.maxStepMs = 5000,
  })  : assert(maxLatenessMs > 0),
        assert(smoothAlpha > 0 && smoothAlpha <= 1),
        assert(toleranceMs >= 0),
        assert(reanchorAfterDrops > 0),
        assert(maxStepMs > 0);

  /// 超过这个迟到量就直接丢帧（毫秒）。
  ///
  /// 取 1.5 秒是有意的：语音通话里 1.5 秒的延迟已完全无法交流，此时丢帧比
  /// 「继续排队」对听感更好——后者会让延迟一路涨上去且永远不回落。
  final int maxLatenessMs;

  /// 偏移平滑系数：越小越稳、越大越快跟手。
  final double smoothAlpha;

  /// 偏差容差：修正后仍在这个范围内的帧算准时，不参与偏移微调。
  final int toleranceMs;

  /// 连续丢这么多帧后重锚（多半是时钟跳变 / 断线重连）。
  final int reanchorAfterDrops;

  /// 相邻帧采集时间戳的单步上限：超过就当作时钟跳变，直接重锚。
  final int maxStepMs;

  int? _offsetMs;
  int? _lastPeerTsMs;
  int _lateDrops = 0;
  int _consecutiveDrops = 0;
  int _reanchors = 0;
  int _frames = 0;

  /// 当前链路偏移估计（本地时刻 - 采集时刻，毫秒）；未锚定时为 null。
  int? get offsetMs => _offsetMs;

  /// 是否已经建立过偏移。
  bool get anchored => _offsetMs != null;

  /// 累计判定过的帧数。
  int get frames => _frames;

  /// 累计因迟到丢弃的帧数。
  int get lateDrops => _lateDrops;

  /// 累计重锚次数。
  int get reanchors => _reanchors;

  /// 丢弃计数并清零（调用方按窗口读取时用）。
  int takeLateDrops() {
    final value = _lateDrops;
    _lateDrops = 0;
    return value;
  }

  /// 判定一帧：`peerTsMs` 是采集时间戳，`localNowMs` 是本地到达时刻。
  ///
  /// 时间戳缺失（null / 非正）时返回 [PlaybackClockVerdict.play]，不做任何推断——
  /// 宁可按原样播，也不猜。
  PlaybackClockVerdict judge(int? peerTsMs, int localNowMs) {
    if (peerTsMs == null || peerTsMs <= 0) return PlaybackClockVerdict.play;
    _frames++;

    final lastTs = _lastPeerTsMs;
    final jump = lastTs == null ? 0 : (peerTsMs - lastTs).abs();
    if (lastTs != null && jump > maxStepMs) {
      // 采集时间戳跳变：时钟被改 / 重连换了锚点，旧偏移作废。
      _reanchor(peerTsMs, localNowMs);
      _lastPeerTsMs = peerTsMs;
      return PlaybackClockVerdict.playUnsynced;
    }
    _lastPeerTsMs = peerTsMs;

    if (!anchored) {
      _offsetMs = localNowMs - peerTsMs;
      _consecutiveDrops = 0;
      return PlaybackClockVerdict.play;
    }

    // 按当前偏移换算：这一帧「应该」在本地哪个时刻被播。
    final expectedLocal = peerTsMs + _offsetMs!;
    final lateBy = localNowMs - expectedLocal;

    if (lateBy > maxLatenessMs) {
      _lateDrops++;
      _consecutiveDrops++;
      if (_consecutiveDrops >= reanchorAfterDrops) {
        // 连续迟到说明偏移本身已经错了（对端时钟被改 / 长时间拥塞），重锚续播。
        _reanchor(peerTsMs, localNowMs);
      }
      return PlaybackClockVerdict.dropLate;
    }
    _consecutiveDrops = 0;

    if (lateBy.abs() > toleranceMs) {
      // 偏差在容差外才修偏移：每帧都修会把抖动平均成慢性漂移。
      final target = localNowMs - peerTsMs;
      final smoothed =
          (_offsetMs! * (1 - smoothAlpha) + target * smoothAlpha).round();
      _offsetMs = smoothed;
      if (lateBy > 0) return PlaybackClockVerdict.play;
      return PlaybackClockVerdict.playUnsynced;
    }
    return PlaybackClockVerdict.play;
  }

  /// 重置全部状态（会话重建时调用）。
  void reset() {
    _offsetMs = null;
    _lastPeerTsMs = null;
    _lateDrops = 0;
    _consecutiveDrops = 0;
  }

  void _reanchor(int peerTsMs, int localNowMs) {
    _offsetMs = localNowMs - peerTsMs;
    _consecutiveDrops = 0;
    _reanchors++;
  }
}
