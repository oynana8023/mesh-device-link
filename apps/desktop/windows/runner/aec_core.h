#pragma once

// 软件回声消除（NLMS 自适应线性抵消 + 双讲保护），可移植实现。
//
// 为什么需要：Windows 侧车没有系统级 AEC。手机当麦克风、电脑外放对端声音时，
// 或者电脑既当麦克风又被对端当音响，扬声器放出来的声音会被麦克风收回去，
// 对端就听见自己的回声。Android 侧有 AcousticEchoCanceler 可用，Windows 没有。
//
// 做法：拿「本机正在播放的远端音频」当参考信号，用 NLMS 自适应滤波器估计
// 扬声器 → 麦克风 的声学路径，从麦克风信号里减掉这部分。双讲检测保证
// 本机有人说话时暂停自适应，避免把近端语音一起消掉。
//
// **对齐责任在调用方**：传进来的参考必须已经按声学延迟对齐——第 i 个参考
// 样本就是「此刻出现在麦克风里的那个声音的源头」。侧车从渲染历史里按延迟
// 取窗完成这一步；这个头只负责算法本身，保证纯算术、可离线断言。
//
// 纯 C++17 单头文件，不依赖 Windows / Flutter 头文件，CI 用 g++
// 编译并跑算法断言（tools/native/aec_core_test.cpp）。

#include <cmath>
#include <cstddef>
#include <vector>

namespace mesh_aec {

/// NLMS 回声消除器。
///
/// 参考与麦克风必须同采样率、单声道 float（归一化 [-1,1]）。
class EchoCanceller {
 public:
  /// 滤波器阶数：512 @48kHz ≈ 10.6ms 尾长，覆盖近场直达声与一次反射。
  static constexpr int kDefaultTaps = 512;
  /// 步长：偏保守，收敛慢一点但不容易发散（发散的 AEC 比没有更糟）。
  static constexpr float kDefaultMu = 0.25f;

  EchoCanceller() { Reset(); }

  /// 重置滤波器与统计；taps <= 0 时用默认值。
  void Reset(int taps = kDefaultTaps, float mu = kDefaultMu) {
    taps_ = taps > 0 ? taps : kDefaultTaps;
    mu_ = (mu > 0.0f && mu < 1.0f) ? mu : kDefaultMu;
    weights_.assign(static_cast<size_t>(taps_), 0.0f);
    ring_.assign(static_cast<size_t>(taps_) * 2, 0.0f);
    window_.assign(static_cast<size_t>(taps_), 0.0f);
    pos_ = 0;
    fill_ = 0;
    in_energy_ = 0.0;
    out_energy_ = 0.0;
    samples_ = 0;
    skipped_updates_ = 0;
  }

  int taps() const { return taps_; }

  /// 记录「扬声器 → 麦克风」的取窗延迟与采样率。
  ///
  /// 对齐本身由调用方按样本取窗完成（参考历史在侧车手里），这里只保存配置
  /// 并换算成样本数，供诊断与自检查询——不参与运算，也不假装做了对齐。
  void SetDelayMs(int delay_ms, int sample_rate) {
    delay_ms_ = delay_ms < 0 ? 0 : delay_ms;
    sample_rate_ = sample_rate < 0 ? 0 : sample_rate;
  }

  int delay_ms() const { return delay_ms_; }

  /// 取窗延迟折算成当前采样率下的样本数；采样率未知时为 0。
  int delay_samples() const {
    if (sample_rate_ <= 0) return 0;
    return static_cast<int>(
        (static_cast<long long>(delay_ms_) * sample_rate_) / 1000);
  }

  /// 参考缓冲已填入的样本数（达到两倍阶数后不再增长）。
  int pending_reference() const { return fill_; }

  /// 累计处理的样本数。
  long long processed_samples() const { return samples_; }

  /// 双讲保护触发次数（诊断用）。
  long long skipped_updates() const { return skipped_updates_; }

