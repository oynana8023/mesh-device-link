#ifndef RUNNER_AUDIO_PCM_RING_H_
#define RUNNER_AUDIO_PCM_RING_H_

// 桌面侧车回放用的字节环形缓冲（可移植 / 无系统 API 依赖）。
//
// 为什么需要它：WASAPI 共享模式要求调用方**按引擎节奏持续喂数据**，
// 而网络音频是按包到达的（抖动、突发、静默）。若收到一包才写一次缓冲，
// 两次到达之间引擎把缓冲抽干就是断续 / 爆音。正确做法是：网络线程只管
// 往环形缓冲里塞（不阻塞、可丢弃最旧），渲染线程按引擎剩余空间匀速抽。
//
// 语义约定：
// - 容量固定，只在构造 / Reset 时分配，运行期不调整（避免渲染线程踩到重分配）；
// - Write 写满时丢弃**最旧**的字节，保证低延迟优先于完整性（音频宁可丢一帧
//   也不要累积越来越长的延迟）；
// - Read 有多少取多少，不足由调用方补静音；
// - 本类**不加锁**：线程安全由调用方用互斥量包裹（侧车用一把专用 mutex）。
//
// 算法（写入 / 读取 / 溢出丢弃）由 tools/native/audio_pcm_ring_test.cpp 覆盖，
// 随 analyze.yml 在 CI 上每次编译运行。

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace mesh_audio {

class PcmRing {
 public:
  PcmRing() = default;

  explicit PcmRing(size_t capacity) { Reset(capacity); }

  /// 重新分配并清空。容量为 0 时所有操作退化成空操作。
  void Reset(size_t capacity) {
    storage_.assign(capacity, 0);
    head_ = 0;
    size_ = 0;
  }

  size_t Capacity() const { return storage_.size(); }

  size_t Available() const { return size_; }

  size_t Free() const { return storage_.size() - size_; }

  bool Empty() const { return size_ == 0; }

  /// 写入 len 字节；返回**被丢弃的字节数**（超出容量的最旧数据）。
  size_t Write(const uint8_t* src, size_t len) {
    const size_t capacity = storage_.size();
    if (capacity == 0 || src == nullptr || len == 0) return 0;

    if (len >= capacity) {
      // 一次写入比整个容量还多：只保留最后 capacity 字节，前面的全算丢弃。
      const size_t dropped = len - capacity;
      std::memcpy(storage_.data(), src + dropped, capacity);
      head_ = 0;
      size_ = capacity;
      return dropped;
    }

    size_t overflow = size_ + len > capacity ? size_ + len - capacity : 0;
    if (overflow > 0) {
      // 先腾出空间：读指针前移 overflow 字节（丢弃最旧）。
      head_ = (head_ + overflow) % capacity;
      size_ -= overflow;
    }

    const size_t tail = (head_ + size_) % capacity;
    const size_t first = capacity - tail < len ? capacity - tail : len;
    std::memcpy(storage_.data() + tail, src, first);
    if (first < len) {
      std::memcpy(storage_.data(), src + first, len - first);
    }
    size_ += len;
    return overflow;
  }

  /// 读出至多 len 字节；返回实际读到的字节数（不足说明缓冲已空）。
  size_t Read(uint8_t* dst, size_t len) {
    const size_t capacity = storage_.size();
    if (capacity == 0 || dst == nullptr || len == 0 || size_ == 0) return 0;

    const size_t take = len < size_ ? len : size_;
    const size_t first = capacity - head_ < take ? capacity - head_ : take;
    std::memcpy(dst, storage_.data() + head_, first);
    if (first < take) {
      std::memcpy(dst + first, storage_.data(), take - first);
    }
    head_ = (head_ + take) % capacity;
    size_ -= take;
    return take;
  }

  /// 丢弃全部已存数据（会话切换 / 重新对齐时调用）。
  void Clear() {
    head_ = 0;
    size_ = 0;
  }

 private:
  std::vector<uint8_t> storage_;
  size_t head_ = 0;  // 读位置下标
  size_t size_ = 0;  // 已存字节数
};

}  // namespace mesh_audio

#endif  // RUNNER_AUDIO_PCM_RING_H_
