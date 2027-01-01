#include "h264_encoder.h"

#include <cstdio>
#include <cstring>

#if defined(_WIN32)

#include <windows.h>  // NOLINT(build/include_order)

#include <codecapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mftransform.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>

#include <mutex>

#include "h264_pixel_convert.h"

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

/// 扫描 Annex-B 码流里是否含 IDR（NAL type 5）。
bool ContainsIdr(const std::vector<uint8_t>& data) {
  const size_t size = data.size();
  for (size_t i = 0; i + 3 < size; ++i) {
    if (data[i] != 0 || data[i + 1] != 0) continue;
    size_t nal_start = 0;
    if (data[i + 2] == 1) {
      nal_start = i + 3;
    } else if (i + 4 < size && data[i + 2] == 0 && data[i + 3] == 1) {
      nal_start = i + 4;
    } else {
      continue;
    }
    if (nal_start >= size) break;
    const int type = data[nal_start] & 0x1F;
    if (type == 5) return true;
    if (type == 1) return false;  // 先出现非 IDR 切片，说明这帧不是关键帧
  }
  return false;
}

HRESULT PickH264OutputType(IMFTransform* transform, IMFMediaType** out) {
  if (transform == nullptr || out == nullptr) return E_POINTER;
  for (DWORD i = 0;; ++i) {
    IMFMediaType* type = nullptr;
    const HRESULT hr = transform->GetOutputAvailableType(0, i, &type);
    if (hr == MF_E_NO_MORE_TYPES) return MF_E_NO_MORE_TYPES;
    if (FAILED(hr)) return hr;
    GUID subtype = GUID_NULL;
    if (SUCCEEDED(type->GetGUID(MF_MT_SUBTYPE, &subtype)) &&
        subtype == MFVideoFormat_H264) {
      *out = type;
      return S_OK;
    }
    type->Release();
  }
}

}  // namespace

struct H264Encoder::Impl {
  ComPtr<IMFTransform> transform;
  ComPtr<ICodecAPI> codec_api;
  int width = 0;
  int height = 0;
  int fps = 15;
  int key_interval = 30;
  LONGLONG frame_index = 0;
  bool running = false;
  bool provides_samples = false;
  DWORD output_buffer_size = 0;
  bool header_sent = false;
  bool force_keyframe = false;
  std::vector<uint8_t> sequence_header;
  std::vector<uint8_t> nv12;
  std::vector<uint8_t> scaled;
};

H264Encoder::H264Encoder() : impl_(std::make_unique<Impl>()) {}

H264Encoder::~H264Encoder() { Stop(); }

bool H264Encoder::running() const { return impl_ != nullptr && impl_->running; }

int H264Encoder::width() const { return impl_ == nullptr ? 0 : impl_->width; }

int H264Encoder::height() const { return impl_ == nullptr ? 0 : impl_->height; }

