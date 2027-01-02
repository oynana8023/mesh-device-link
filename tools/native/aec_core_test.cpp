// aec_core.h 算法断言（g++ 直接编译，不依赖 Windows / Flutter）。
//
// 用法（仓库根）：
//   g++ -std=c++17 -O2 -I apps/desktop/windows/runner \
//       tools/native/aec_core_test.cpp -o /tmp/aec_core_test && /tmp/aec_core_test
//
// 判断标准不是「听起来怎么样」，而是可测的四件事：
//  1. 纯回声（麦克风里只有扬声器漏过来的声音）要能被明显抵消；
//  2. 没有参考时不许动信号（不能凭空损坏近端语音）；
//  3. 双讲时近端语音要留住，不许被消成静音；
//  4. 参考没对齐时消不动——这正是侧车必须按延迟取窗的理由。

#include <cmath>
#include <cstdio>
#include <random>
#include <vector>

#include "aec_core.h"

namespace {

int g_failures = 0;

void Check(bool ok, const char* what) {
  if (ok) {
    std::printf("[ok] %s\n", what);
  } else {
    std::printf("[FAIL] %s\n", what);
    ++g_failures;
  }
}

double Energy(const std::vector<float>& v) {
  double e = 0.0;
  for (float s : v) e += static_cast<double>(s) * s;
  return e;
}

double Correlation(const std::vector<float>& a, const std::vector<float>& b) {
  const size_t n = a.size() < b.size() ? a.size() : b.size();
  double ab = 0.0, aa = 0.0, bb = 0.0;
  for (size_t i = 0; i < n; ++i) {
    ab += static_cast<double>(a[i]) * b[i];
    aa += static_cast<double>(a[i]) * a[i];
    bb += static_cast<double>(b[i]) * b[i];
  }
  if (aa <= 1e-12 || bb <= 1e-12) return 0.0;
  return ab / std::sqrt(aa * bb);
}

/// 生成一阶低通噪声：比纯白噪声更接近节目声，滤波器也更容易收敛。
std::vector<float> Noise(int n, unsigned seed, float amp) {
  std::mt19937 rng(seed);
  std::normal_distribution<float> dist(0.0f, amp);
  std::vector<float> out(static_cast<size_t>(n));
  float lp = 0.0f;
  for (int i = 0; i < n; ++i) {
    lp = 0.85f * lp + 0.15f * dist(rng);
    out[static_cast<size_t>(i)] = lp;
  }
  return out;
}

/// 把 src 延迟 delay 个样本（前面补零），模拟「此刻 mic 里听到的源头」。
std::vector<float> Delay(const std::vector<float>& src, int delay) {
  std::vector<float> out(src.size(), 0.0f);
  for (size_t i = 0; i < src.size(); ++i) {
    if (i >= static_cast<size_t>(delay)) {
      out[i] = src[i - static_cast<size_t>(delay)];
    }
  }
  return out;
}

}  // namespace

