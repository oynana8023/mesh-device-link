#include "camera_capture.h"

#include <atomic>
#include <chrono>
#include <future>
#include <memory>
#include <mutex>
#include <thread>
#include <utility>

#ifndef _WIN32

namespace mesh_camera {

bool StartCameraCapture(const CameraCaptureOptions& options,
                        CameraFrameCallback on_frame, std::string* error) {
  (void)options;
  (void)on_frame;
  if (error != nullptr) {
    *error = "摄像头采集仅支持 Windows";
  }
  return false;
}

void SetCameraCaptureQuality(int jpeg_quality, int min_interval_ms) {}

void StopCameraCapture() {}

bool CameraCaptureRunning() { return false; }

int CameraCaptureFrameCount() { return 0; }

int CameraCaptureErrorCount() { return 0; }

std::string CameraCaptureLastError() { return "摄像头采集仅支持 Windows"; }

std::string CameraCaptureDeviceName() { return std::string(); }

}  // namespace mesh_camera

#else

#include <windows.h>

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "jpeg_encoder.h"
#include "video_frame_util.h"

namespace mesh_camera {
namespace {

struct CameraState {
  std::thread worker;
  std::atomic<bool> running{false};
  std::atomic<bool> stop_requested{false};
  std::atomic<int> frames{0};
  std::atomic<int> errors{0};
  std::mutex error_mutex;
  std::string last_error;
  std::mutex name_mutex;
  std::string device_name;
  // 运行期热调的两个旋钮，采集循环每帧读取。
  std::atomic<int> jpeg_quality{60};
  std::atomic<int> min_interval_ms{100};
};

CameraState& State() {
  static CameraState state;
  return state;
}

int LiveJpegQuality() { return State().jpeg_quality.load(); }

int LiveIntervalMs() { return State().min_interval_ms.load(); }

void SetLastError(const std::string& message) {
  CameraState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  state.last_error = message;
}

void ClearLastError() {
  CameraState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  state.last_error.clear();
}

void SetDeviceName(const std::string& name) {
  CameraState& state = State();
  std::lock_guard<std::mutex> guard(state.name_mutex);
  state.device_name = name;
}

std::string DescribeHresult(const char* what, HRESULT hr) {
  char buffer[64] = {0};
  std::snprintf(buffer, sizeof(buffer), "0x%08lX",
                static_cast<unsigned long>(hr));
  return std::string(what) + "（HRESULT " + buffer + "）";
}

template <typename T>
void SafeRelease(T** pointer) {
  if (pointer != nullptr && *pointer != nullptr) {
    (*pointer)->Release();
    *pointer = nullptr;
  }
}

/// UTF-16 → UTF-8，仅用于把设备名带回 Dart（Dart 侧只认 UTF-8 字符串）。
std::string ToUtf8(const wchar_t* text) {
  if (text == nullptr) {
    return std::string();
  }
  const int need = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0,
                                      nullptr, nullptr);
  if (need <= 1) {
    return std::string();
  }
  std::string out(static_cast<size_t>(need - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, text, -1, out.data(), need, nullptr, nullptr);
  return out;
}

/// Media Foundation 生命周期（线程内 Start/Shutdown 配对）。
class MfScope {
 public:
  MfScope() : hr_(MFStartup(MF_VERSION, MFSTARTUP_LITE)) {}
  ~MfScope() {
    if (SUCCEEDED(hr_)) {
      MFShutdown();
    }
  }
  MfScope(const MfScope&) = delete;
  MfScope& operator=(const MfScope&) = delete;
  bool ok() const { return SUCCEEDED(hr_); }

 private:
  HRESULT hr_;
};

class CameraWorker {
 public:
  CameraWorker(CameraCaptureOptions options, CameraFrameCallback on_frame,
               std::shared_ptr<std::promise<bool>> ready)
      : options_(options),
        on_frame_(std::move(on_frame)),
        ready_(std::move(ready)) {}