bool H264Encoder::Start(int width, int height, int fps, int bitrate_bps,
                        int keyframe_interval, std::string* error) {
  auto fail = [error](const std::string& message) {
    if (error != nullptr) *error = message;
    return false;
  };
  Stop();
  if (width <= 0 || height <= 0 || (width % 2) != 0 || (height % 2) != 0) {
    return fail("H.264 编码器要求宽高为正偶数");
  }
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    return fail(HResultText("Media Foundation 初始化", g_mf_result));
  }

  Impl& s = *impl_;
  s.width = width;
  s.height = height;
  s.fps = fps > 0 ? fps : 15;
  s.key_interval = keyframe_interval > 0 ? keyframe_interval : 30;
  s.frame_index = 0;
  s.header_sent = false;

  HRESULT hr = CoCreateInstance(CLSID_CMSH264EncoderMFT, nullptr,
                                CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&s.transform));
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("创建 H.264 编码器", hr));
  }

  ComPtr<IMFMediaType> output_type;
  hr = PickH264OutputType(s.transform.Get(), output_type.GetAddressOf());
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("枚举 H.264 输出类型", hr));
  }

  // 输入：NV12，固定分辨率与帧率，逐帧独立（不做 B 帧，低延迟）。
  ComPtr<IMFMediaType> input_type;
  hr = MFCreateMediaType(input_type.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建输入类型", hr));
  input_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  input_type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_NV12);
  MFSetAttributeSize(input_type.Get(), MF_MT_FRAME_SIZE,
                     static_cast<UINT32>(width), static_cast<UINT32>(height));
  MFSetAttributeRatio(input_type.Get(), MF_MT_FRAME_RATE,
                      static_cast<UINT32>(s.fps), 1);
  MFSetAttributeRatio(input_type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  input_type->SetUINT32(MF_MT_INTERLACE_MODE,
                        static_cast<UINT32>(MFVideoInterlace_Progressive));
  input_type->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
  hr = s.transform->SetInputType(0, input_type.Get(), 0);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("设置 H.264 输入类型", hr));
  }

  const int bitrate =
      bitrate_bps > 0 ? bitrate_bps : static_cast<int>(
                                          static_cast<int64_t>(width) * height * 2);
  output_type->SetUINT32(MF_MT_AVG_BITRATE, static_cast<UINT32>(bitrate));
  MFSetAttributeSize(output_type.Get(), MF_MT_FRAME_SIZE,
                     static_cast<UINT32>(width), static_cast<UINT32>(height));
  MFSetAttributeRatio(output_type.Get(), MF_MT_FRAME_RATE,
                      static_cast<UINT32>(s.fps), 1);
  MFSetAttributeRatio(output_type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  output_type->SetUINT32(MF_MT_INTERLACE_MODE,
                         static_cast<UINT32>(MFVideoInterlace_Progressive));
  output_type->SetUINT32(MF_MT_MPEG2_PROFILE,
                         static_cast<UINT32>(eAVEncH264VProfile_Main));
  hr = s.transform->SetOutputType(0, output_type.Get(), 0);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("设置 H.264 输出类型", hr));
  }

  // SPS/PPS：MFT 把它挂在输出类型的 MPEG_SEQUENCE_HEADER 上，必须自己拼到
  // 首个 IDR 前面，否则对端 MediaCodec 拿不到参数集、只能黑屏。
  s.sequence_header.clear();
  UINT32 seq_size = 0;
  if (SUCCEEDED(output_type->GetBlobSize(MF_MT_MPEG_SEQUENCE_HEADER,
                                        &seq_size)) &&
      seq_size > 0) {
    std::vector<uint8_t> blob(seq_size, 0);
    if (SUCCEEDED(output_type->GetBlob(MF_MT_MPEG_SEQUENCE_HEADER, blob.data(),
                                       seq_size, nullptr))) {
      s.sequence_header = blob;
    }
  }

  if (SUCCEEDED(s.transform.As(&s.codec_api)) && s.codec_api != nullptr) {
    VARIANT var;
    VariantInit(&var);
    var.vt = VT_UI4;
    var.ulVal = eAVEncCommonRateControlMode_CBR;
    s.codec_api->SetValue(&CODECAPI_AVEncCommonRateControlMode, &var);
    var.ulVal = static_cast<ULONG>(bitrate);
    s.codec_api->SetValue(&CODECAPI_AVEncCommonMeanBitRate, &var);
    var.ulVal = static_cast<ULONG>(s.key_interval);
    s.codec_api->SetValue(&CODECAPI_AVEncMPVGOPSize, &var);
    var.ulVal = 0;
    s.codec_api->SetValue(&CODECAPI_AVEncMPVDefaultBPictureCount, &var);
    var.vt = VT_BOOL;
    var.boolVal = VARIANT_TRUE;
    s.codec_api->SetValue(&CODECAPI_AVEncCommonLowLatency, &var);
    VariantClear(&var);
  }

  MFT_OUTPUT_STREAM_INFO stream_info = {};
  hr = s.transform->GetOutputStreamInfo(0, &stream_info);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("读取编码器输出流信息", hr));
  }
  s.provides_samples =
      (stream_info.dwFlags & MFT_OUTPUT_STREAM_PROVIDES_SAMPLES) != 0;
  const size_t nv12_size = static_cast<size_t>(width) * height * 3 / 2;
  const DWORD nv12_size_dword = static_cast<DWORD>(nv12_size);
  s.output_buffer_size =
      stream_info.cbSize > nv12_size_dword ? stream_info.cbSize : nv12_size_dword;
  s.nv12.assign(nv12_size, 0);
  s.scaled.clear();
  s.running = true;
  return true;
}

void H264Encoder::Stop() {
  if (impl_ == nullptr) return;
  Impl& s = *impl_;
  s.running = false;
  if (s.transform != nullptr) {
    s.transform->ProcessMessage(MFT_MESSAGE_NOTIFY_END_OF_STREAM, 0);
    s.transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
  }
  s.codec_api.Reset();
  s.transform.Reset();
  s.sequence_header.clear();
  s.nv12.clear();
  s.scaled.clear();
  s.header_sent = false;
  s.frame_index = 0;
}

