// 视频帧口径算法测试：尺寸等比缩放（长边上限 / 偶数对齐）与上行节流判定。
// 与桌面侧车共用 apps/desktop/windows/runner/video_frame_util.h。
#include <cstdio>
#include <cstdlib>

#include "video_frame_util.h"

using mesh_video::FitWithin;
using mesh_video::FrameSize;
using mesh_video::ShouldEmitFrame;

static int g_failed = 0;

static void ExpectTrue(bool cond, const char* what) {
  if (!cond) {
    std::printf("FAIL: %s\n", what);
    ++g_failed;
  }
}

static void ExpectSize(FrameSize got, int w, int h, const char* what) {
  if (got.width != w || got.height != h) {
    std::printf("FAIL: %s (got %dx%d, want %dx%d)\n", what, got.width,
                got.height, w, h);
    ++g_failed;
  }
}

int main() {
  // 1. 长边已在限制内：只做偶数对齐，不放大。
  ExpectSize(FitWithin(1920, 1080, 1920), 1920, 1080, "1920x1080 限制 1920");
  // 2. 奇数尺寸向下取偶。
  ExpectSize(FitWithin(1921, 1081, 1920), 1920, 1080, "奇数尺寸取偶");
  // 3. 4K 缩到长边 960。
  ExpectSize(FitWithin(3840, 2160, 960), 960, 540, "3840x2160 → 960x540");
  // 4. 竖屏按高度为长边缩。
  ExpectSize(FitWithin(1080, 1920, 960), 540, 960, "竖屏 1080x1920 → 540x960");
  // 5. 超宽比例不会被压成 0。
  ExpectTrue(FitWithin(3440, 100, 960).height >= 2, "超宽比例高度不小于 2");
  ExpectSize(FitWithin(3440, 100, 960), 960, 26, "3440x100 → 960x26");
  // 6. 非法输入全 0。
  ExpectSize(FitWithin(0, 1080, 960), 0, 0, "宽 0 非法");
  ExpectSize(FitWithin(1920, 0, 960), 0, 0, "高 0 非法");
  ExpectSize(FitWithin(1920, 1080, 0), 0, 0, "上限 0 非法");
  ExpectSize(FitWithin(-1920, 1080, 960), 0, 0, "负宽非法");
  // 7. 极小尺寸不塌成 0。
  const FrameSize tiny = FitWithin(1, 1, 960);
  ExpectTrue(tiny.width >= 2 && tiny.height >= 2, "1x1 不小于 2x2");

  // 8. 节流：间隔不足丢帧。
  ExpectTrue(!ShouldEmitFrame(1000, 1050, 100), "距上一帧 50ms 应丢");
  ExpectTrue(ShouldEmitFrame(1000, 1100, 100), "恰好 100ms 应发");
  ExpectTrue(ShouldEmitFrame(1000, 1200, 100), "超过 100ms 应发");
  // 9. last=0 表示「还没发过」，但节流仍按时间差判：5ms 内应丢，满 100ms 才发。
  ExpectTrue(!ShouldEmitFrame(0, 5, 100), "last=0 且差 5ms 应丢");
  ExpectTrue(ShouldEmitFrame(0, 100, 100), "last=0 且差 100ms 应发");
  // 10. 时间戳回绕视为可发。
  ExpectTrue(ShouldEmitFrame(5000, 3, 100), "时间戳归零后可发");
  // 11. 间隔配 0 或负：不节流。
  ExpectTrue(ShouldEmitFrame(1000, 1000, 0), "间隔 0 不节流");
  ExpectTrue(ShouldEmitFrame(1000, 1000, -5), "负间隔不节流");

  if (g_failed == 0) {
    std::printf("video_frame_util_test: all assertions passed\n");
    return 0;
  }
  std::printf("video_frame_util_test: %d failure(s)\n", g_failed);
  return 1;
}