  void Run() {
    MfScope mf;
    if (!mf.ok()) {
      Fail("Media Foundation 初始化失败");
      return;
    }
    if (!OpenReader()) {
      Cleanup();
      return;
    }
    ClearLastError();
    Notify(true);

    while (!State().stop_requested.load()) {
      if (!ReadOne()) {
        break;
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

  bool OpenReader() {
    IMFAttributes* enum_attributes = nullptr;
    HRESULT hr = MFCreateAttributes(&enum_attributes, 2);
    if (FAILED(hr) || enum_attributes == nullptr) {
      Fail(DescribeHresult("枚举属性创建失败", hr));
      return false;
    }
    enum_attributes->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                            MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);

    IMFActivate** devices = nullptr;
    UINT32 device_count = 0;
    hr = MFEnumDeviceSources(enum_attributes, &devices, &device_count);
    SafeRelease(&enum_attributes);
    if (FAILED(hr) || devices == nullptr || device_count == 0) {
      Fail(device_count == 0 ? "未检测到可用摄像头"
                             : DescribeHresult("摄像头枚举失败", hr));
      if (devices != nullptr) {
        CoTaskMemFree(devices);
      }
      return false;
    }

    int index = options_.device_index;
    if (index < 0 || static_cast<UINT32>(index) >= device_count) {
      index = 0;
    }

    WCHAR* friendly_name = nullptr;
    UINT32 name_length = 0;
    if (SUCCEEDED(devices[index]->GetAllocatedString(
            MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME, &friendly_name,
            &name_length))) {
      SetDeviceName(ToUtf8(friendly_name));
      CoTaskMemFree(friendly_name);
    }

    // 枚举拿到的是 IMFActivate，必须先激活成 IMFMediaSource 才能建读取器。
    IMFMediaSource* source = nullptr;
    hr = devices[index]->ActivateObject(IID_PPV_ARGS(&source));
    if (FAILED(hr) || source == nullptr) {
      for (UINT32 i = 0; i < device_count; ++i) {
        SafeRelease(&devices[i]);
      }
      CoTaskMemFree(devices);
      Fail(DescribeHresult("激活摄像头设备失败（可能被其他程序占用）", hr));
      return false;
    }

    IMFAttributes* reader_attributes = nullptr;
    if (SUCCEEDED(MFCreateAttributes(&reader_attributes, 2))) {
      // 允许读取器做色彩转换（YUV → RGB），否则部分摄像头只出 NV12。
      reader_attributes->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
    }
    hr = MFCreateSourceReaderFromMediaSource(source, reader_attributes, &reader_);
    SafeRelease(&source);
    SafeRelease(&reader_attributes);
    for (UINT32 i = 0; i < device_count; ++i) {
      SafeRelease(&devices[i]);
    }
    CoTaskMemFree(devices);
    if (FAILED(hr) || reader_ == nullptr) {
      Fail(DescribeHresult("打开摄像头读取器失败（可能被其他程序占用）", hr));
      return false;
    }

    if (!SelectOutputType()) {
      return false;
    }
    return true;
  }

  bool SelectOutputType() {
    // 优先 ARGB32（自上而下，字节序 BGRA，正好对上 WIC 的 32bppBGRA）；
    // 退化到 RGB32（自下而上），回读时翻转行序。
    const GUID* candidates[] = {&MFVideoFormat_ARGB32, &MFVideoFormat_RGB32};
    HRESULT last = E_FAIL;
    for (const GUID* subtype : candidates) {
      IMFMediaType* type = nullptr;
      HRESULT hr = MFCreateMediaType(&type);
      if (FAILED(hr) || type == nullptr) {
        continue;
      }
      type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
      type->SetGUID(MF_MT_SUBTYPE, *subtype);
      hr = reader_->SetCurrentMediaType(
          static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr, type);
      SafeRelease(&type);
      if (SUCCEEDED(hr)) {
        break;
      }
      last = hr;
    }

    IMFMediaType* current = nullptr;
    if (FAILED(reader_->GetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM),
            &current)) ||
        current == nullptr) {
      Fail(DescribeHresult("读取当前媒体类型失败", last));
      return false;
    }
    UINT32 width = 0;
    UINT32 height = 0;
    MFGetAttributeSize(current, MF_MT_FRAME_SIZE, &width, &height);
    GUID subtype = GUID_NULL;
    current->GetGUID(MF_MT_SUBTYPE, &subtype);
    SafeRelease(&current);
    if (width == 0 || height == 0) {
      Fail("摄像头输出尺寸无效");
      return false;
    }
    width_ = static_cast<int>(width);
    height_ = static_cast<int>(height);
    bottom_up_ = (subtype == MFVideoFormat_RGB32);
    row_bytes_ = width_ * 4;
    pixels_.resize(static_cast<size_t>(row_bytes_) *
                   static_cast<size_t>(height_));
    return true;
  }

  /// 读一帧；返回 false 表示流已结束或出现致命错误，主循环应退出。
  bool ReadOne() {
    DWORD stream_index = 0;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    IMFSample* sample = nullptr;
    HRESULT hr = reader_->ReadSample(
        static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0, &stream_index,
        &flags, &timestamp, &sample);
    if (FAILED(hr)) {
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("读取摄像头帧失败", hr));
      if (sample != nullptr) {
        SafeRelease(&sample);
      }
      return false;
    }
    if ((flags & MF_SOURCE_READERF_ENDOFSTREAM) != 0) {
      SafeRelease(&sample);
      return false;
    }
    if (sample == nullptr) {
      return true;  // 正常的空回（STREAMTICK / 格式切换），继续等下一帧。
    }

    if ((flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED) != 0) {
      SelectOutputType();  // 分辨率变化时重建缓冲区；失败下一帧仍会再试。
    }

    const long long now_ms = NowMs();
    const bool emit = mesh_video::ShouldEmitFrame(last_emit_ms_, now_ms,
                                                 LiveIntervalMs());
    if (emit) {
      if (CopyAndEncode(sample)) {
        last_emit_ms_ = now_ms;
      }
    }
    SafeRelease(&sample);
    return true;
  }