bool H264Encoder::RequestKeyFrame() {
  if (impl_ == nullptr || !impl_->running) return false;
  if (impl_->codec_api == nullptr) {
    impl_->force_keyframe = true;
    return true;
  }
  VARIANT var;
  VariantInit(&var);
  var.vt = VT_UI4;
  var.ulVal = 1;
  const HRESULT hr =
      impl_->codec_api->SetValue(&CODECAPI_AVEncVideoForceKeyFrame, &var);
  VariantClear(&var);
  if (FAILED(hr)) {
    impl_->force_keyframe = true;
    return false;
  }
  return true;
}

bool H264Encoder::Encode(const uint8_t* bgra, int src_stride, int src_width,
                         int src_height, std::vector<uint8_t>* annexb,
                         bool* keyframe, std::string* error) {
  auto fail = [error](const std::string& message) {
    if (error != nullptr) *error = message;
    return false;
  };
  if (annexb != nullptr) annexb->clear();
  if (keyframe != nullptr) *keyframe = false;
  if (impl_ == nullptr || !impl_->running) return fail("H.264 编码器未启动");
  Impl& s = *impl_;

  if (!ScaleBgraToNv12(bgra, src_stride, src_width, src_height, s.width, s.height,
                       s.nv12.data(), s.nv12.size(), &s.scaled)) {
    return fail("BGRA 转 NV12 失败（尺寸或缓冲不合法）");
  }

  ComPtr<IMFSample> sample;
  HRESULT hr = MFCreateSample(sample.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建输入样本", hr));
  ComPtr<IMFMediaBuffer> buffer;
  hr = MFCreateMemoryBuffer(static_cast<DWORD>(s.nv12.size()),
                            buffer.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建输入缓冲", hr));
  BYTE* dst = nullptr;
  hr = buffer->Lock(&dst, nullptr, nullptr);
  if (FAILED(hr)) return fail(HResultText("锁定输入缓冲", hr));
  std::memcpy(dst, s.nv12.data(), s.nv12.size());
  buffer->Unlock();
  buffer->SetCurrentLength(static_cast<DWORD>(s.nv12.size()));
  sample->AddBuffer(buffer.Get());

  const LONGLONG duration = 10000000LL / (s.fps > 0 ? s.fps : 15);
  sample->SetSampleTime(s.frame_index * duration);
  sample->SetSampleDuration(duration);
  const bool want_key =
      s.force_keyframe || (s.key_interval > 0 && s.frame_index == 0) ||
      (s.key_interval > 0 && (s.frame_index % s.key_interval) == 0);
  if (want_key) {
    sample->SetUINT32(MFSampleExtension_CleanPoint, TRUE);
    s.force_keyframe = false;
  }
  ++s.frame_index;

  hr = s.transform->ProcessInput(0, sample.Get(), 0);
  if (hr == MF_E_NOTACCEPTING) {
    // 先取走已产出的数据再重试一次输入。
    MFT_OUTPUT_DATA_BUFFER drain = {};
    DWORD status = 0;
    (void)s.transform->ProcessOutput(0, 1, &drain, &status);
    if (drain.pSample != nullptr) drain.pSample->Release();
    if (drain.pEvents != nullptr) drain.pEvents->Release();
    hr = s.transform->ProcessInput(0, sample.Get(), 0);
  }
  if (FAILED(hr)) return fail(HResultText("编码器接收输入", hr));

  std::vector<uint8_t> payload;
  for (;;) {
    MFT_OUTPUT_DATA_BUFFER out = {};
    out.dwStreamID = 0;
    IMFSample* out_sample = nullptr;
    if (!s.provides_samples) {
      ComPtr<IMFSample> created;
      if (FAILED(MFCreateSample(created.GetAddressOf()))) break;
      ComPtr<IMFMediaBuffer> out_buffer;
      if (FAILED(MFCreateMemoryBuffer(s.output_buffer_size,
                                       out_buffer.GetAddressOf()))) {
        break;
      }
      created->AddBuffer(out_buffer.Get());
      created->AddRef();  // ProcessOutput 之后由我们释放
      out_sample = created.Get();
    }
    out.pSample = out_sample;
    DWORD status = 0;
    const HRESULT out_hr = s.transform->ProcessOutput(0, 1, &out, &status);
    if (out_hr == MF_E_TRANSFORM_NEED_MORE_INPUT) {
      if (out.pSample != nullptr) out.pSample->Release();
      if (out.pEvents != nullptr) out.pEvents->Release();
      break;
    }
    if (out_hr == MF_E_TRANSFORM_STREAM_CHANGE) {
      if (out.pSample != nullptr) out.pSample->Release();
      if (out.pEvents != nullptr) out.pEvents->Release();
      ComPtr<IMFMediaType> next;
      if (s.transform->GetOutputAvailableType(0, 0, next.GetAddressOf()) == S_OK) {
        s.transform->SetOutputType(0, next.Get(), 0);
      }
      continue;
    }
    if (FAILED(out_hr)) {
      if (out.pSample != nullptr) out.pSample->Release();
      if (out.pEvents != nullptr) out.pEvents->Release();
      return fail(HResultText("编码器产出数据", out_hr));
    }
    if (out.pSample != nullptr) {
      ComPtr<IMFMediaBuffer> contiguous;
      if (SUCCEEDED(out.pSample->ConvertToContiguousBuffer(
              contiguous.GetAddressOf())) &&
          contiguous != nullptr) {
        BYTE* data = nullptr;
        DWORD length = 0;
        if (SUCCEEDED(contiguous->Lock(&data, nullptr, &length)) &&
            data != nullptr && length > 0) {
          payload.insert(payload.end(), data, data + length);
          contiguous->Unlock();
        }
      }
      out.pSample->Release();
    }
    if (out.pEvents != nullptr) out.pEvents->Release();
  }

  if (payload.empty()) return true;  // 编码器还在攒，没数据可发

  const bool is_key = ContainsIdr(payload);
  if (annexb != nullptr) {
    if (is_key && !s.header_sent && !s.sequence_header.empty()) {
      annexb->reserve(s.sequence_header.size() + payload.size());
      annexb->insert(annexb->end(), s.sequence_header.begin(),
                     s.sequence_header.end());
      s.header_sent = true;
    }
    annexb->insert(annexb->end(), payload.begin(), payload.end());
  }
  if (keyframe != nullptr) *keyframe = is_key;
  return true;
}

bool H264EncoderAvailable(std::string* detail) {
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    if (detail != nullptr) *detail = HResultText("Media Foundation 初始化", g_mf_result);
    return false;
  }
  ComPtr<IMFTransform> transform;
  const HRESULT hr = CoCreateInstance(CLSID_CMSH264EncoderMFT, nullptr,
                                      CLSCTX_INPROC_SERVER,
                                      IID_PPV_ARGS(&transform));
  if (FAILED(hr)) {
    if (detail != nullptr) *detail = HResultText("创建 H.264 编码器", hr);
    return false;
  }
  if (detail != nullptr) *detail = "Media Foundation H.264 MFT 可用";
  return true;
}

}  // namespace mesh_video

