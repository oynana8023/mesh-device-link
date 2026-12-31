#include "desktop_capture.h"

#include <atomic>
#include <chrono>
#include <future>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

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

void StopDesktopCapture() {}

bool DesktopCaptureRunning() { return false; }

int DesktopCaptureFrameCount() { return 0; }

int DesktopCaptureErrorCount() { return 0; }

std::string DesktopCaptureLastError() { return "桌面采集仅支持 Windows"; }

}  // namespace mesh_capture

#else

#include <windows.h>

#include <d3d11.h>
#include <ocidl.h>
#include <dxgi1_2.h>
#include <wincodec.h>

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
};

DesktopCaptureState& State() {
  static DesktopCaptureState state;
  return state;
}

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

/// WIC JPEG 编码器：复用同一个工厂，逐帧把 BGRA 画布编码成 JPEG 字节。
class JpegWriter {
 public:
  ~JpegWriter() { Release(&factory_); }

  bool Encode(const BYTE* bgra, int width, int height, int stride,
              int max_long_side, int quality,
              std::vector<uint8_t>* out) {
    if (bgra == nullptr || out == nullptr || width <= 0 || height <= 0 ||
        stride < width * 4) {
      return false;
    }
    if (!EnsureFactory()) {
      return false;
    }
    const mesh_video::FrameSize target =
        mesh_video::FitWithin(width, height, max_long_side);
    if (target.width <= 0 || target.height <= 0) {
      return false;
    }

    IWICBitmap* bitmap = nullptr;
    HRESULT hr = factory_->CreateBitmapFromMemory(
        static_cast<UINT>(width), static_cast<UINT>(height),
        GUID_WICPixelFormat32bppBGRA, static_cast<UINT>(stride),
        static_cast<UINT>(stride) * static_cast<UINT>(height),
        const_cast<BYTE*>(bgra), &bitmap);
    if (FAILED(hr) || bitmap == nullptr) {
      return false;
    }

    IWICBitmapSource* source = bitmap;
    IWICBitmapScaler* scaler = nullptr;
    if (target.width != width || target.height != height) {
      if (SUCCEEDED(factory_->CreateBitmapScaler(&scaler)) &&
          scaler != nullptr &&
          SUCCEEDED(scaler->Initialize(
              bitmap, static_cast<UINT>(target.width),
              static_cast<UINT>(target.height),
              WICBitmapInterpolationModeFant))) {
        source = scaler;
      }
    }

    bool encoded = false;
    IStream* stream = nullptr;
    if (SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) &&
        stream != nullptr) {
      encoded = EncodeToStream(source, stream, target.width, target.height,
                              quality, out);
    }
    Release(&stream);
    Release(&scaler);
    Release(&bitmap);
    return encoded;
  }

 private:
  bool EnsureFactory() {
    if (factory_ != nullptr) {
      return true;
    }
    return SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                     CLSCTX_INPROC_SERVER,
                                     IID_PPV_ARGS(&factory_))) &&
           factory_ != nullptr;
  }

  bool EncodeToStream(IWICBitmapSource* source, IStream* stream, int width,
                      int height, int quality, std::vector<uint8_t>* out) {
    IWICBitmapEncoder* encoder = nullptr;
    IWICBitmapFrameEncode* frame = nullptr;
    IPropertyBag2* props = nullptr;
    bool ok = false;

    // JPEG 质量走编码器选项包（"ImageQuality"），IWICBitmapFrameEncode 上没有
    // SetQuality；属性必须在 frame->Initialize 之前写入。
    double quality_value = static_cast<double>(quality) / 100.0;
    if (quality_value < 0.0) quality_value = 0.0;
    if (quality_value > 1.0) quality_value = 1.0;

    HRESULT hr =
        factory_->CreateEncoder(GUID_ContainerFormatJpeg, nullptr, &encoder);
    if (SUCCEEDED(hr) && encoder != nullptr &&
        SUCCEEDED(encoder->Initialize(stream, WICBitmapEncoderNoCache)) &&
        SUCCEEDED(encoder->CreateNewFrame(&frame, &props)) && frame != nullptr) {
      if (props != nullptr) {
        PROPBAG2 option = {};
        option.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
        VARIANT value;
        VariantInit(&value);
        value.vt = VT_R4;
        value.fltVal = static_cast<FLOAT>(quality_value);
        props->Write(1, &option, &value);
        VariantClear(&value);
      }
      if (SUCCEEDED(frame->Initialize(props)) &&
          SUCCEEDED(frame->SetSize(static_cast<UINT>(width),
                                   static_cast<UINT>(height)))) {
        WICPixelFormatGUID format = GUID_WICPixelFormat24bppBGR;
        if (SUCCEEDED(frame->SetPixelFormat(&format)) &&
            SUCCEEDED(frame->WriteSource(source, nullptr)) &&
            SUCCEEDED(frame->Commit()) && SUCCEEDED(encoder->Commit())) {
          ok = ReadStream(stream, out);
        }
      }
    }

    Release(&props);
    Release(&frame);
    Release(&encoder);
    return ok;
  }

  static bool ReadStream(IStream* stream, std::vector<uint8_t>* out) {
    STATSTG stat = {0};
    if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) {
      return false;
    }
    const ULONGLONG size = stat.cbSize.QuadPart;
    if (size == 0 || size > 64ULL * 1024ULL * 1024ULL) {
      return false;
    }
    HGLOBAL handle = nullptr;
    if (FAILED(GetHGlobalFromStream(stream, &handle)) || handle == nullptr) {
      return false;
    }
    const void* data = GlobalLock(handle);
    if (data == nullptr) {
      return false;
    }
    out->assign(static_cast<const uint8_t*>(data),
                static_cast<const uint8_t*>(data) + static_cast<size_t>(size));
    GlobalUnlock(handle);
    return true;
  }

  IWICImagingFactory* factory_ = nullptr;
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

    if (!OpenDuplication()) {
      Cleanup();
      return;
    }
    if (!CreateStaging()) {
      Cleanup();
      return;
    }

    SetLastError(std::string());
    Notify(true);

    while (!State().stop_requested.load()) {
      PumpOnce();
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
      Fail(DescribeHresult("D3D11 设备创建失败", hr));
      return false;
    }

    IDXGIDevice* dxgi_device = nullptr;
    hr = device_->QueryInterface(IID_PPV_ARGS(&dxgi_device));
    if (FAILED(hr) || dxgi_device == nullptr) {
      Fail(DescribeHresult("查询 DXGI 设备失败", hr));
      return false;
    }
    hr = dxgi_device->GetAdapter(&adapter_);
    dxgi_device->Release();
    if (FAILED(hr) || adapter_ == nullptr) {
      Fail(DescribeHresult("获取显示适配器失败", hr));
      return false;
    }

    hr = adapter_->EnumOutputs(0, &output_);
    if (FAILED(hr) || output_ == nullptr) {
      Fail(DescribeHresult("没有可用的显示输出（EnumOutputs）", hr));
      return false;
    }

    IDXGIOutput1* output1 = nullptr;
    hr = output_->QueryInterface(IID_PPV_ARGS(&output1));
    if (FAILED(hr) || output1 == nullptr) {
      Fail(DescribeHresult("显示输出不支持桌面复制（需 Win8+）", hr));
      return false;
    }
    hr = output1->DuplicateOutput(device_, &duplication_);
    output1->Release();
    if (FAILED(hr) || duplication_ == nullptr) {
      // DXGI_ERROR_NOT_CURRENTLY_AVAILABLE：已有别的程序（含本程序另一实例）在复制。
      Fail(DescribeHresult("建立桌面复制会话失败", hr));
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
      Fail(DescribeHresult("首次取帧失败（可能处于锁屏 / 无桌面）", hr));
      return false;
    }

    ID3D11Texture2D* desktop = nullptr;
    hr = resource->QueryInterface(IID_PPV_ARGS(&desktop));
    resource->Release();
    duplication_->ReleaseFrame();
    if (FAILED(hr) || desktop == nullptr) {
      Fail(DescribeHresult("取桌面纹理失败", hr));
      return false;
    }

    D3D11_TEXTURE2D_DESC desc = {};
    desktop->GetDesc(&desc);
    desktop->Release();
    width_ = static_cast<int>(desc.Width);
    height_ = static_cast<int>(desc.Height);
    if (width_ <= 0 || height_ <= 0) {
      Fail("桌面尺寸无效");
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
      Fail(DescribeHresult("创建回读纹理失败", hr));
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
                                      options_.min_interval_ms)) {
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

    if (!writer_) {
      writer_ = std::make_unique<JpegWriter>();
    }
    std::vector<uint8_t> jpeg;
    if (!writer_->Encode(pixels_.data(), width_, height_, row_bytes_,
                         options_.max_long_side, options_.jpeg_quality,
                         &jpeg)) {
      State().errors.fetch_add(1);
      SetLastError("桌面帧 JPEG 编码失败");
      return false;
    }
    if (jpeg.empty()) {
      return false;
    }
    State().frames.fetch_add(1);
    if (on_frame_) {
      on_frame_(std::move(jpeg));
    }
    return true;
  }

  static long long NowMs() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(steady_clock::now().time_since_epoch())
        .count();
  }

  void Cleanup() {
    Release(&staging_);
    Release(&duplication_);
    Release(&output_);
    Release(&adapter_);
    Release(&context_);
    Release(&device_);
    writer_.reset();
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
  std::vector<uint8_t> pixels_;
  int width_ = 0;
  int height_ = 0;
  int row_bytes_ = 0;
  long long last_emit_ms_ = 0;
};

}  // namespace

bool StartDesktopCapture(const DesktopCaptureOptions& options,
                         DesktopFrameCallback on_frame, std::string* error) {
  DesktopCaptureState& state = State();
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

void StopDesktopCapture() {
  DesktopCaptureState& state = State();
  state.stop_requested.store(true);
  if (state.worker.joinable()) {
    state.worker.join();
  }
  state.running.store(false);
}

bool DesktopCaptureRunning() { return State().running.load(); }

int DesktopCaptureFrameCount() { return State().frames.load(); }

int DesktopCaptureErrorCount() { return State().errors.load(); }

std::string DesktopCaptureLastError() {
  DesktopCaptureState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  return state.last_error;
}

}  // namespace mesh_capture

#endif  // _WIN32