  bool CopyAndEncode(IMFSample* sample) {
    IMFMediaBuffer* buffer = nullptr;
    HRESULT hr = sample->ConvertToContiguousBuffer(&buffer);
    if (FAILED(hr) || buffer == nullptr) {
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("取摄像头帧缓冲失败", hr));
      return false;
    }

    BYTE* data = nullptr;
    DWORD max_length = 0;
    DWORD current_length = 0;
    hr = buffer->Lock(&data, &max_length, &current_length);
    if (FAILED(hr) || data == nullptr) {
      SafeRelease(&buffer);
      State().errors.fetch_add(1);
      SetLastError(DescribeHresult("锁定摄像头帧缓冲失败", hr));
      return false;
    }

    const size_t needed = static_cast<size_t>(row_bytes_) *
                          static_cast<size_t>(height_);
    if (current_length < needed) {
      buffer->Unlock();
      SafeRelease(&buffer);
      State().errors.fetch_add(1);
      SetLastError("摄像头帧长度与协商尺寸不符");
      return false;
    }

    for (int row = 0; row < height_; ++row) {
      const int src_row = bottom_up_ ? (height_ - 1 - row) : row;
      std::memcpy(pixels_.data() + static_cast<size_t>(row) *
                                      static_cast<size_t>(row_bytes_),
                  data + static_cast<size_t>(src_row) *
                             static_cast<size_t>(row_bytes_),
                  static_cast<size_t>(row_bytes_));
    }
    buffer->Unlock();
    SafeRelease(&buffer);

    if (!writer_) {
      writer_ = std::make_unique<mesh_capture::JpegWriter>();
    }
    std::vector<uint8_t> jpeg;
    if (!writer_->Encode(pixels_.data(), width_, height_, row_bytes_,
                         options_.max_long_side, LiveJpegQuality(),
                         &jpeg)) {
      State().errors.fetch_add(1);
      SetLastError("摄像头帧 JPEG 编码失败");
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
    SafeRelease(&reader_);
    writer_.reset();
  }

  CameraCaptureOptions options_;
  CameraFrameCallback on_frame_;
  std::shared_ptr<std::promise<bool>> ready_;

  IMFSourceReader* reader_ = nullptr;
  std::unique_ptr<mesh_capture::JpegWriter> writer_;
  std::vector<uint8_t> pixels_;
  int width_ = 0;
  int height_ = 0;
  int row_bytes_ = 0;
  bool bottom_up_ = false;
  long long last_emit_ms_ = 0;
};

}  // namespace

bool StartCameraCapture(const CameraCaptureOptions& options,
                        CameraFrameCallback on_frame, std::string* error) {
  CameraState& state = State();
  state.jpeg_quality.store(options.jpeg_quality);
  state.min_interval_ms.store(options.min_interval_ms);
  if (state.running.load()) {
    if (error != nullptr) {
      *error = "摄像头已在采集";
    }
    return false;
  }
  if (!on_frame) {
    if (error != nullptr) {
      *error = "缺少帧回调，无法启动摄像头采集";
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
  CameraWorker worker(options, std::move(on_frame), ready);
  if (state.worker.joinable()) {
    state.worker.join();
  }
  state.worker =
      std::thread([worker = std::move(worker)]() mutable { worker.Run(); });

  if (ready_future.wait_for(std::chrono::seconds(8)) !=
      std::future_status::ready) {
    state.stop_requested.store(true);
    if (state.worker.joinable()) {
      state.worker.join();
    }
    state.running.store(false);
    if (error != nullptr) {
      *error = "摄像头初始化超时";
    }
    return false;
  }

  if (!ready_future.get()) {
    if (state.worker.joinable()) {
      state.worker.join();
    }
    state.running.store(false);
    if (error != nullptr) {
      *error = CameraCaptureLastError();
    }
    return false;
  }
  return true;
}

void SetCameraCaptureQuality(int jpeg_quality, int min_interval_ms) {
  CameraState& state = State();
  if (jpeg_quality > 0) {
    state.jpeg_quality.store(jpeg_quality < 10 ? 10
                             : jpeg_quality > 95 ? 95
                                                 : jpeg_quality);
  }
  if (min_interval_ms > 0) {
    state.min_interval_ms.store(min_interval_ms < 33   ? 33
                                : min_interval_ms > 1000 ? 1000
                                                         : min_interval_ms);
  }
}

void StopCameraCapture() {
  CameraState& state = State();
  state.stop_requested.store(true);
  if (state.worker.joinable()) {
    state.worker.join();
  }
  state.running.store(false);
}

bool CameraCaptureRunning() { return State().running.load(); }

int CameraCaptureFrameCount() { return State().frames.load(); }

int CameraCaptureErrorCount() { return State().errors.load(); }

std::string CameraCaptureLastError() {
  CameraState& state = State();
  std::lock_guard<std::mutex> guard(state.error_mutex);
  return state.last_error;
}

std::string CameraCaptureDeviceName() {
  CameraState& state = State();
  std::lock_guard<std::mutex> guard(state.name_mutex);
  return state.device_name;
}

}  // namespace mesh_camera

#endif  // _WIN32
