#include "desktop_capture.h"

#include <atomic>
#include <chrono>
#include <future>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

#include "h264_encoder.h"
#include "jpeg_encoder.h"
#include "video_frame_util.h"

#ifndef _WIN32

// 云端 Linux 只做静态检查：没有 DXGI / WIC，保留同签名空实现，启动一律报错，
// 不伪造可运行采集。

namespace mesh_capture {

bool StartDesktopCapture(const DesktopCaptureOptions& options,
                         DesktopFrameCallback on_frame, std::string* error) {
  (void)options;
  (void)on_frame;
  if (error != nullptr) {
    *error = "桌面采集仅支持 Windows";
  }
  return false;
}

void SetDesktopCaptureQuality(int jpeg_quality, int min_interval_ms) {}

void StopDesktopCapture() {}

bool DesktopCaptureRunning() { return false; }

int DesktopCaptureFrameCount() { return 0; }

int DesktopCaptureErrorCount() { return 0; }

std::string DesktopCaptureLastError() { return "桌面采集仅支持 Windows"; }

std::string DesktopCaptureMode() { return std::string(); }

int DesktopOutputCount() { return 0; }

std::string DesktopOutputGeometry(int index) {
  (void)index;
  return std::string();
}

bool DesktopCaptureH264Active() { return false; }

std::string DesktopCaptureH264Status() { return "桌面采集仅支持 Windows"; }

bool RequestDesktopCaptureKeyFrame() { return false; }

}  // namespace mesh_capture

#else

#include <windows.h>

#include <d3d11.h>
#include <ocidl.h>
#include <dxgi1_2.h>
#include <wincodec.h>

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace mesh_capture {
namespace {

/// 采集器的单例状态：线程句柄 + 计数 + 最近错误。
struct DesktopCaptureState {
  std::thread worker;
  std::atomic<bool> running{false};
  std::atomic<bool> stop_requested{false};
  std::atomic<int> frames{0};
  std::atomic<int> errors{0};
  std::mutex error_mutex;
  std::string last_error;
  std::mutex mode_mutex;
  std::string mode;  // "dxgi" / "gdi" / 空
  // 运行期可热调的两个旋钮：JPEG 质量 / 最小帧间隔。采集循环每一帧都读它们，
  // 因此接收端下发新画质后下一帧即可生效，不需要重开会话（重开会有黑屏空档）。
  std::atomic<int> jpeg_quality{60};
  std::atomic<int> min_interval_ms{100};
  // H.264 上行状态：是否在用 + 一句话说明（进诊断日志）。
  std::atomic<bool> h264_active{false};
  std::atomic<bool> keyframe_requested{false};
  std::mutex h264_mutex;
  std::string h264_status{"未启用"};
};

/// 枚举全部显示器的屏幕矩形，按虚拟屏左边界从左到右排序——序号即「第几块屏」，
/// 与用户看得见的排列顺序一致，不依赖 HMONITOR 句柄顺序。
std::vector<RECT> EnumerateMonitorRects() {
  std::vector<RECT> monitors;
  EnumDisplayMonitors(
      nullptr, nullptr,
      [](HMONITOR, HDC, LPRECT rect, LPARAM data) -> BOOL {
        if (rect != nullptr && data != 0) {
          auto* out = reinterpret_cast<std::vector<RECT>*>(data);
          out->push_back(*rect);
        }
        return TRUE;
      },
      reinterpret_cast<LPARAM>(&monitors));
  std::sort(monitors.begin(), monitors.end(),
            [](const RECT& a, const RECT& b) { return a.left < b.left; });
  return monitors;
}

DesktopCaptureState& State() {
  static DesktopCaptureState state;
  return state;
}

int LiveJpegQuality() { return State().jpeg_quality.load(); }

int LiveIntervalMs() { return State().min_interval_ms.load(); }

void SetLastError(const std::string& message) {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  state.last_error = message;
}

void ClearLastError() {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  state.last_error.clear();
}

void SetH264Status(const std::string& status, bool active) {
  DesktopCaptureState& state = State();
  {
    std::lock_guard<std::mutex> guard(state.h264_mutex);
    state.h264_status = status;
  }
  state.h264_active.store(active);
}

std::string GetH264Status() {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.h264_mutex);
  return state.h264_status;
}

void SetMode(const std::string& mode) {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.mode_mutex);
  state.mode = mode;
}

