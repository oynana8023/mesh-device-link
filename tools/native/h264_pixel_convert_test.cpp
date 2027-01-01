// H.264 像素格式转换测试：BGRA ⇄ NV12（BT.601 limited range）。
// 与桌面侧车共用 apps/desktop/windows/runner/h264_pixel_convert.h。
#include <cstdio>
#include <cstdlib>
#include <vector>

#include "h264_pixel_convert.h"

using mesh_video::BgraToNv12;
using mesh_video::Nv12LayoutOf;
using mesh_video::Nv12ToBgra;

static int g_failed = 0;

static void ExpectTrue(bool cond, const char* what) {
  if (!cond) {
    std::printf("FAIL: %s\n", what);
    ++g_failed;
  }
}

static void ExpectNear(int actual, int expected, int tolerance,
                       const char* what) {
  const int diff = actual - expected;
  if (diff > tolerance || diff < -tolerance) {
    std::printf("FAIL: %s（实际 %d，期望 %d ±%d）\n", what, actual, expected,
                tolerance);
    ++g_failed;
  }
}

// 造一张 width×height 的 BGRA 图，每行带 stride padding。
static std::vector<uint8_t> MakeBgra(int width, int height, int stride,
                                     uint8_t b, uint8_t g, uint8_t r) {
  std::vector<uint8_t> buf(static_cast<size_t>(stride) * height, 0x7F);
  for (int y = 0; y < height; ++y) {
    uint8_t* row = buf.data() + static_cast<size_t>(y) * stride;
    for (int x = 0; x < width; ++x) {
      row[x * 4 + 0] = b;
      row[x * 4 + 1] = g;
      row[x * 4 + 2] = r;
      row[x * 4 + 3] = 255;
    }
  }
  return buf;
}

