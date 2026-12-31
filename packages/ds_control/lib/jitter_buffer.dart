/// 接收端抖动缓冲与乱序重排。
///
/// 网络抖动会让同一路流的帧到达顺序与发送序号不一致。本缓冲按序号缓存
/// 入站帧，按序交付给回放 / 渲染侧；缺口帧在 [maxWaitMs] 内等待补齐，
/// 超时则放弃缺口、跳到当前队首，避免尾帧被缺口永久阻塞。
///
/// 本类不持有定时器：由调用方按帧节拍驱动 [offer] / [poll]，时间戳由
/// 调用方注入，便于离线单测与确定性回归。采集、编码、解码不在本类职责内。

/// 缓冲条目：序号、载荷、到达时间（Unix 毫秒，调用方时钟）。
class _BufferedFrame<T> {
  const _BufferedFrame(this.seq, this.payload, this.arrivedAtMs);

  final int seq;
  final T payload;
  final int arrivedAtMs;
}

class JitterBuffer<T> {
  JitterBuffer({
    required this.maxFrames,
    this.maxWaitMs = 120,
    int initialNextSeq = 0,
  }) : _nextSeq = initialNextSeq;

  /// 最多缓存帧数；超出时丢弃序号最旧的条目，避免缓冲无限增长。
  final int maxFrames;

  /// 缺口帧最长等待时长（毫秒）；超时后放弃缺失帧，按现有队首交付。
  ///
  /// 运行期可经 [retune] 调整：弱网 / 强网下同一个固定值不可能都对。
  int maxWaitMs;

  final List<_BufferedFrame<T>> _frames = [];
  int _nextSeq;

  /// 已丢弃帧计数：重复、过期、容量溢出、超时缺口均计入。
  int dropped = 0;

  /// 乱序到达计数（序号小于当前缓存最大序号）。
  int reordered = 0;

  /// 当前缓存待交付帧数。
  int get bufferedCount => _frames.length;

  /// 下一个期望交付的序号。
  int get nextSeq => _nextSeq;

  /// 入队一帧。
  ///
  /// 接纳返回 true；重复、已过期、容量溢出被丢弃返回 false。
  bool offer(int seq, T payload, int nowMs) {
    if (seq < _nextSeq) {
      dropped++;
      return false;
    }
    if (_frames.any((f) => f.seq == seq)) {
      dropped++;
      return false;
    }
    if (_frames.isNotEmpty && seq < _frames.last.seq) reordered++;

    if (_frames.length >= maxFrames) {
      // 容量满：丢最旧条目；序号已按序排列，队首即最旧。
      _frames.removeAt(0);
      dropped++;
    }
    _frames.add(_BufferedFrame<T>(seq, payload, nowMs));
    _frames.sort((a, b) => a.seq.compareTo(b.seq));
    return true;
  }

  /// 取出当前按序可交付的帧；缺口在 [maxWaitMs] 内未补齐则超时释放。
  ///
  /// 返回已按序号排序的载荷列表；无可交付帧时返回空列表。
  List<T> poll(int nowMs) {
    final out = <T>[];
    while (_frames.isNotEmpty) {
      final head = _frames.first;
      if (head.seq == _nextSeq) {
        out.add(head.payload);
        _frames.removeAt(0);
        _nextSeq++;
      } else if (head.seq > _nextSeq) {
        final waited = nowMs - head.arrivedAtMs;
        if (waited < maxWaitMs) break;
        // 缺口超时：放弃中间缺失帧，缺口数计入丢弃，跳到当前队首。
        dropped += head.seq - _nextSeq;
        _nextSeq = head.seq;
      } else {
        // 序号已过期的残留条目（理论上 offer 已拦截，兜底移除）。
        _frames.removeAt(0);
        dropped++;
      }
    }
    return out;
  }

  /// 释放全部缓存条目；返回被丢弃的载荷，便于调用方回收或记录。
  List<T> flush() {
    final leftover = _frames.map((f) => f.payload).toList();
    _frames.clear();
    return leftover;
  }

  /// 运行期调整缺口等待时长；已缓存帧与其到达时间不受影响。
  void retune(int waitMs) {
    if (waitMs <= 0) return;
    maxWaitMs = waitMs;
  }

  /// 重置缓冲并把期望序号回到 [nextSeq]；不改变已丢弃 / 乱序计数。
  void reset({int nextSeq = 0}) {
    _frames.clear();
    _nextSeq = nextSeq;
  }
}
