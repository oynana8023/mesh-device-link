#pragma once

#include <cstdint>

/// 视频帧公共口径：目标尺寸缩放与上行节流。
///
/// 刻意不依赖任何平台头文件——桌面侧车（DXGI 采集）与 CI 的 g++ 算法测试
/// 共用同一份实现，避免「云端测的和真机跑的不是同一段代码」。
namespace mesh_video {

struct FrameSize {
  int width = 0;
  int height = 0;
};

/// 把 src 等比缩进 max_long_side（长边上限），宽高都取偶数（部分编码器要求）。
/// 非法输入（非正数）返回 {0, 0}；缩放后最小不低于 2。
inline FrameSize FitWithin(int src_width, int src_height, int max_long_side) {
  if (src_width <= 0 || src_height <= 0 || max_long_side <= 0) {
    return FrameSize{0, 0};
  }
  const int long_side = src_width > src_height ? src_width : src_height;
  if (long_side <= max_long_side) {
    int even_w = (src_width / 2) * 2;
    int even_h = (src_height / 2) * 2;
    if (even_w < 2) even_w = 2;
    if (even_h < 2) even_h = 2;
    return FrameSize{even_w, even_h};
  }
  const double scale =
      static_cast<double>(max_long_side) / static_cast<double>(long_side);
  int scaled_w = static_cast<int>(static_cast<double>(src_width) * scale);
  int scaled_h = static_cast<int>(static_cast<double>(src_height) * scale);
  scaled_w = (scaled_w / 2) * 2;
  scaled_h = (scaled_h / 2) * 2;
  if (scaled_w < 2) scaled_w = 2;
  if (scaled_h < 2) scaled_h = 2;
  return FrameSize{scaled_w, scaled_h};
}

/// 是否允许上行这一帧：距上一帧不足 min_interval_ms 直接丢，节省带宽与编码。
/// 时间戳回绕（now < last，例如采集重启后归零）视为可以上行。
inline bool ShouldEmitFrame(long long last_ms, long long now_ms, int min_interval_ms) {
  if (min_interval_ms <= 0) return true;
  if (now_ms < last_ms) return true;
  return (now_ms - last_ms) >= static_cast<long long>(min_interval_ms);
}

}  // namespace mesh_video