int main() {
  // --- NV12 板面尺寸 ---
  auto layout = Nv12LayoutOf(4, 2);
  ExpectTrue(layout.valid(), "4x2 应有效");
  ExpectTrue(layout.y_size == 8, "4x2 的 Y 面 8 字节");
  ExpectTrue(layout.uv_size == 4, "4x2 的 UV 面 4 字节");

  ExpectTrue(!Nv12LayoutOf(0, 2).valid(), "宽 0 无效");
  ExpectTrue(!Nv12LayoutOf(3, 2).valid(), "奇数宽无效");
  ExpectTrue(!Nv12LayoutOf(2, 3).valid(), "奇数高无效");

  // --- BGRA → NV12：纯黑 ---
  {
    const int w = 4, h = 2;
    const int stride = w * 4 + 8;  // 故意带 8 字节行尾 padding
    auto bgra = MakeBgra(w, h, stride, 0, 0, 0);
    auto l = Nv12LayoutOf(w, h);
    std::vector<uint8_t> nv12(l.y_size + l.uv_size, 0);
    ExpectTrue(BgraToNv12(bgra.data(), stride, w, h, nv12.data(), nv12.size()),
               "纯黑转换应成功");
    // 纯黑在 limited range 里是 Y=16、U/V=128。
    ExpectTrue(nv12[0] == 16, "纯黑 Y 应为 16");
    ExpectTrue(nv12[l.y_size] == 128, "纯黑 U 应为 128");
    ExpectTrue(nv12[l.y_size + 1] == 128, "纯黑 V 应为 128");
  }

  // --- BGRA → NV12：纯白 ---
  {
    const int w = 4, h = 2;
    auto bgra = MakeBgra(w, h, w * 4, 255, 255, 255);
    auto l = Nv12LayoutOf(w, h);
    std::vector<uint8_t> nv12(l.y_size + l.uv_size, 0);
    ExpectTrue(BgraToNv12(bgra.data(), w * 4, w, h, nv12.data(), nv12.size()),
               "纯白转换应成功");
    ExpectTrue(nv12[0] == 235, "纯白 Y 应为 235");
  }

  // --- BGRA → NV12：纯红 / 纯绿 / 纯蓝 的 YUV 分量方向 ---
  {
    const int w = 2, h = 2;
    auto red = MakeBgra(w, h, w * 4, 0, 0, 255);
    auto green = MakeBgra(w, h, w * 4, 0, 255, 0);
    auto blue = MakeBgra(w, h, w * 4, 255, 0, 0);
    auto l = Nv12LayoutOf(w, h);
    std::vector<uint8_t> nr(l.y_size + l.uv_size), ng(nr), nb(nr);
    ExpectTrue(BgraToNv12(red.data(), w * 4, w, h, nr.data(), nr.size()),
               "纯红转换成功");
    ExpectTrue(BgraToNv12(green.data(), w * 4, w, h, ng.data(), ng.size()),
               "纯绿转换成功");
    ExpectTrue(BgraToNv12(blue.data(), w * 4, w, h, nb.data(), nb.size()),
               "纯蓝转换成功");
    // 红的 Y 约 82，绿约 145，蓝约 41。
    ExpectNear(nr[0], 82, 6, "纯红 Y");
    ExpectNear(ng[0], 145, 6, "纯绿 Y");
    ExpectNear(nb[0], 41, 6, "纯蓝 Y");
    // 红的 V 明显大于 128，绿的 V 明显小于 128，蓝的 U 明显大于 128。
    ExpectTrue(nr[l.y_size + 1] > 200, "纯红 V 应偏高");
    ExpectTrue(ng[l.y_size + 1] < 100, "纯绿 V 应偏低");
    ExpectTrue(nb[l.y_size] > 200, "纯蓝 U 应偏高");
  }

  // --- 入参不合法 ---
  {
    auto l = Nv12LayoutOf(4, 2);
    std::vector<uint8_t> nv12(l.y_size + l.uv_size, 0);
    std::vector<uint8_t> small(4, 0);
    ExpectTrue(!BgraToNv12(small.data(), 8, 4, 2, nv12.data(), nv12.size()),
               "行 stride 小于 width*4 应失败");
    ExpectTrue(!BgraToNv12(small.data(), 16, 4, 2, nv12.data(), 4),
               "目标缓冲太小应失败");
    ExpectTrue(!BgraToNv12(nullptr, 16, 4, 2, nv12.data(), nv12.size()),
               "空源应失败");
    ExpectTrue(!Nv12ToBgra(nv12.data(), 4, 4, 2, small.data(), 4),
               "NV12→BGRA 目标太小应失败");
    ExpectTrue(!Nv12ToBgra(nv12.data(), 2, 4, 2, nullptr, 4), "空目标应失败");
  }

  // --- 往返：BGRA → NV12 → BGRA 的误差应在有限范围内 ---
  {
    const int w = 8, h = 4;
    auto bgra = MakeBgra(w, h, w * 4, 40, 120, 200);
    auto l = Nv12LayoutOf(w, h);
    std::vector<uint8_t> nv12(l.y_size + l.uv_size, 0);
    ExpectTrue(BgraToNv12(bgra.data(), w * 4, w, h, nv12.data(), nv12.size()),
               "往返用转换成功");
    std::vector<uint8_t> back(static_cast<size_t>(w) * 4 * h, 0);
    ExpectTrue(Nv12ToBgra(nv12.data(), w, w, h, back.data(), back.size()),
               "NV12→BGRA 成功");
    // 颜色空间往返必然有损：允许每通道 ±8 的偏差。
    ExpectNear(back[0], 40, 8, "往返 B");
    ExpectNear(back[1], 120, 8, "往返 G");
    ExpectNear(back[2], 200, 8, "往返 R");
    ExpectTrue(back[3] == 255, "往返 Alpha 应为 255");
  }

  // --- NV12 带行 padding 的解码（解码器输出常见对齐）---
  {
    const int w = 4, h = 2;
    const int stride = 16;  // 比 width 大，模拟对齐
    auto l = Nv12LayoutOf(w, h);
    std::vector<uint8_t> nv12(l.y_size + l.uv_size + static_cast<size_t>(stride), 0);
    // 全部填成「纯黑」的 NV12 值。
    for (int y = 0; y < h; ++y) {
      for (int x = 0; x < w; ++x) nv12[y * stride + x] = 16;
    }
    for (int y = 0; y < h / 2; ++y) {
      for (int x = 0; x < w; ++x) nv12[l.y_size + y * stride + x] = 128;
    }
    std::vector<uint8_t> bgra(static_cast<size_t>(w) * 4 * h, 0);
    ExpectTrue(Nv12ToBgra(nv12.data(), stride, w, h, bgra.data(), bgra.size()),
               "带 padding 的 NV12 解码成功");
    ExpectNear(bgra[0], 0, 2, "纯黑 B");
    ExpectNear(bgra[1], 0, 2, "纯黑 G");
    ExpectNear(bgra[2], 0, 2, "纯黑 R");
  }

  // --- 缩放后转 NV12：2×1 平均，保证缩小时不丢亮度 ---
  {
    const int src_w = 4, src_h = 2, dst_w = 2, dst_h = 2;
    // 左半黑、右半白：缩小后应得到「灰」而不是纯黑/纯白。
    auto bgra = MakeBgra(src_w, src_h, src_w * 4, 0, 0, 0);
    for (int y = 0; y < src_h; ++y) {
      uint8_t* row = bgra.data() + static_cast<size_t>(y) * src_w * 4;
      row[2 * 4 + 0] = 255;
      row[2 * 4 + 1] = 255;
      row[2 * 4 + 2] = 255;
      row[3 * 4 + 0] = 255;
      row[3 * 4 + 1] = 255;
      row[3 * 4 + 2] = 255;
    }
    auto l = Nv12LayoutOf(dst_w, dst_h);
    std::vector<uint8_t> out(l.y_size + l.uv_size, 0);
    ExpectTrue(mesh_video::ScaleBgraToNv12(bgra.data(), src_w * 4, src_w, src_h,
                                           dst_w, dst_h, out.data(), out.size()),
               "缩放转换成功");
    // 目标第一行两个像素：全黑 → Y≈16，全白 → Y≈235。
    ExpectNear(out[0], 16, 1, "缩放后左像素为黑");
    ExpectNear(out[1], 235, 1, "缩放后右像素为白");
  }
  {
    // 4×4 全灰缩到 2×2：四个目标像素都应接近同一个灰。
    const int src_w = 4, src_h = 4, dst_w = 2, dst_h = 2;
    auto bgra = MakeBgra(src_w, src_h, src_w * 4, 128, 128, 128);
    auto l = Nv12LayoutOf(dst_w, dst_h);
    std::vector<uint8_t> out(l.y_size + l.uv_size, 0);
    ExpectTrue(mesh_video::ScaleBgraToNv12(bgra.data(), src_w * 4, src_w, src_h,
                                           dst_w, dst_h, out.data(), out.size()),
               "等尺寸缩灰转换成功");
    // BT.601 limited range 下 RGB(128,128,128) 对应 Y≈126。
    for (int i = 0; i < 4; ++i) {
      ExpectNear(out[i], 126, 1, "灰块每个目标像素一致");
    }
  }
  {
    // 缩放到奇数尺寸应被拒绝（编码器要求偶数）。
    std::vector<uint8_t> src(16 * 4, 0);
    std::vector<uint8_t> out(64, 0);
    ExpectTrue(!mesh_video::ScaleBgraToNv12(src.data(), 16, 4, 1, 3, 1, out.data(),
                                            out.size()),
               "奇数目标宽应失败");
  }

  if (g_failed == 0) {
    std::printf("h264_pixel_convert_test: 全部通过\n");
    return 0;
  }
  std::printf("h264_pixel_convert_test: %d 项失败\n", g_failed);
  return 1;
}
