#pragma once

#include <cstdint>
#include <cstring>
#include <vector>

/// BGRA ⇄ NV12 的色彩转换（BT.601 limited range，和 Windows / Android 的
/// H.264 编码器默认口径一致）。
///
/// 刻意不依赖平台头文件：桌面侧车（Media Foundation 编码 / 解码）与 CI 的
/// g++ 算法测试共用同一份实现，避免「云端测的和真机跑的不是同一段代码」。
namespace mesh_video {

/// NV12 帧的板面尺寸：Y 与 UV 两块分开存放，UV 每 2×2 个 Y 共用一个。
struct Nv12Layout {
  int width = 0;
  int height = 0;
  size_t y_size = 0;
  size_t uv_size = 0;

  bool valid() const {
    return width > 0 && height > 0 && (width % 2) == 0 && (height % 2) == 0 &&
           y_size + uv_size > 0;
  }
};

/// 计算 NV12 板面尺寸；宽高非正或为奇数返回全 0（编码器普遍要求偶数）。
inline Nv12Layout Nv12LayoutOf(int width, int height) {
  Nv12Layout layout;
  if (width <= 0 || height <= 0 || (width % 2) != 0 || (height % 2) != 0) {
    return layout;
  }
  layout.width = width;
  layout.height = height;
  layout.y_size = static_cast<size_t>(width) * static_cast<size_t>(height);
  layout.uv_size = layout.y_size / 2;
  return layout;
}

inline uint8_t ClampByte(int value) {
  if (value < 0) return 0;
  if (value > 255) return 255;
  return static_cast<uint8_t>(value);
}

/// BGRA（每像素 4 字节，Blue / Green / Red / Alpha）转 NV12。
///
/// `src_stride` 是源每行字节数（DXGI 的 staging 纹理行对齐后常见 4 的倍数，
/// 且可能大于 width*4）；`dst` 至少要有 `y_size + uv_size` 字节。
/// 返回 false 表示入参不合法（尺寸非法 / 缓冲太小），调用方按失败处理。
inline bool BgraToNv12(const uint8_t* src, int src_stride, int width, int height,
                       uint8_t* dst, size_t dst_size) {
  const Nv12Layout layout = Nv12LayoutOf(width, height);
  if (layout.y_size == 0) return false;
  if (src == nullptr || dst == nullptr) return false;
  if (src_stride < width * 4) return false;
  if (dst_size < layout.y_size + layout.uv_size) return false;

  uint8_t* y_plane = dst;
  uint8_t* uv_plane = dst + layout.y_size;

  // Y：BT.601 limited range，整数近似（16 + 0.257R + 0.504G + 0.098B）。
  for (int y = 0; y < height; ++y) {
    const uint8_t* row = src + static_cast<size_t>(y) * src_stride;
    uint8_t* y_row = y_plane + static_cast<size_t>(y) * width;
    for (int x = 0; x < width; ++x) {
      const int b = row[x * 4 + 0];
      const int g = row[x * 4 + 1];
      const int r = row[x * 4 + 2];
      y_row[x] = ClampByte(
          ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
    }
  }

  // UV：每 2×2 取平均后按 BT.601 换算成 U / V，交错存成 U0 V0 U1 V1 …
  for (int y = 0; y < height; y += 2) {
    uint8_t* uv_row =
        uv_plane + static_cast<size_t>(y / 2) * static_cast<size_t>(width);
    const uint8_t* row0 = src + static_cast<size_t>(y) * src_stride;
    const uint8_t* row1 = row0 + src_stride;
    for (int x = 0; x < width; x += 2) {
      int r = 0, g = 0, b = 0;
      for (int dy = 0; dy < 2; ++dy) {
        const uint8_t* row = dy == 0 ? row0 : row1;
        for (int dx = 0; dx < 2; ++dx) {
          b += row[(x + dx) * 4 + 0];
          g += row[(x + dx) * 4 + 1];
          r += row[(x + dx) * 4 + 2];
        }
      }
      // 4 个像素求和后除 4：先除以 4 再换算，避免中间量溢出 16 位。
      b /= 4;
      g /= 4;
      r /= 4;
      const int u = ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128;
      const int v = ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128;
      uv_row[x] = ClampByte(u);
      uv_row[x + 1] = ClampByte(v);
    }
  }
  return true;
}

/// NV12 转 BGRA（目标每行 = width*4，不含额外 padding）。
///
/// 解码器输出的 NV12 常带对齐用的 `src_stride`，所以单独收一个 stride 参数。
inline bool Nv12ToBgra(const uint8_t* src, int src_stride, int width, int height,
                       uint8_t* dst, size_t dst_size) {
  const Nv12Layout layout = Nv12LayoutOf(width, height);
  if (layout.y_size == 0) return false;
  if (src == nullptr || dst == nullptr) return false;
  if (src_stride < width) return false;
  if (dst_size < static_cast<size_t>(width) * 4 * static_cast<size_t>(height)) {
    return false;
  }

  const uint8_t* y_plane = src;
  const uint8_t* uv_plane = src + layout.y_size;

  for (int y = 0; y < height; ++y) {
    const uint8_t* y_row = y_plane + static_cast<size_t>(y) * src_stride;
    const uint8_t* uv_row =
        uv_plane + static_cast<size_t>(y / 2) * src_stride;
    uint8_t* out_row =
        dst + static_cast<size_t>(y) * static_cast<size_t>(width) * 4;
    for (int x = 0; x < width; ++x) {
      const int c = y_row[x];
      const int u = uv_row[(x / 2) * 2 + 0] - 128;
      const int v = uv_row[(x / 2) * 2 + 1] - 128;
      // BT.601 limited range 的整数反变换（先放大 8 位再右移回来）。
      const int yy = (c - 16) * 298;
      const int r = (yy + 409 * v + 128) >> 8;
      const int g = (yy - 100 * u - 208 * v + 128) >> 8;
      const int b = (yy + 516 * u + 128) >> 8;
      out_row[x * 4 + 0] = ClampByte(b);
      out_row[x * 4 + 1] = ClampByte(g);
      out_row[x * 4 + 2] = ClampByte(r);
      out_row[x * 4 + 3] = 255;
    }
  }
  return true;
}

/// BGRA 缩放（面积平均，整数边界）后转 NV12。
///
/// 屏幕投屏的源分辨率（可能 1920×1080）和上行分辨率（默认 960 长边）不同，
/// 缩放质量直接决定手机上文字能不能看清，所以这里用面积平均而不是最近邻。
/// `scratch` 可复用调用方的缓冲，避免每帧分配；不传则内部临时分配。
inline bool ScaleBgraToNv12(const uint8_t* src, int src_stride, int src_w,
                            int src_h, int dst_w, int dst_h, uint8_t* dst,
                            size_t dst_size,
                            std::vector<uint8_t>* scratch = nullptr) {
  const Nv12Layout layout = Nv12LayoutOf(dst_w, dst_h);
  if (layout.y_size == 0) return false;
  if (src == nullptr || dst == nullptr) return false;
  if (src_stride < src_w * 4) return false;
  if (src_w <= 0 || src_h <= 0) return false;
  if (dst_size < layout.y_size + layout.uv_size) return false;

  const size_t need = static_cast<size_t>(dst_w) * 4 * static_cast<size_t>(dst_h);
  std::vector<uint8_t> local;
  std::vector<uint8_t>* buf = scratch;
  if (buf == nullptr) buf = &local;
  buf->resize(need);
  uint8_t* scaled = buf->data();

  for (int dy = 0; dy < dst_h; ++dy) {
    // 目标行的源行区间 [y0, y1)，至少一行、至少一个像素。
    int y0 = static_cast<int>(static_cast<int64_t>(dy) * src_h / dst_h);
    int y1 = static_cast<int>(static_cast<int64_t>(dy + 1) * src_h / dst_h);
    if (y1 <= y0) y1 = y0 + 1;
    if (y1 > src_h) y1 = src_h;
    uint8_t* out_row = scaled + static_cast<size_t>(dy) * dst_w * 4;
    for (int dx = 0; dx < dst_w; ++dx) {
      int x0 = static_cast<int>(static_cast<int64_t>(dx) * src_w / dst_w);
      int x1 = static_cast<int>(static_cast<int64_t>(dx + 1) * src_w / dst_w);
      if (x1 <= x0) x1 = x0 + 1;
      if (x1 > src_w) x1 = src_w;
      int64_t sum_b = 0, sum_g = 0, sum_r = 0;
      for (int sy = y0; sy < y1; ++sy) {
        const uint8_t* row = src + static_cast<size_t>(sy) * src_stride;
        for (int sx = x0; sx < x1; ++sx) {
          sum_b += row[sx * 4 + 0];
          sum_g += row[sx * 4 + 1];
          sum_r += row[sx * 4 + 2];
        }
      }
      const int64_t count = static_cast<int64_t>(y1 - y0) * (x1 - x0);
      out_row[dx * 4 + 0] = static_cast<uint8_t>(sum_b / count);
      out_row[dx * 4 + 1] = static_cast<uint8_t>(sum_g / count);
      out_row[dx * 4 + 2] = static_cast<uint8_t>(sum_r / count);
      out_row[dx * 4 + 3] = 255;
    }
  }
  return BgraToNv12(scaled, dst_w * 4, dst_w, dst_h, dst, dst_size);
}

}  // namespace mesh_video