  /// 原地消回声；返回累计 ERLE（dB）。
  ///
  /// [ref] 与 [io] 必须等长且逐样本对齐；参考窗口未填满时原样返回、ERLE 为 0
  /// ——宁可不做，也不猜。
  float Process(const float* ref, float* io, int n) {
    if (ref == nullptr || io == nullptr || n <= 0) return erle_db();
    const int ring_size = taps_ * 2;
    for (int i = 0; i < n; ++i) {
      ring_[static_cast<size_t>(pos_)] = ref[i];
      pos_ = (pos_ + 1) % ring_size;
      if (fill_ < ring_size) ++fill_;
      if (fill_ < taps_) continue;  // 窗口还没填满：本样本直通

      // 取最近 taps_ 个参考样本，按时间顺序排好（最老的在前，最新的在最后）。
      const int start = (pos_ - taps_ + ring_size) % ring_size;
      for (int j = 0; j < taps_; ++j) {
        window_[static_cast<size_t>(j)] =
            ring_[static_cast<size_t>((start + j) % ring_size)];
      }
      double rr = 0.0;
      double y = 0.0;
      double y_energy = 0.0;
      for (int j = 0; j < taps_; ++j) {
        const double rj = window_[static_cast<size_t>(j)];
        rr += rj * rj;
        const double wj = weights_[static_cast<size_t>(j)];
        const double term = wj * rj;
        y += term;
        y_energy += term * term;
      }
      const double mic = static_cast<double>(io[i]);
      const double e = mic - y;
      const double mic_energy = mic * mic;

      // 双讲保护：近端说话的能量远大于「估计的回声」时暂停自适应，
      // 否则滤波器会顺着近端语音跑偏，把说话声也消掉。
      //
      // 注意必须先有回声估计（y_energy 不可忽略）才谈得上「远大于」：
      // 权重初始为零时估计恒为 0，此时一律判双讲就等于永远不学习。
      // 判据用「参考能量」而不是「回声估计能量」：收敛初期回声估计恒近似 0，
      // 拿它当基准会把每个样本都误判成双讲，滤波器永远学不动。
      // 回声能量不可能长期超过参考能量（路径只会衰减），
      // 麦克风却比参考还响得多，才说明本机有人在说话。
      const double ref_energy = taps_ > 0 ? rr / static_cast<double>(taps_) : 0.0;
      const bool double_talk = ref_energy > 1e-9 && mic_energy > 4.0 * ref_energy;
      if (double_talk) {
        ++skipped_updates_;
      } else if (rr > 1e-9) {
        const double step = mu_ * e / (rr + 1e-9);
        for (int j = 0; j < taps_; ++j) {
          weights_[static_cast<size_t>(j)] +=
              static_cast<float>(step * window_[static_cast<size_t>(j)]);
        }
      }
      io[i] = static_cast<float>(e);
      in_energy_ += mic_energy;
      out_energy_ += e * e;
      ++samples_;
    }
    return erle_db();
  }

  /// 累计 ERLE（dB）：输入能量 / 残差能量。没有能量样本时为 0。
  float erle_db() const {
    if (in_energy_ <= 1e-12 || out_energy_ <= 1e-12) return 0.0f;
    const double ratio = in_energy_ / out_energy_;
    if (!(ratio > 0.0)) return 0.0f;
    return static_cast<float>(10.0 * std::log10(ratio));
  }

  /// 归一化残差能量（0..1]：越接近 0 说明回声消得越干净。
  float residual_ratio() const {
    if (in_energy_ <= 1e-12) return 1.0f;
    const double r = out_energy_ / in_energy_;
    if (!(r >= 0.0)) return 1.0f;
    return static_cast<float>(r > 1.0 ? 1.0 : r);
  }

 private:
  std::vector<float> weights_;
  std::vector<float> ring_;
  std::vector<float> window_;
  int taps_ = kDefaultTaps;
  int delay_ms_ = 0;
  int sample_rate_ = 0;
  float mu_ = kDefaultMu;
  int pos_ = 0;
  int fill_ = 0;
  double in_energy_ = 0.0;
  double out_energy_ = 0.0;
  long long samples_ = 0;
  long long skipped_updates_ = 0;
};

}  // namespace mesh_aec