std::string DescribeHresult(const char* what, HRESULT hr) {
  char buffer[64] = {0};
  std::snprintf(buffer, sizeof(buffer), "0x%08lX",
                static_cast<unsigned long>(hr));
  return std::string(what) + "（HRESULT " + buffer + "）";
}

template <typename T>
void Release(T** pointer) {
  if (pointer != nullptr && *pointer != nullptr) {
    (*pointer)->Release();
    *pointer = nullptr;
  }
}

/// 采集线程内初始化 MTA；离开作用域自动反初始化。
class ComScope {
 public:
  ComScope() : hr_(CoInitializeEx(nullptr, COINIT_MULTITHREADED)) {}
  ~ComScope() {
    if (SUCCEEDED(hr_)) {
      CoUninitialize();
    }
  }
  ComScope(const ComScope&) = delete;
  ComScope& operator=(const ComScope&) = delete;

  bool ok() const { return SUCCEEDED(hr_); }

 private:
  HRESULT hr_;
};

/// 采集线程的完整生命周期：建设备 → 复制会话 → 逐帧取图 → 编码 → 回调。
class CaptureWorker {
 public:
  CaptureWorker(DesktopCaptureOptions options, DesktopFrameCallback on_frame,
                std::shared_ptr<std::promise<bool>> ready)
      : options_(options),
        on_frame_(std::move(on_frame)),
        ready_(std::move(ready)) {}

  void Run() {
    ComScope com;
    if (!com.ok()) {
      Fail("采集线程 COM 初始化失败");
      return;
    }

    // 先试 DXGI 桌面复制（Win8+）；老系统 / RDP / 独占全屏下复制会话建不起来时，
    // 退化到 GDI BitBlt——慢一些但 Win7 也能用，宁可降级也不整个功能不可用。
    if (OpenDuplication() && CreateStaging()) {
      SetMode("dxgi");
      dxgi_ready_ = true;
    } else {
      CleanupDuplication();
      std::string gdi_error;
      if (!OpenGdi(&gdi_error)) {
        const std::string dxgi_error = DesktopCaptureLastError();
        Fail("桌面采集初始化失败（DXGI: " +
             (dxgi_error.empty() ? std::string("不可用") : dxgi_error) +
             "；GDI: " + gdi_error + "）");
        Cleanup();
        State().running.store(false);
        return;
      }
      SetMode("gdi");
    }

    SetLastError(std::string());
    Notify(true);

    while (!State().stop_requested.load()) {
      if (dxgi_ready_) {
        PumpOnce();
      } else {
        PumpOnceGdi();
      }
    }

    Cleanup();
    State().running.store(false);
  }

 private:
  void Notify(bool ok) {
    if (ready_ != nullptr) {
      ready_->set_value(ok);
      ready_.reset();
    }
  }

  void Fail(const std::string& message) {
    SetLastError(message);
    Notify(false);
    State().running.store(false);
  }

  bool OpenDuplication() {
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    D3D_FEATURE_LEVEL level = D3D_FEATURE_LEVEL_11_0;
    HRESULT hr = D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags, nullptr, 0,
        D3D11_SDK_VERSION, &device_, &level, &context_);
    if (FAILED(hr) || device_ == nullptr) {
      SetLastError(DescribeHresult("D3D11 设备创建失败", hr));
      return false;
    }

    IDXGIDevice* dxgi_device = nullptr;
    hr = device_->QueryInterface(IID_PPV_ARGS(&dxgi_device));
    if (FAILED(hr) || dxgi_device == nullptr) {
      SetLastError(DescribeHresult("查询 DXGI 设备失败", hr));
      return false;
    }
    hr = dxgi_device->GetAdapter(&adapter_);
    dxgi_device->Release();
    if (FAILED(hr) || adapter_ == nullptr) {
      SetLastError(DescribeHresult("获取显示适配器失败", hr));
      return false;
    }

