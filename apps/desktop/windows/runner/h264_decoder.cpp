#include "h264_decoder.h"

#include <cstdio>
#include <cstring>

#if defined(_WIN32)

#include <windows.h>  // NOLINT(build/include_order)

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>

#include <mutex>

#include "h264_annexb.h"
#include "h264_pixel_convert.h"
#include "jpeg_encoder.h"

using Microsoft::WRL::ComPtr;

namespace mesh_video {
namespace {

std::once_flag g_mf_once;
HRESULT g_mf_result = E_FAIL;

void EnsureMfStartup() {
  std::call_once(g_mf_once, []() {
    g_mf_result = MFStartup(MF_VERSION, MFSTARTUP_LITE);
  });
}

std::string HResultText(const char* step, HRESULT hr) {
  char buf[96];
  std::snprintf(buf, sizeof(buf), "%s 失败（HRESULT 0x%08lX）", step,
                static_cast<unsigned long>(hr));
  return std::string(buf);
}

/// 解码后重压 JPEG 的上限与质量：对端预览区最宽也就一千像素左右，
/// 再大只是白烧带宽。
constexpr int kDecodeMaxLongSide = 1280;
constexpr int kDecodeJpegQuality = 65;

}  // namespace

struct H264Decoder::Impl {
  ComPtr<IMFTransform> transform;
  ComPtr<IMFMediaType> output_type;
  DWORD input_id = 0;
  DWORD output_id = 0;
  bool input_ready = false;
  bool output_ready = false;
  bool running = false;
  int width = 0;
  int height = 0;
  int64_t base_time_ms = -1;
  int64_t last_time_ms = -1;
  std::vector<uint8_t> nv12;
  mesh_capture::JpegWriter writer;

  void Reset() {
    output_type.Reset();
    transform.Reset();
    input_ready = false;
    output_ready = false;
    running = false;
    width = 0;
    height = 0;
    base_time_ms = -1;
    last_time_ms = -1;
  }

  /// 建解码器并设输入类型（带参数集）。
  bool Start(const std::vector<uint8_t>& params, std::string* error) {
    EnsureMfStartup();
    if (FAILED(g_mf_result)) {
      *error = "Media Foundation 初始化失败";
      return false;
    }
    HRESULT hr = CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr,
                                  CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&transform));
    if (FAILED(hr) || transform == nullptr) {
      *error = HResultText("创建 H.264 解码器", hr);
      transform.Reset();
      return false;
    }
    // 硬解 MFT 常是异步的：不解锁会在 ProcessInput / ProcessOutput 上一直
    // 返回 MF_E_NOTACCEPTING 或 NEED_MORE_INPUT。
    if (ComPtr<IMFAttributes> attributes = nullptr;
        SUCCEEDED(transform->GetAttributes(&attributes)) && attributes != nullptr) {
      attributes->SetUINT32(MF_TRANSFORM_ASYNC_UNLOCK, TRUE);
      attributes->SetUINT32(MF_LOW_LATENCY, TRUE);
    }

    DWORD in_id = 0;
    DWORD out_id = 0;
    hr = transform->GetStreamIDs(1, &in_id, 1, &out_id);
    if (hr == E_NOTIMPL) {
      in_id = 0;
      out_id = 0;
    } else if (FAILED(hr)) {
      *error = HResultText("取流标识", hr);
      Reset();
      return false;
    }
    input_id = in_id;
    output_id = out_id;