#else  // !_WIN32

namespace mesh_video {

struct H264Encoder::Impl {};

H264Encoder::H264Encoder() : impl_(std::make_unique<Impl>()) {}
H264Encoder::~H264Encoder() = default;

bool H264Encoder::running() const { return false; }
int H264Encoder::width() const { return 0; }
int H264Encoder::height() const { return 0; }

bool H264Encoder::Start(int width, int height, int fps, int bitrate_bps,
                        int keyframe_interval, std::string* error) {
  (void)width;
  (void)height;
  (void)fps;
  (void)bitrate_bps;
  (void)keyframe_interval;
  if (error != nullptr) *error = "H.264 编码仅在 Windows 侧车提供";
  return false;
}

void H264Encoder::Stop() {}

bool H264Encoder::RequestKeyFrame() { return false; }

bool H264Encoder::Encode(const uint8_t* bgra, int src_stride, int src_width,
                         int src_height, std::vector<uint8_t>* annexb,
                         bool* keyframe, std::string* error) {
  (void)bgra;
  (void)src_stride;
  (void)src_width;
  (void)src_height;
  if (annexb != nullptr) annexb->clear();
  if (keyframe != nullptr) *keyframe = false;
  if (error != nullptr) *error = "H.264 编码仅在 Windows 侧车提供";
  return false;
}

bool H264EncoderAvailable(std::string* detail) {
  if (detail != nullptr) *detail = "非 Windows 平台无 Media Foundation";
  return false;
}

}  // namespace mesh_video

#endif  // _WIN32
