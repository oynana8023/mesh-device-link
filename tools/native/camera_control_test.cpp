// 摄像头硬件控制的纯算术断言（Linux 可跑）：曝光 log2(秒) 换算 + 对焦量程归一。
//
// 云端编不了 Windows 侧车，但这两段换算最容易算错（把毫秒当秒、漏夹量程、
// 屈光度方向搞反），所以抽成 inline 纯函数在这里钉住。
#include <cstdio>

#include "camera_capture.h"

namespace {

int g_failures = 0;

void Check(bool ok, const char* what) {
  if (!ok) {
    std::printf("FAIL: %s\n", what);
    ++g_failures;
  }
}

}  // namespace

int main() {
  using mesh_camera::CameraExposureRawValue;
  using mesh_camera::CameraFocusRawValue;

  // 曝光：DirectShow 值是 log2(秒)。15 ms = 0.015 s → log2 ≈ -6.06 → -6。
  Check(CameraExposureRawValue(15, false, 0, 0) == -6, "15ms -> -6");
  // 1 ms = 0.001 s → log2 ≈ -9.97 → -10。
  Check(CameraExposureRawValue(1, false, 0, 0) == -10, "1ms -> -10");
  // 200 ms = 0.2 s → log2 ≈ -2.32 → -2。
  Check(CameraExposureRawValue(200, false, 0, 0) == -2, "200ms -> -2");
  // 超过 200 ms 先夹到 200 再换算，不会掉到 -1 以下的错误档位。
  Check(CameraExposureRawValue(5000, false, 0, 0) == -2, "5000ms clamps to 200ms");
  // 小于 1 ms 夹到 1 ms。
  Check(CameraExposureRawValue(0, false, 0, 0) == -10, "0ms clamps to 1ms");
  // 负数输入同样夹住，不产生 NaN / 越界。
  Check(CameraExposureRawValue(-5, false, 0, 0) == -10, "negative clamps to 1ms");

  // 量程夹取：驱动只给到 -6..0 时，15 ms 的 -6 正好在下限上。
  Check(CameraExposureRawValue(15, true, -6, 0) == -6, "exposure clamped to -6");
  // 驱动量程只到 -4 时，-6 被抬到 -4（否则驱动会拒绝或画面全黑）。
  Check(CameraExposureRawValue(15, true, -4, 0) == -4, "exposure raised to -4");
  // 量程整体偏正（-1..5）时，-6 抬到 -1。
  Check(CameraExposureRawValue(15, true, -1, 5) == -1, "exposure raised to -1");

  // 对焦：屈光度 0 → 量程下限，10 → 量程上限，5 → 中点。
  Check(CameraFocusRawValue(0.0, true, 0, 250) == 0, "dip 0 -> min");
  Check(CameraFocusRawValue(10.0, true, 0, 250) == 250, "dip 10 -> max");
  Check(CameraFocusRawValue(5.0, true, 0, 250) == 125, "dip 5 -> mid");
  // 越界屈光度夹住，不越出设备量程。
  Check(CameraFocusRawValue(99.0, true, 0, 250) == 250, "dip 99 clamps to max");
  Check(CameraFocusRawValue(-3.0, true, 0, 250) == 0, "negative dip clamps to min");
  // 量程不是从 0 起（例如 20..200）时按 span 落点，不是按绝对 250。
  Check(CameraFocusRawValue(0.0, true, 20, 200) == 20, "dip 0 -> min 20");
  Check(CameraFocusRawValue(10.0, true, 20, 200) == 200, "dip 10 -> max 200");
  Check(CameraFocusRawValue(5.0, true, 20, 200) == 110, "dip 5 -> 110");
  // 拿不到量程（或量程退化）时按常见 0..250 归一。
  Check(CameraFocusRawValue(10.0, false, 0, 0) == 250, "no range -> 250 scale");
  Check(CameraFocusRawValue(5.0, false, 5, 5) == 125, "degenerate range -> 250 scale");

  if (g_failures == 0) {
    std::printf("ALL CAMERA CONTROL CHECKS PASSED\n");
    return 0;
  }
  std::printf("%d camera control check(s) failed\n", g_failures);
  return 1;
}