    ComPtr<IMFMediaType> input_type;
    hr = MFCreateMediaType(&input_type);
    if (FAILED(hr) || input_type == nullptr) {
      *error = HResultText("创建输入类型", hr);
      Reset();
      return false;
    }
    input_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
    input_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
    input_type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
    if (!params.empty()) {
      input_type->SetBlob(
          MF_MT_MPEG_SEQUENCE_HEADER, params.data(),
          static_cast<UINT32>(params.size()));
    }
    hr = transform->SetInputType(input_id, input_type.Get(), 0);
    if (FAILED(hr)) {
      *error = HResultText("设置解码输入类型", hr);
      Reset();
      return false;
    }
    input_ready = true;
    running = true;
    return true;
  }

  /// 解码器换流 / 首次出图后才有可用输出类型，这里挨个试。
  bool EnsureOutputType(std::string* error) {
    if (output_ready) return true;
    for (DWORD index = 0;; ++index) {
      ComPtr<IMFMediaType> candidate;
      HRESULT hr = transform->GetOutputAvailableType(output_id, index, &candidate);
      if (FAILED(hr) || candidate == nullptr) break;
      GUID subtype = GUID_NULL;
      if (FAILED(candidate->GetGUID(MF_MT_SUBTYPE, &subtype))) continue;
      // 只接 NV12 / YV12：转换只认 NV12，别的（如 P010 10bit）先不接，
      // 免得按 8bit 解释出满屏绿。
      if (subtype != MFVideoFormat_NV12 && subtype != MFVideoFormat_YV12) {
        continue;
      }
      if (FAILED(transform->SetOutputType(output_id, candidate.Get(), 0))) continue;
      output_type = candidate;
      output_ready = true;
      return true;
    }
    *error = "解码器未提供可用的 NV12 输出类型";
    return false;
  }

  /// 取输出类型里的宽高与跨距。跨距可能是负的（bottom-up 存放）。
  void ReadOutputGeometry(int* out_width, int* out_height, LONG* pitch) {
    *out_width = width;
    *out_height = height;
    *pitch = 0;
    ComPtr<IMFMediaType> current;
    if (output_type != nullptr) {
      current = output_type;
    } else if (FAILED(transform->GetOutputCurrentType(output_id, &current)) ||
               current == nullptr) {
      return;
    }
    UINT32 w = 0;
    UINT32 h = 0;
    if (SUCCEEDED(MFGetAttributeSize(current.Get(), MF_MT_FRAME_SIZE, &w, &h))) {
      if (w > 0) *out_width = static_cast<int>(w);
      if (h > 0) *out_height = static_cast<int>(h);
    }
    UINT32 raw_stride = 0;
    if (SUCCEEDED(current->GetUINT32(MF_MT_DEFAULT_STRIDE, &raw_stride))) {
      *pitch = static_cast<LONG>(static_cast<INT32>(raw_stride));
    }
  }

  /// 从 IMFMediaBuffer 取 NV12 → BGRA → JPEG。
  bool BufferToJpeg(IMFSample* sample, std::vector<uint8_t>* jpeg,
                    std::string* error) {
    ComPtr<IMFMediaBuffer> buffer;
    HRESULT hr = sample->ConvertToContiguousBuffer(&buffer);
    if (FAILED(hr) || buffer == nullptr) {
      *error = HResultText("取解码输出缓冲", hr);
      return false;
    }
    int w = 0;
    int h = 0;
    LONG pitch = 0;
    ReadOutputGeometry(&w, &h, &pitch);
    if (w <= 0 || h <= 0) {
      *error = "解码输出尺寸非法";
      return false;
    }
    // 奇数尺寸没法按 NV12 解释，直接裁成偶数（解码器本来就按偶数出图）。
    const int cw = w & ~1;
    const int ch = h & ~1;
    if (cw <= 0 || ch <= 0) {
      *error = "解码输出尺寸非法";
      return false;
    }
    const Nv12Layout layout = Nv12LayoutOf(cw, ch);
    nv12.resize(layout.y_size + layout.uv_size);

    BYTE* data = nullptr;
    DWORD length = 0;
    hr = buffer->Lock(&data, nullptr, &length);
    if (FAILED(hr) || data == nullptr) {
      *error = HResultText("锁定解码输出", hr);
      return false;
    }
    const LONG stride = pitch != 0 ? pitch : static_cast<LONG>(cw);
    const bool flip = stride < 0;
    const LONG abs_stride = stride < 0 ? -stride : stride;
    if (length < static_cast<DWORD>(abs_stride) * static_cast<DWORD>(ch) +
                     static_cast<DWORD>(abs_stride) * static_cast<DWORD>(ch / 2)) {
      // 缓冲比 NV12 小：按声明的跨距取不到完整画面，如实失败。
      buffer->Unlock();
      *error = "解码输出缓冲小于 NV12 所需（跨距与尺寸不匹配）";
      return false;
    }
    // Y 平面
    for (int y = 0; y < ch; ++y) {
      const int src_y = flip ? (ch - 1 - y) : y;
      const BYTE* row = data + static_cast<size_t>(src_y) * abs_stride;
      std::memcpy(nv12.data() + static_cast<size_t>(y) * cw, row,
                  static_cast<size_t>(cw));
    }
    // UV 平面（紧跟在 Y 平面之后，跨距同宽）
    uint8_t* uv_out = nv12.data() + layout.y_size;
    for (int y = 0; y < ch / 2; ++y) {
      const int src_y = flip ? (ch / 2 - 1 - y) : y;
      const BYTE* row = data + static_cast<size_t>(ch) * abs_stride +
                        static_cast<size_t>(src_y) * abs_stride;
      std::memcpy(uv_out + static_cast<size_t>(y) * cw, row,
                  static_cast<size_t>(cw));
    }
    buffer->Unlock();

    std::vector<uint8_t> bgra(static_cast<size_t>(cw) * static_cast<size_t>(ch) * 4);
    if (!Nv12ToBgra(nv12.data(), cw, cw, ch, bgra.data(), bgra.size())) {
      *error = "NV12 转 BGRA 失败";
      return false;
    }
    if (!writer.Encode(bgra.data(), cw, ch, cw * 4, kDecodeMaxLongSide,
                       kDecodeJpegQuality, jpeg, true)) {
      *error = "解码画面压 JPEG 失败";
      return false;
    }
    return true;
  }

  /// 抽干解码器现有输出；`got_picture` 表示这次拿到了画面。
  bool Drain(std::vector<uint8_t>* jpeg, bool* got_picture, std::string* error) {
    *got_picture = false;
    for (int guard = 0; guard < 8; ++guard) {
      MFT_OUTPUT_DATA_BUFFER out_buffer = {};
      out_buffer.dwStreamID = output_id;
      DWORD status = 0;
      HRESULT hr = transform->ProcessOutput(0, 1, &out_buffer, &status);
      if (hr == MF_E_TRANSFORM_NEED_MORE_INPUT) {
        if (out_buffer.pSample != nullptr) out_buffer.pSample->Release();
        return true;
      }
      if (hr == MF_E_TRANSFORM_STREAM_CHANGE) {
        if (out_buffer.pSample != nullptr) out_buffer.pSample->Release();
        output_ready = false;
        if (!EnsureOutputType(error)) return false;
        continue;
      }
      if (FAILED(hr)) {
        if (out_buffer.pSample != nullptr) out_buffer.pSample->Release();
        *error = HResultText("取解码输出", hr);
        return false;
      }
      if (out_buffer.pSample == nullptr) {
        if (out_buffer.pEvents != nullptr) out_buffer.pEvents->Release();
        continue;
      }
      ComPtr<IMFSample> sample;
      sample.Attach(out_buffer.pSample);
      if (out_buffer.pEvents != nullptr) out_buffer.pEvents->Release();
      *got_picture = true;
      const bool ok = BufferToJpeg(sample.Get(), jpeg, error);
      if (!ok) return false;
      // 只取最新一张：排队的旧画面显示出来只会更滞后。
      continue;
    }
    return true;
  }
};

