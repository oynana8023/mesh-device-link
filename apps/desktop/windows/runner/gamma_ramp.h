#ifndef RUNNER_GAMMA_RAMP_H_
#define RUNNER_GAMMA_RAMP_H_

// 显卡伽马表（gamma ramp）亮度兜底：可移植 / 无系统 API 依赖的纯算术部分。
//
// 为什么要第三条路：Windows 上调亮度只有两条「正规」路径——
// 1) 内置面板 WMI（`WmiMonitorBrightnessMethods`）：只有笔记本内置屏暴露；
// 2) 外接屏 DDC/CI（VCP 0x10）：显示器要在菜单里打开 DDC/CI，且不少机型
//    （尤其走 HDMI 转接的）根本不应答。
// 两条都走不通时，台式机 / 老显示器上「远程调亮度」就完全失效。第三条路是
// 改显卡输出的伽马查找表：把 256 项逐通道乘一个系数，屏幕整体变暗 / 变亮。
// 它不是真实背光调节（对比度会跟着压），但**能立刻看出效果、也能读回自己
// 设过的值**，比「点了没反应」强得多，因此只在前面两条都失败时兜底。
//
// ramp 布局与 Win32 `GetDeviceGammaRamp` / `SetDeviceGammaRamp` 一致：
// 768 个 uint16，按 红[256] 绿[256] 蓝[256] 排列（项宽 2 字节，正好对应
// 系统要求的 WORD 类型）。本文件只做数组算术，由
// tools/native/gamma_ramp_test.cpp 随 analyze.yml 在 CI 上编译验证。

#include <cmath>
#include <cstdint>

namespace mesh_gamma {

// 每条通道的项数（Win32 固定 256）。
constexpr int kGammaEntries = 256;
// 通道数：红 / 绿 / 蓝。
constexpr int kGammaChannels = 3;
// 三条通道的总项数（= 768）。
constexpr int kGammaTotalEntries = kGammaEntries * kGammaChannels;
// 亮度系数下限：再低就等于黑屏，且部分驱动会拒绝全 0 表而直接失败。
constexpr double kMinFactor = 0.15;

/// 恒等 ramp：第 i 项 = round(i * 65535 / 255)，即不改变画面。
void FillIdentityGammaRamp(uint16_t* ramp);

/// 把一项按系数缩放（线性乘、上界截断在 65535）。
/// 系数低于下限按下限、高于 1 按 1，负数按 0。
uint16_t ScaleGammaEntry(uint16_t base, double factor);

/// 整表缩放：`out[i] = ScaleGammaEntry(in[i], factor)`。in 与 out 可以是同一块内存。
void ScaleGammaRamp(const uint16_t* in, uint16_t* out, double factor);

/// 亮度百分比 0-100 → 系数（1.0 = 不压暗）。
double FactorFromPercent(int percent);

/// 从整表反推亮度百分比：取三通道末项的最大值 / 65535 * 100，四舍五入。
/// 末项被压到 0（全黑表）时返回 0；空指针或全 0 表由调用方另行判定。
int PercentFromGammaRamp(const uint16_t* ramp);


namespace gamma_detail {

// 单通道上限：16 位满量程。
constexpr uint16_t kFullScale = 65535;

}  // namespace gamma_detail

inline void FillIdentityGammaRamp(uint16_t* ramp) {
  if (ramp == nullptr) return;
  for (int i = 0; i < kGammaEntries; ++i) {
    // 用 (i * 65535 + 127) / 255 做整数四舍五入，与驱动给的原始 ramp 一致。
    const uint16_t value =
        static_cast<uint16_t>(
            (static_cast<int>(i) * gamma_detail::kFullScale + 127) / 255);
    for (int channel = 0; channel < kGammaChannels; ++channel) {
      ramp[channel * kGammaEntries + i] = value;
    }
  }
}

inline uint16_t ScaleGammaEntry(uint16_t base, double factor) {
  if (!(factor > 0.0)) return 0;  // NaN / 0 / 负数一律当全黑。
  if (factor > 1.0) factor = 1.0;
  const double scaled = static_cast<double>(base) * factor;
  if (scaled >= static_cast<double>(gamma_detail::kFullScale)) return gamma_detail::kFullScale;
  if (scaled <= 0.0) return 0;
  return static_cast<uint16_t>(scaled + 0.5);
}

inline void ScaleGammaRamp(const uint16_t* in, uint16_t* out, double factor) {
  if (in == nullptr || out == nullptr) return;
  for (int i = 0; i < kGammaTotalEntries; ++i) {
    out[i] = ScaleGammaEntry(in[i], factor);
  }
}

inline double FactorFromPercent(int percent) {
  if (percent <= 0) return kMinFactor;
  if (percent >= 100) return 1.0;
  const double factor = static_cast<double>(percent) / 100.0;
  return factor < kMinFactor ? kMinFactor : factor;
}

inline int PercentFromGammaRamp(const uint16_t* ramp) {
  if (ramp == nullptr) return 0;
  uint16_t brightest = 0;
  for (int channel = 0; channel < kGammaChannels; ++channel) {
    // 末项是三通道里最能代表「整体压暗程度」的读数：中间项受 gamma 曲线影响大。
    const uint16_t entry = ramp[channel * kGammaEntries + (kGammaEntries - 1)];
    if (entry > brightest) brightest = entry;
  }
  if (brightest == 0) return 0;
  const double ratio = static_cast<double>(brightest) / gamma_detail::kFullScale;
  const int percent = static_cast<int>(std::lround(ratio * 100.0));
  if (percent < 0) return 0;
  if (percent > 100) return 100;
  return percent;
}


}  // namespace mesh_gamma

#endif  // RUNNER_GAMMA_RAMP_H_
