// 伽马表亮度兜底的纯算术断言；随 analyze.yml 在 CI 上 g++ 编译运行。
#include "../../apps/desktop/windows/runner/gamma_ramp.h"

#include <cassert>
#include <cstdint>
#include <iostream>
#include <vector>

using mesh_gamma::FactorFromPercent;
using mesh_gamma::FillIdentityGammaRamp;
using mesh_gamma::kGammaChannels;
using mesh_gamma::kGammaEntries;
using mesh_gamma::kGammaTotalEntries;
using mesh_gamma::kMinFactor;
using mesh_gamma::PercentFromGammaRamp;
using mesh_gamma::ScaleGammaEntry;
using mesh_gamma::ScaleGammaRamp;

namespace {

bool Near(double a, double b) { return (a - b < 1e-9) && (b - a < 1e-9); }

}  // namespace

int main() {
  // 恒等表：每通道首项 0、末项 65535、中点 32768（65535/2 四舍五入）。
  std::vector<uint16_t> identity(kGammaTotalEntries, 0);
  FillIdentityGammaRamp(identity.data());
  assert(identity.size() == 768);
  assert(identity[0] == 0);
  assert(identity[255] == 65535);
  assert(identity[128] == 32896);  // (128*65535+127)/255
  assert(identity[0] == identity[kGammaEntries]);
  assert(identity[255] == identity[2 * kGammaEntries + 255]);

  // 空指针不崩。
  FillIdentityGammaRamp(nullptr);
  ScaleGammaRamp(nullptr, nullptr, 0.5);

  // 单项缩放：1.0 不变、0.5 半量、上界截断、下界与 NaN 归零。
  assert(ScaleGammaEntry(65535, 1.0) == 65535);
  assert(ScaleGammaEntry(65535, 2.0) == 65535);
  assert(ScaleGammaEntry(40000, 0.5) == 20000);
  assert(ScaleGammaEntry(0, 0.5) == 0);
  assert(ScaleGammaEntry(100, 0.0) == 0);
  assert(ScaleGammaEntry(100, -0.3) == 0);

  // 百分比 → 系数：0 取下限、100 不压暗、其余线性、下限夹紧。
  assert(Near(FactorFromPercent(100), 1.0));
  assert(Near(FactorFromPercent(0), kMinFactor));
  assert(Near(FactorFromPercent(50), 0.5));
  assert(Near(FactorFromPercent(5), kMinFactor));
  assert(Near(FactorFromPercent(120), 1.0));

  // 整表缩放后可反推同一百分比（四舍五入误差 ≤ 1）。
  for (int percent : {20, 35, 50, 75, 100}) {
    std::vector<uint16_t> scaled(kGammaTotalEntries, 0);
    ScaleGammaRamp(identity.data(), scaled.data(),
                   FactorFromPercent(percent));
    const int read_back = PercentFromGammaRamp(scaled.data());
    assert(read_back >= percent - 1 && read_back <= percent + 1);
  }

  // 原地缩放安全（in == out）。
  std::vector<uint16_t> inplace = identity;
  ScaleGammaRamp(inplace.data(), inplace.data(), 0.5);
  assert(inplace[255] == 32768);
  assert(PercentFromGammaRamp(inplace.data()) == 50);

  // 全黑表读 0；任一通道末项更高时取最大。
  std::vector<uint16_t> black(kGammaTotalEntries, 0);
  assert(PercentFromGammaRamp(black.data()) == 0);
  black[1 * kGammaEntries + 255] = 65535;  // 只有绿通道满量程
  assert(PercentFromGammaRamp(black.data()) == 100);
  assert(PercentFromGammaRamp(nullptr) == 0);

  // 通道数常量与实现约定一致（768 = 3 × 256）。
  assert(kGammaChannels * kGammaEntries == kGammaTotalEntries);

  std::cout << "gamma_ramp ok: identity=" << identity[128]
            << " half=" << inplace[255] << "\n";
  return 0;
}