H264Decoder::H264Decoder() : impl_(new Impl()) {}

H264Decoder::~H264Decoder() { Stop(); }

bool H264Decoder::running() const { return impl_ != nullptr && impl_->running; }

void H264Decoder::Stop() {
  if (!impl_) return;
  impl_->Reset();
  impl_->nv12.clear();
}

bool H264Decoder::Decode(const uint8_t* annexb, size_t size, int64_t timestamp_ms,
                         std::vector<uint8_t>* jpeg, std::string* error) {
  if (impl_ == nullptr) return false;
  if (jpeg == nullptr || error == nullptr) return false;
  jpeg->clear();
  error->clear();
  if (annexb == nullptr || size == 0) return false;

  if (!impl_->running) {
    std::vector<uint8_t> params;
    if (!ExtractParameterSets(annexb, size, &params)) {
      *error = "这一帧里没有 SPS/PPS，无法建立解码器";
      return false;
    }
    if (!impl_->Start(params, error)) return false;
    impl_->base_time_ms = timestamp_ms;
  }

  // 时间轴：以首帧为基准，按毫秒换算成 100ns（MF 的 REFERENCE_TIME）。
  int64_t delta_ms = timestamp_ms - impl_->base_time_ms;
  if (delta_ms < 0) delta_ms = 0;
  if (impl_->last_time_ms >= 0 && delta_ms <= impl_->last_time_ms) {
    // 同毫秒多帧 / 时间戳回绕：给个最小步进，避免解码器当成重复帧丢弃。
    delta_ms = impl_->last_time_ms + 1;
  }
  impl_->last_time_ms = delta_ms;

  ComPtr<IMFSample> sample;
  HRESULT hr = MFCreateSample(&sample);
  if (FAILED(hr) || sample == nullptr) {
    *error = HResultText("创建解码样本", hr);
    return false;
  }
  ComPtr<IMFMediaBuffer> buffer;
  hr = MFCreateMemoryBuffer(static_cast<DWORD>(size), &buffer);
  if (FAILED(hr) || buffer == nullptr) {
    *error = HResultText("创建解码缓冲", hr);
    return false;
  }
  BYTE* target = nullptr;
  hr = buffer->Lock(&target, nullptr, nullptr);
  if (FAILED(hr) || target == nullptr) {
    *error = HResultText("锁定解码缓冲", hr);
    return false;
  }
  std::memcpy(target, annexb, size);
  buffer->Unlock();
  buffer->SetCurrentLength(static_cast<DWORD>(size));
  sample->AddBuffer(buffer.Get());
  sample->SetSampleTime(static_cast<LONGLONG>(delta_ms) * 10000);
  sample->SetSampleDuration(10000 * 1000 / 30);

  hr = impl_->transform->ProcessInput(impl_->input_id, sample.Get(), 0);
  if (hr == MF_E_NOTACCEPTING) {
    // 上一帧的输出还堵着：先抽干再喂一次。
    std::vector<uint8_t> pending;
    bool got = false;
    if (!impl_->Drain(&pending, &got, error)) return false;
    hr = impl_->transform->ProcessInput(impl_->input_id, sample.Get(), 0);
  }
  if (FAILED(hr)) {
    *error = HResultText("喂入解码数据", hr);
    // 解码器进坏状态：下一帧重建。
    Stop();
    return false;
  }

  if (!impl_->EnsureOutputType(error)) {
    Stop();
    return false;
  }

  bool got_picture = false;
  if (!impl_->Drain(jpeg, &got_picture, error)) {
    Stop();
    return false;
  }
  if (!got_picture) {
    // 解码器攒延迟 / 需要更多数据才能出图：不算错误，这一帧没有画面。
    jpeg->clear();
  }
  return true;
}