    // 多屏：monitorIndex 指到第几块屏（0 起）；缺省 -1 走第一块。
    const UINT output_index =
        options_.monitor_index > 0 ? static_cast<UINT>(options_.monitor_index)
                                   : 0u;
    hr = adapter_->EnumOutputs(output_index, &output_);
    if (FAILED(hr) || output_ == nullptr) {
      SetLastError(DescribeHresult("没有可用的显示输出（EnumOutputs）", hr));
      return false;
    }
    DXGI_OUTPUT_DESC output_desc = {};
    if (SUCCEEDED(output_->GetDesc(&output_desc))) {
      origin_x_ = output_desc.DesktopCoordinates.left;
      origin_y_ = output_desc.DesktopCoordinates.top;
    }

    IDXGIOutput1* output1 = nullptr;
    hr = output_->QueryInterface(IID_PPV_ARGS(&output1));
    if (FAILED(hr) || output1 == nullptr) {
      SetLastError(DescribeHresult("显示输出不支持桌面复制（需 Win8+）", hr));
      return false;
    }
    hr = output1->DuplicateOutput(device_, &duplication_);
    output1->Release();
    if (FAILED(hr) || duplication_ == nullptr) {
      // DXGI_ERROR_NOT_CURRENTLY_AVAILABLE：已有别的程序（含本程序另一实例）在复制。
      SetLastError(DescribeHresult("建立桌面复制会话失败", hr));
      return false;
    }
    return true;
  }

  /// 用一次真实取帧拿到桌面纹理的真实尺寸与格式，再建对应 staging 纹理。
  bool CreateStaging() {
    DXGI_OUTDUPL_FRAME_INFO info = {};
    IDXGIResource* resource = nullptr;
    HRESULT hr = duplication_->AcquireNextFrame(1000, &info, &resource);
    if (FAILED(hr) || resource == nullptr) {
      SetLastError(DescribeHresult("首次取帧失败（可能处于锁屏 / 无桌面）", hr));
      return false;
    }

    ID3D11Texture2D* desktop = nullptr;
    hr = resource->QueryInterface(IID_PPV_ARGS(&desktop));
    resource->Release();
    duplication_->ReleaseFrame();
    if (FAILED(hr) || desktop == nullptr) {
      SetLastError(DescribeHresult("取桌面纹理失败", hr));
      return false;
    }

    D3D11_TEXTURE2D_DESC desc = {};
    desktop->GetDesc(&desc);
    desktop->Release();
    width_ = static_cast<int>(desc.Width);
    height_ = static_cast<int>(desc.Height);
    if (width_ <= 0 || height_ <= 0) {
      SetLastError("桌面尺寸无效");
      return false;
    }

    D3D11_TEXTURE2D_DESC staging_desc = {};
    staging_desc.Width = desc.Width;
    staging_desc.Height = desc.Height;
    staging_desc.MipLevels = 1;
    staging_desc.ArraySize = 1;
    staging_desc.Format = desc.Format;
    staging_desc.SampleDesc.Count = 1;
    staging_desc.Usage = D3D11_USAGE_STAGING;
    staging_desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    hr = device_->CreateTexture2D(&staging_desc, nullptr, &staging_);
    if (FAILED(hr) || staging_ == nullptr) {
      SetLastError(DescribeHresult("创建回读纹理失败", hr));
      return false;
    }
    row_bytes_ = width_ * 4;
    pixels_.resize(static_cast<size_t>(row_bytes_) *
                   static_cast<size_t>(height_));
    return true;
  }

  void PumpOnce() {
    DXGI_OUTDUPL_FRAME_INFO info = {};
    IDXGIResource* resource = nullptr;
    HRESULT hr = duplication_->AcquireNextFrame(16, &info, &resource);
    if (hr == DXGI_ERROR_WAIT_TIMEOUT) {
      return;  // 无新帧，属正常空转。
    }
    if (FAILED(hr) || resource == nullptr) {
      if (hr == DXGI_ERROR_ACCESS_LOST) {
        // 分辨率切换 / 显示器热插拔 / 会话切换：本次采集只能结束，由上层重启。
        SetLastError("桌面复制会话已失效（DXGI_ERROR_ACCESS_LOST）");
        State().errors.fetch_add(1);
        State().stop_requested.store(true);
        return;
      }
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("取帧失败", hr));
      if (resource != nullptr) {
        duplication_->ReleaseFrame();
      }
      return;
    }

    // 只有指针移动时 LastPresentTime 为 0；没有新画面就不编不传，省 CPU 与带宽。
    const bool has_new_frame = info.LastPresentTime.QuadPart != 0;
    if (has_new_frame) {
      const long long now_ms = NowMs();
      if (mesh_video::ShouldEmitFrame(last_emit_ms_, now_ms,
                                      LiveIntervalMs())) {
        if (GrabAndEncode(resource)) {
          last_emit_ms_ = now_ms;
        }
      }
    }
    duplication_->ReleaseFrame();
  }

  /// 把刚刚取到的桌面纹理拷到 staging、回读成紧凑 BGRA，再编码成 JPEG 回调出去。
  bool GrabAndEncode(IDXGIResource* resource) {
    ID3D11Texture2D* desktop = nullptr;
    HRESULT hr = resource->QueryInterface(IID_PPV_ARGS(&desktop));
    if (FAILED(hr) || desktop == nullptr) {
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("取桌面纹理失败", hr));
      return false;
    }

    context_->CopyResource(staging_, desktop);
    desktop->Release();

    D3D11_MAPPED_SUBRESOURCE mapped = {};
    hr = context_->Map(staging_, 0, D3D11_MAP_READ, 0, &mapped);
    if (FAILED(hr) || mapped.pData == nullptr) {
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("回读桌面像素失败", hr));
      return false;
    }
    const BYTE* source = static_cast<const BYTE*>(mapped.pData);
    for (int row = 0; row < height_; ++row) {
      std::memcpy(pixels_.data() + static_cast<size_t>(row) *
                                      static_cast<size_t>(row_bytes_),
                  source + static_cast<size_t>(row) * mapped.RowPitch,
                  static_cast<size_t>(row_bytes_));
    }
    context_->Unmap(staging_, 0);

    // 光标原本不在桌面复制画面里：合成进像素后再编码，手机上看得到鼠标。
    if (options_.include_cursor && EnsureCursorSurface(width_, height_)) {
      std::memcpy(cursor_bits_, pixels_.data(),
                  static_cast<size_t>(row_bytes_) *
                      static_cast<size_t>(height_));
      DrawCursorOnSurface();
      std::memcpy(pixels_.data(), cursor_bits_,
                  static_cast<size_t>(row_bytes_) *
                      static_cast<size_t>(height_));
    }

    return EmitFrame(width_, height_, /*alpha_opaque=*/false);
  }

  /// 上行一帧：优先 H.264；编码器不可用 / 运行中失败则立刻回落 JPEG。
  bool EmitFrame(int frame_width, int frame_height, bool alpha_opaque) {
    DesktopCaptureState& state = State();
    if (options_.prefer_h264 && !h264_disabled_ &&
        EnsureH264(frame_width, frame_height)) {
      if (state.keyframe_requested.exchange(false)) {
        h264_->RequestKeyFrame();
      }
      std::vector<uint8_t> annexb;
      bool keyframe = false;
      std::string error;
      if (h264_->Encode(pixels_.data(), row_bytes_, frame_width, frame_height,
                        &annexb, &keyframe, &error)) {
        if (annexb.empty()) {
          // 编码器还在攒延迟：这一帧没有可发数据，但也不必再压一张 JPEG。
          return true;
        }
        State().frames.fetch_add(1);
        if (on_frame_) {
          DesktopFrame frame;
          frame.data = std::move(annexb);
          frame.codec = "h264";
          frame.keyframe = keyframe;
          on_frame_(std::move(frame));
        }
        return true;
      }
      h264_disabled_ = true;
      h264_.reset();
      h264_width_ = 0;
      h264_height_ = 0;
      SetH264Status("已回落 MJPEG：" + error, false);
      SetLastError("H.264 编码失败，已回落 MJPEG：" + error);
    }

    if (!writer_) {
      writer_ = std::make_unique<JpegWriter>();
    }
    std::vector<uint8_t> jpeg;
    if (!writer_->Encode(pixels_.data(), frame_width, frame_height, row_bytes_,
                         options_.max_long_side, LiveJpegQuality(), &jpeg,
                         alpha_opaque)) {
      State().errors.fetch_add(1);
      SetLastError("桌面帧 JPEG 编码失败");
      return false;
    }
    if (jpeg.empty()) {
      return false;
    }
    State().frames.fetch_add(1);
    if (on_frame_) {
      DesktopFrame frame;
      frame.data = std::move(jpeg);
      frame.codec = "mjpeg";
      frame.keyframe = true;
      on_frame_(std::move(frame));
    }
    return true;
  }

  /// 按源尺寸准备编码器；尺寸变化或未启动时重建。返回 false 表示本轮已放弃 H.264。
  bool EnsureH264(int frame_width, int frame_height) {
    const mesh_video::FrameSize target =
        mesh_video::FitWithin(frame_width, frame_height, options_.max_long_side);
    if (target.width <= 0 || target.height <= 0) return false;
    if (h264_ && h264_->running() && h264_width_ == target.width &&
        h264_height_ == target.height) {
      return true;
    }
    h264_.reset();
    auto encoder = std::make_unique<mesh_video::H264Encoder>();
    const int interval_ms = LiveIntervalMs() > 0 ? LiveIntervalMs() : 100;
    const int fps = 1000 / interval_ms > 0 ? 1000 / interval_ms : 10;
    std::string error;
    if (!encoder->Start(target.width, target.height, fps, options_.h264_bitrate,
                        options_.h264_keyframe_interval, &error)) {
      h264_disabled_ = true;
      SetH264Status("启动失败：" + error, false);
      SetLastError("H.264 编码器启动失败，已回落 MJPEG：" + error);
      return false;
    }
    h264_ = std::move(encoder);
    h264_width_ = target.width;
    h264_height_ = target.height;
    SetH264Status("运行中 " + std::to_string(target.width) + "x" +
                      std::to_string(target.height),
                  true);
    return true;
  }

  static long long NowMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch())
        .count();
  }

  void CleanupDuplication() {
    Release(&staging_);
    Release(&duplication_);
    Release(&output_);
    Release(&adapter_);
    Release(&context_);
    Release(&device_);
  }

  /// 建 / 复用光标合成面：32 位自上而下 DIB，内存由我们持有，画完可直接当像素用。
  bool EnsureCursorSurface(int w, int h) {
    if (cursor_dc_ != nullptr && cursor_w_ == w && cursor_h_ == h) {
      return true;
    }
    ReleaseCursorSurface();
    if (screen_dc_ == nullptr) {
      screen_dc_ = GetDC(nullptr);
    }
    if (screen_dc_ == nullptr) {
      return false;
    }
    BITMAPINFO info = {};
    info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    info.bmiHeader.biWidth = w;
    info.bmiHeader.biHeight = -h;  // 负高度 = 自上而下，与像素缓冲区同序
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    cursor_bitmap_ =
        CreateDIBSection(screen_dc_, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (cursor_bitmap_ == nullptr || bits == nullptr) {
      ReleaseCursorSurface();
      return false;
    }
    cursor_dc_ = CreateCompatibleDC(screen_dc_);
    if (cursor_dc_ == nullptr) {
      ReleaseCursorSurface();
      return false;
    }
    cursor_previous_ = SelectObject(cursor_dc_, cursor_bitmap_);
    cursor_bits_ = bits;
    cursor_w_ = w;
    cursor_h_ = h;
    return true;
  }

  void ReleaseCursorSurface() {
    if (cursor_dc_ != nullptr && cursor_previous_ != nullptr) {
      SelectObject(cursor_dc_, cursor_previous_);
    }
    cursor_previous_ = nullptr;
    if (cursor_bitmap_ != nullptr) {
      DeleteObject(cursor_bitmap_);
    }
    cursor_bitmap_ = nullptr;
    cursor_bits_ = nullptr;
    if (cursor_dc_ != nullptr) {
      DeleteDC(cursor_dc_);
    }
    cursor_dc_ = nullptr;
    cursor_w_ = 0;
    cursor_h_ = 0;
  }

  /// 在合成面当前内容上画系统光标，位置按热点与采集原点换算。
  ///
  /// DXGI 桌面复制默认只带「指针形状 + 位置」元数据、不画进画面；GDI BitBlt 也
  /// 不含光标。手机上看到的画面没有鼠标，用户根本不知道该点哪儿，所以两条通道
  /// 都在编码前把光标合成进像素。
  void DrawCursorOnSurface() {
    CURSORINFO ci = {};
    ci.cbSize = sizeof(CURSORINFO);
    if (!GetCursorInfo(&ci)) return;
    if ((ci.flags & CURSOR_SHOWING) == 0 || ci.hCursor == nullptr) return;
    int hot_x = 0;
    int hot_y = 0;
    ICONINFO ii = {};
    if (GetIconInfo(ci.hCursor, &ii)) {
      hot_x = static_cast<int>(ii.xHotspot);
      hot_y = static_cast<int>(ii.yHotspot);
      if (ii.hbmMask != nullptr) DeleteObject(ii.hbmMask);
      if (ii.hbmColor != nullptr) DeleteObject(ii.hbmColor);
    }
    const int x = static_cast<int>(ci.ptScreenPos.x) - origin_x_ - hot_x;
    const int y = static_cast<int>(ci.ptScreenPos.y) - origin_y_ - hot_y;
    DrawIconEx(cursor_dc_, x, y, ci.hCursor, 0, 0, 0, nullptr, DI_NORMAL);
  }

  void CleanupGdi() {
    if (bitmap_ != nullptr && mem_dc_ != nullptr) {
      SelectObject(mem_dc_, previous_bitmap_);
      DeleteObject(bitmap_);
      bitmap_ = nullptr;
    }
    if (mem_dc_ != nullptr) {
      DeleteDC(mem_dc_);
      mem_dc_ = nullptr;
    }
    ReleaseCursorSurface();
    if (screen_dc_ != nullptr) {
      ReleaseDC(nullptr, screen_dc_);
      screen_dc_ = nullptr;
    }
  }

  void Cleanup() {
    CleanupDuplication();
    CleanupGdi();
    writer_.reset();
    h264_.reset();
    h264_width_ = 0;
    h264_height_ = 0;
  }

  /// GDI 兜底：整块虚拟屏 BitBlt 到内存位图，再按 32 位 BI_RGB 回读成 BGRA。
  bool OpenGdi(std::string* error) {
    screen_dc_ = GetDC(nullptr);
    if (screen_dc_ == nullptr) {
      *error = "取屏幕 DC 失败（GDI 兜底不可用）";
      return false;
    }
    mem_dc_ = CreateCompatibleDC(screen_dc_);
    if (mem_dc_ == nullptr) {
      *error = "建内存 DC 失败";
      return false;
    }

    gdi_x_ = GetSystemMetrics(SM_XVIRTUALSCREEN);
    gdi_y_ = GetSystemMetrics(SM_YVIRTUALSCREEN);
    gdi_width_ = GetSystemMetrics(SM_CXVIRTUALSCREEN);
    gdi_height_ = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    if (gdi_width_ <= 0 || gdi_height_ <= 0) {
      gdi_width_ = GetSystemMetrics(SM_CXSCREEN);
      gdi_height_ = GetSystemMetrics(SM_CYSCREEN);
      gdi_x_ = 0;
      gdi_y_ = 0;
    }
    if (gdi_width_ <= 0 || gdi_height_ <= 0) {
      *error = "拿不到桌面尺寸";
      return false;
    }
    origin_x_ = gdi_x_;
    origin_y_ = gdi_y_;

    // 指定了某一块屏就只抓那一块；否则抓整块虚拟屏（多屏按横向拼在一起）。
    if (options_.monitor_index >= 0) {
      const auto monitors = EnumerateMonitorRects();
      const size_t index = static_cast<size_t>(options_.monitor_index);
      if (index >= monitors.size()) {
        *error = "指定的显示器序号超出范围（共 " +
                 std::to_string(monitors.size()) + " 块）";
        return false;
      }
      gdi_x_ = monitors[index].left;
      gdi_y_ = monitors[index].top;
      gdi_width_ = monitors[index].right - monitors[index].left;
      gdi_height_ = monitors[index].bottom - monitors[index].top;
      origin_x_ = gdi_x_;
      origin_y_ = gdi_y_;
      if (gdi_width_ <= 0 || gdi_height_ <= 0) {
        *error = "指定的显示器尺寸无效";
        return false;
      }
    }

    bitmap_ = CreateCompatibleBitmap(screen_dc_, gdi_width_, gdi_height_);
    if (bitmap_ == nullptr) {
      *error = "创建离屏位图失败";
      return false;
    }
    previous_bitmap_ = SelectObject(mem_dc_, bitmap_);
    row_bytes_ = gdi_width_ * 4;
    pixels_.resize(static_cast<size_t>(row_bytes_) *
                   static_cast<size_t>(gdi_height_));
    return true;
  }

  void PumpOnceGdi() {
    // 光标合成面可用时直接抓到它上面：省一次 GetDIBits 回读，还能顺手画光标。
    const bool compose_cursor =
        options_.include_cursor && EnsureCursorSurface(gdi_width_, gdi_height_);
    HDC target_dc = compose_cursor ? cursor_dc_ : mem_dc_;
    if (!BitBlt(target_dc, 0, 0, gdi_width_, gdi_height_, screen_dc_, gdi_x_,
                gdi_y_, SRCCOPY | CAPTUREBLT)) {
      State().errors.fetch_add(1);
      SetLastError("BitBlt 抓屏失败");
      return;
    }
    if (compose_cursor) {
      DrawCursorOnSurface();
    }

    const long long now_ms = NowMs();
    if (!mesh_video::ShouldEmitFrame(last_emit_ms_, now_ms,
                                     LiveIntervalMs())) {
      return;
    }

    if (compose_cursor) {
      std::memcpy(pixels_.data(), cursor_bits_,
                  static_cast<size_t>(row_bytes_) *
                      static_cast<size_t>(gdi_height_));
    } else {
      BITMAPINFO info = {};
      info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
      info.bmiHeader.biWidth = gdi_width_;
      info.bmiHeader.biHeight = -gdi_height_;  // 负高度 = 自上而下，省一次翻转
      info.bmiHeader.biPlanes = 1;
      info.bmiHeader.biBitCount = 32;
      info.bmiHeader.biCompression = BI_RGB;
      if (GetDIBits(mem_dc_, bitmap_, 0, static_cast<UINT>(gdi_height_),
                    pixels_.data(), &info, DIB_RGB_COLORS) == 0) {
        State().errors.fetch_add(1);
        SetLastError("GetDIBits 回读桌面像素失败");
        return;
      }
    }

    if (EmitFrame(gdi_width_, gdi_height_, /*alpha_opaque=*/true)) {
      last_emit_ms_ = now_ms;
    }
  }

  DesktopCaptureOptions options_;
  DesktopFrameCallback on_frame_;
  std::shared_ptr<std::promise<bool>> ready_;

  ID3D11Device* device_ = nullptr;
  ID3D11DeviceContext* context_ = nullptr;
  IDXGIAdapter* adapter_ = nullptr;
  IDXGIOutput* output_ = nullptr;
  IDXGIOutputDuplication* duplication_ = nullptr;
  ID3D11Texture2D* staging_ = nullptr;

  std::unique_ptr<JpegWriter> writer_;
  std::unique_ptr<mesh_video::H264Encoder> h264_;
  int h264_width_ = 0;
  int h264_height_ = 0;
  // 编码器一旦失败就整轮采集不再尝试：每帧重试只会把错误刷爆日志，
  // 而 JPEG 回落路径本来就是能用的。
  bool h264_disabled_ = false;
  std::vector<uint8_t> pixels_;
  int width_ = 0;
  int height_ = 0;
  int row_bytes_ = 0;
  long long last_emit_ms_ = 0;
  bool dxgi_ready_ = false;

  // GDI 兜底资源。
  HDC screen_dc_ = nullptr;
  HDC mem_dc_ = nullptr;
  HBITMAP bitmap_ = nullptr;
  HGDIOBJ previous_bitmap_ = nullptr;
  /// 光标合成面：一块自管内存的 DIB，直接映射到像素缓冲区画鼠标指针。
  HDC cursor_dc_ = nullptr;
  HBITMAP cursor_bitmap_ = nullptr;
  HGDIOBJ cursor_previous_ = nullptr;
  void* cursor_bits_ = nullptr;
  int cursor_w_ = 0;
  int cursor_h_ = 0;
  /// 本次采集左上角在虚拟屏上的坐标（光标换算用）。
  int origin_x_ = 0;
  int origin_y_ = 0;
  int gdi_x_ = 0;
  int gdi_y_ = 0;
  int gdi_width_ = 0;
  int gdi_height_ = 0;
};

}  // namespace