int main() {
  constexpr int kRate = 48000;
  constexpr int kBlock = 480;  // 10ms

  // 1) 纯回声：参考已对齐，麦克风里只有 0.5 倍的回声。应消掉 12dB 以上。
  {
    mesh_aec::EchoCanceller aec;
    const int n = kRate;
    const auto remote = Noise(n, 1234, 0.35f);
    const auto aligned = Delay(remote, kRate * 30 / 1000);  // 声学延迟 30ms
    std::vector<float> mic(aligned.size());
    for (size_t i = 0; i < aligned.size(); ++i) mic[i] = 0.5f * aligned[i];

    const double before = Energy(mic);
    for (int off = 0; off < n; off += kBlock) {
      const int len = (off + kBlock <= n) ? kBlock : (n - off);
      aec.Process(aligned.data() + off, mic.data() + off, len);
    }
    const double after = Energy(mic);
    const double erle = 10.0 * std::log10(before / (after + 1e-12));
    std::printf("  纯回声 ERLE = %.1f dB（累计 %.1f dB）\n", erle,
                aec.erle_db());
    Check(erle > 12.0, "纯回声被消掉 12dB 以上");
    Check(aec.processed_samples() == n - 511, "只统计真正处理过的样本");
    Check(aec.skipped_updates() < 50, "纯回声场景几乎不触发双讲保护");
    Check(aec.residual_ratio() < 0.1f, "残差能量降到 10% 以下");
  }

  // 2) 参考没对齐：同样强度的回声，几乎消不动（证明确需按延迟取窗）。
  {
    mesh_aec::EchoCanceller aec;
    const int n = kRate;
    const auto remote = Noise(n, 4321, 0.35f);
    const auto aligned = Delay(remote, kRate * 30 / 1000);
    std::vector<float> mic(aligned.size());
    for (size_t i = 0; i < aligned.size(); ++i) mic[i] = 0.5f * aligned[i];

    const double before = Energy(mic);
    // 故意用未对齐的参考（回声比参考晚 30ms，这里直接给原始信号）。
    for (int off = 0; off < n; off += kBlock) {
      const int len = (off + kBlock <= n) ? kBlock : (n - off);
      aec.Process(remote.data() + off, mic.data() + off, len);
    }
    const double after = Energy(mic);
    const double erle = 10.0 * std::log10(before / (after + 1e-12));
    std::printf("  参考未对齐 ERLE = %.1f dB\n", erle);
    Check(erle < 8.0, "未对齐的参考消不动（<8dB）");
  }

  // 3) 没有参考：信号必须原样通过。
  {
    mesh_aec::EchoCanceller aec;
    const auto speech = Noise(2000, 99, 0.4f);
    std::vector<float> mic = speech;
    std::vector<float> zeros(mic.size(), 0.0f);
    aec.Process(zeros.data(), mic.data(), static_cast<int>(mic.size()));
    Check(Correlation(speech, mic) > 0.999, "无参考时信号原样通过");
  }

  // 4) 双讲：参考回声 + 近端语音，近端语音能量要留住。
  {
    mesh_aec::EchoCanceller aec;
    const int n = kRate;
    const auto remote = Noise(n, 7, 0.3f);
    const auto aligned = Delay(remote, kRate * 30 / 1000);
    const auto near_speech = Noise(n, 42, 0.5f);
    std::vector<float> mic(static_cast<size_t>(n));
    for (int i = 0; i < n; ++i) {
      mic[static_cast<size_t>(i)] =
          0.4f * aligned[static_cast<size_t>(i)] + near_speech[static_cast<size_t>(i)];
    }
    for (int off = 0; off < n; off += kBlock) {
      const int len = (off + kBlock <= n) ? kBlock : (n - off);
      aec.Process(aligned.data() + off, mic.data() + off, len);
    }
    const double near_energy = Energy(near_speech);
    const double out_energy = Energy(mic);
    const double keep = out_energy / (near_energy + 1e-12);
    std::printf("  双讲后残余 / 近端语音 = %.2f，触发保护 %lld 次\n", keep,
                static_cast<long long>(aec.skipped_updates()));
    Check(keep > 0.5, "双讲时近端语音能量保留一半以上");
    Check(aec.skipped_updates() > 0, "双讲保护确有触发");
  }

  // 5) 重置：权重与统计全部归零。
  {
    mesh_aec::EchoCanceller aec;
    const auto ref = Noise(4096, 5, 0.3f);
    std::vector<float> mic(ref.size(), 0.0f);
    for (int off = 0; off < 4096; off += 512) {
      aec.Process(ref.data() + off, mic.data() + off, 512);
    }
    aec.Reset();
    Check(aec.processed_samples() == 0, "Reset 清空样本计数");
    Check(aec.pending_reference() == 0, "Reset 清空参考填充量");
    Check(aec.erle_db() == 0.0f, "Reset 清空 ERLE");
    Check(aec.residual_ratio() == 1.0f, "Reset 后残差比为 1（未处理）");
  }

  // 6) 参考不足一个窗口时不处理、不猜。
  {
    mesh_aec::EchoCanceller aec;
    std::vector<float> mic = Noise(64, 3, 0.3f);
    const auto copy = mic;
    const auto ref = Noise(64, 4, 0.3f);
    const float erle = aec.Process(ref.data(), mic.data(), 64);
    Check(erle == 0.0f, "参考不足时 ERLE 为 0");
    Check(Correlation(copy, mic) > 0.999, "参考不足时信号不被改动");
    Check(aec.processed_samples() == 0, "参考不足时不计入已处理样本");
  }

  // 7) 空指针 / 非法长度：安全返回，不崩。
  {
    mesh_aec::EchoCanceller aec;
    std::vector<float> buf(8, 0.0f);
    Check(aec.Process(nullptr, buf.data(), 8) == 0.0f, "空参考安全返回");
    Check(aec.Process(buf.data(), nullptr, 8) == 0.0f, "空信号安全返回");
    Check(aec.Process(buf.data(), buf.data(), 0) == 0.0f, "零长度安全返回");
  }

  // SetDelayMs 只记录与换算，不参与运算；换算错会让侧车按错的窗去取参考。
  {
    mesh_aec::EchoCanceller c;
    c.SetDelayMs(30, 48000);
    Check(c.delay_ms() == 30, "SetDelayMs 保存毫秒值");
    Check(c.delay_samples() == 1440, "SetDelayMs 按采样率换算样本数");
    c.SetDelayMs(-5, 48000);
    Check(c.delay_ms() == 0 && c.delay_samples() == 0, "负延迟归零");
    c.SetDelayMs(20, 0);
    Check(c.delay_samples() == 0, "采样率未知时不给样本数");
  }

  if (g_failures == 0) {
    std::printf("ALL AEC CHECKS PASSED\n");
    return 0;
  }
  std::printf("%d AEC CHECK(S) FAILED\n", g_failures);
  return 1;
}