bool H264DecoderAvailable(std::string* detail) {
  if (detail != nullptr) detail->clear();
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    if (detail != nullptr) *detail = "Media Foundation 初始化失败";
    return false;
  }
  ComPtr<IMFTransform> transform;
  const HRESULT hr = CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(&transform));
  if (FAILED(hr) || transform == nullptr) {
    if (detail != nullptr) *detail = HResultText("探测 H.264 解码器", hr);
    return false;
  }
  if (detail != nullptr) *detail = "Media Foundation H.264 解码可用";
  return true;
}

}  // namespace mesh_video

#else  // 非 Windows：云端静态检查只有桩

namespace mesh_video {

struct H264Decoder::Impl {};

H264Decoder::H264Decoder() : impl_(new Impl()) {}
H264Decoder::~H264Decoder() = default;
bool H264Decoder::running() const { return false; }
void H264Decoder::Stop() {}

bool H264Decoder::Decode(const uint8_t*, size_t, int64_t, std::vector<uint8_t>* jpeg,
                         std::string* error) {
  if (jpeg != nullptr) jpeg->clear();
  if (error != nullptr) *error = "当前平台没有 H.264 解码器";
  return false;
}

bool H264DecoderAvailable(std::string* detail) {
  if (detail != nullptr) *detail = "当前平台没有 H.264 解码器";
  return false;
}

}  // namespace mesh_video

#endif