bool StartDesktopCapture(const DesktopCaptureOptions& options,
                         DesktopFrameCallback on_frame, std::string* error) {
  DesktopCaptureState& state = State();
  // 每次启动把调用方给的画质写进热调区，随后接收端可随时改动。
  state.jpeg_quality.store(options.jpeg_quality);
  state.min_interval_ms.store(options.min_interval_ms);
  if (state.running.load()) {
    if (error != nullptr) {
      *error = "桌面采集已在运行";
    }
    return false;
  }
  if (!on_frame) {
    if (error != nullptr) {
      *error = "缺少帧回调，无法启动桌面采集";
    }
    return false;
  }

  state.stop_requested.store(false);
  state.frames.store(0);
  state.errors.store(0);
  ClearLastError();
  state.running.store(true);

  auto ready = std::make_shared<std::promise<bool>>();
  std::future<bool> ready_future = ready->get_future();
  CaptureWorker worker(options, std::move(on_frame), ready);
  if (state.worker.joinable()) {
    state.worker.join();
  }
  state.worker =
      std::thread([worker = std::move(worker)]() mutable { worker.Run(); });

  if (ready_future.wait_for(std::chrono::seconds(5)) !=
      std::future_status::ready) {
    state.stop_requested.store(true);
    if (state.worker.joinable()) {
      state.worker.join();
    }
    state.running.store(false);
    if (error != nullptr) {
      *error = "桌面采集初始化超时";
    }
    return false;
  }

  if (!ready_future.get()) {
    if (state.worker.joinable()) {
      state.worker.join();
    }
    state.running.store(false);
    if (error != nullptr) {
      *error = DesktopCaptureLastError();
    }
    return false;
  }
  return true;
}

