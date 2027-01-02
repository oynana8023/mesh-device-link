/// 外设串流健康自检：会话「已连上」和「真的有数据在流」是两件事。
///
/// 用户看到卡片变绿、状态写着 connected，却半天没声音 / 没画面时，
/// 问题通常在对面：没给采集权限、被系统占用、或编码器起不来。
/// 这里只做纯时间判定，不碰原生，方便单测与复用。
library;

/// 单个会话的链路健康状态。
enum StreamHealthState {
  /// 会话已激活，但还没收到任何数据帧（还在宽限期内）。
  waitingFirstFrame,

  /// 有数据在流。
  flowing,

  /// 曾经有过数据，或宽限期已过仍无数据：链路是通的，但数据断了。
  silent,
}

/// 健康判定结果。
class StreamHealth {
  /// 状态。
  final StreamHealthState state;

  /// 距上一帧的时长（毫秒）；从未收到帧时为会话已激活的时长。
  final int silentMs;

  const StreamHealth(this.state, this.silentMs);

  /// 是否需要提醒用户「看着通但没数据」。
  bool get needsAttention => state == StreamHealthState.silent;

  @override
  String toString() => 'StreamHealth($state, ${silentMs}ms)';

  @override
  bool operator ==(Object other) =>
      other is StreamHealth &&
      other.state == state &&
      other.silentMs == silentMs;

  @override
  int get hashCode => Object.hash(state, silentMs);
}

/// 首帧宽限：会话刚激活的这段时间内没帧属正常（对端还在起采集）。
const int streamFirstFrameGraceMs = 3000;

/// 沉默阈值：超过这么久没新帧就认为「数据断了」。
///
/// 音频帧 20~60ms 一帧、视频 10fps，4 秒没一帧已经远超正常抖动。
const int streamSilenceThresholdMs = 4000;

/// 判定一条串流链路的健康状态。
///
/// - 会话未激活：返回 null（调用方不显示任何提示）。
/// - 从未收到帧：宽限期内为 [StreamHealthState.waitingFirstFrame]，
///   超过宽限期转为 [StreamHealthState.silent]，沉默时长按激活时长算。
/// - 收到过帧：距上一帧超过阈值即为 [StreamHealthState.silent]。
StreamHealth? evaluateStreamHealth({
  required bool active,
  required int? lastFrameAgeMs,
  required int sinceActiveMs,
  int firstFrameGraceMs = streamFirstFrameGraceMs,
  int silenceThresholdMs = streamSilenceThresholdMs,
}) {
  if (!active) return null;
  final since = sinceActiveMs < 0 ? 0 : sinceActiveMs;
  if (lastFrameAgeMs == null) {
    if (since < firstFrameGraceMs) {
      return StreamHealth(StreamHealthState.waitingFirstFrame, since);
    }
    return StreamHealth(StreamHealthState.silent, since);
  }
  final age = lastFrameAgeMs < 0 ? 0 : lastFrameAgeMs;
  if (age > silenceThresholdMs) {
    return StreamHealth(StreamHealthState.silent, age);
  }
  return StreamHealth(StreamHealthState.flowing, age);
}