void SetDesktopCaptureQuality(int jpeg_quality, int min_interval_ms) {
  DesktopCaptureState& state = State();
  if (jpeg_quality > 0) {
    // 钳到 10–95：低于 10 是马赛克，高于 95 只烧 CPU 不带收益。
    state.jpeg_quality.store(jpeg_quality < 10 ? 10
                             : jpeg_quality > 95 ? 95
                                                 : jpeg_quality);
  }
  if (min_interval_ms > 0) {
    // 33ms ≈ 30fps 上限，1000ms ≈ 1fps 下限。
    state.min_interval_ms.store(min_interval_ms < 33   ? 33
                                : min_interval_ms > 1000 ? 1000
                                                         : min_interval_ms);
  }
  // 量化参数一变，旧参考帧就不能再用：让下一帧出 IDR，避免整段花屏。
  if (state.h264_active.load()) {
    state.keyframe_requested.store(true);
  }
}

void StopDesktopCapture() {
  DesktopCaptureState& state = State();
  state.stop_requested.store(true);
  if (state.worker.joinable()) {
    state.worker.join();
  }
  state.running.store(false);
  SetH264Status("已停止", false);
}

bool DesktopCaptureH264Active() { return State().h264_active.load(); }

std::string DesktopCaptureH264Status() { return GetH264Status(); }

bool RequestDesktopCaptureKeyFrame() {
  if (!State().h264_active.load()) return false;
  State().keyframe_requested.store(true);
  return true;
}

bool DesktopCaptureRunning() { return State().running.load(); }

int DesktopCaptureFrameCount() { return State().frames.load(); }

int DesktopCaptureErrorCount() { return State().errors.load(); }

std::string DesktopCaptureLastError() {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  return state.last_error;
}

int DesktopOutputCount() {
  return static_cast<int>(EnumerateMonitorRects().size());
}

std::string DesktopOutputGeometry(int index) {
  const auto monitors = EnumerateMonitorRects();
  if (index < 0 || static_cast<size_t>(index) >= monitors.size()) {
    return std::string();
  }
  const RECT& r = monitors[static_cast<size_t>(index)];
  return std::to_string(r.right - r.left) + "x" +
         std::to_string(r.bottom - r.top) + "+" + std::to_string(r.left) + "+" +
         std::to_string(r.top);
}

std::string DesktopCaptureMode() {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.mode_mutex);
  return state.mode;
}

}  // namespace mesh_capture

#endif  // _WIN32
