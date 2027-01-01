#include "aac_encoder.h"

#include <cstdio>
#include <cstring>

#if defined(_WIN32)

#include <windows.h>  // NOLINT(build/include_order)

#include <codecapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mmreg.h>
#include <mftransform.h>
#include <wmcodecdsp.h>
#include <wrl/client.h>

#include <mutex>

#include "aac_mft.h"
#include "audio_adts.h"

using Microsoft::WRL::ComPtr;

namespace mesh_audio {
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

/// AAC-LC 的 profileLevelIndication：0x29 是「LC，L2」的标准取值。
constexpr UINT32 kAacProfileLc = 0x29;

int DefaultBitrate(int sample_rate, int channels) {
  // 单声道 64k、立体声 128k；采样率低于 24k 的（语音场景）再减半，
  // 免得给 8kHz 单声道塞 64k 的码率，白白浪费带宽还引不进更多音质。
  int base = channels >= 2 ? 128000 : 64000;
  if (sample_rate > 0 && sample_rate < 24000) base /= 2;
  return base;
}

}  // namespace

struct AacEncoder::Impl {
  ComPtr<IMFTransform> transform;
  int sample_rate = 0;
  int channels = 0;
  int bitrate = 0;
  bool running = false;
  bool provides_samples = false;
  DWORD output_buffer_size = 0;
  LONGLONG frame_index = 0;
  std::vector<uint8_t> pending;  // 不足一帧时攒着的 PCM

  /// 抽干编码器现有输出，把 ADTS 字节拼到 `out`。
  ///
  /// `provides_samples` 为真时由 MFT 自己给样本（我们要 Release），为假时我们
  /// 提供缓冲、MFT 往里写（不能 Attach，否则 double free）。这段差异是 MF 里
  /// 最容易写错的地方，所以只写一份、两处共用。
  bool Drain(std::vector<uint8_t>* out, std::string* error) {
    for (int guard = 0; guard < 16; ++guard) {
      MFT_OUTPUT_DATA_BUFFER buffer = {};
      buffer.dwStreamID = 0;
      ComPtr<IMFSample> own_sample;
      ComPtr<IMFMediaBuffer> own_buffer;
      if (!provides_samples) {
        HRESULT hr = MFCreateSample(own_sample.GetAddressOf());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("创建 AAC 输出样本", hr);
          return false;
        }
        hr = MFCreateMemoryBuffer(output_buffer_size,
                                  own_buffer.GetAddressOf());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("创建 AAC 输出缓冲", hr);
          return false;
        }
        hr = own_sample->AddBuffer(own_buffer.Get());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("挂接 AAC 输出缓冲", hr);
          return false;
        }
        buffer.pSample = own_sample.Get();
      }

      DWORD status = 0;
      const HRESULT hr = transform->ProcessOutput(0, 1, &buffer, &status);
      if (hr == MF_E_TRANSFORM_NEED_MORE_INPUT) {
        if (buffer.pEvents != nullptr) buffer.pEvents->Release();
        return true;
      }
      if (FAILED(hr)) {
        if (buffer.pEvents != nullptr) buffer.pEvents->Release();
        if (error != nullptr) *error = HResultText("取 AAC 编码输出", hr);
        return false;
      }

      ComPtr<IMFSample> produced;
      if (provides_samples) {
        if (buffer.pSample == nullptr) {
          if (buffer.pEvents != nullptr) buffer.pEvents->Release();
          return true;
        }
        produced.Attach(buffer.pSample);
      }
      if (buffer.pEvents != nullptr) buffer.pEvents->Release();
      IMFSample* sample = provides_samples ? produced.Get() : own_sample.Get();
      if (sample == nullptr) return true;

      ComPtr<IMFMediaBuffer> contiguous;
      const HRESULT convert_hr = sample->ConvertToContiguousBuffer(&contiguous);
      if (FAILED(convert_hr) || contiguous == nullptr) {
        if (error != nullptr) {
          *error = HResultText("取 AAC 输出缓冲", convert_hr);
        }
        return false;
      }
      BYTE* data = nullptr;
      DWORD length = 0;
      const HRESULT lock_hr = contiguous->Lock(&data, nullptr, &length);
      if (FAILED(lock_hr) || data == nullptr) {
        if (error != nullptr) *error = HResultText("锁定 AAC 输出", lock_hr);
        return false;
      }
      if (length > 0 && out != nullptr) {
        out->insert(out->end(), data, data + length);
      }
      contiguous->Unlock();
    }
    return true;
  }
};

AacEncoder::AacEncoder() : impl_(std::make_unique<Impl>()) {}

AacEncoder::~AacEncoder() { Stop(); }

bool AacEncoder::running() const { return impl_ != nullptr && impl_->running; }

int AacEncoder::sample_rate() const {
  return impl_ == nullptr ? 0 : impl_->sample_rate;
}

int AacEncoder::channels() const { return impl_ == nullptr ? 0 : impl_->channels; }

bool AacEncoder::Start(int sample_rate, int channels, int bitrate_bps,
                       std::string* error) {
  auto fail = [error](const std::string& message) {
    if (error != nullptr) *error = message;
    return false;
  };
  Stop();
  if (AdtsSampleRateIndex(sample_rate) < 0) {
    return fail("AAC 不支持该采样率（ADTS 只认标准档位）");
  }
  if (channels != 1 && channels != 2) {
    return fail("AAC 上行只做单声道 / 立体声");
  }
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    return fail(HResultText("Media Foundation 初始化", g_mf_result));
  }

  Impl& s = *impl_;
  s.sample_rate = sample_rate;
  s.channels = channels;
  s.bitrate =
      bitrate_bps > 0 ? bitrate_bps : DefaultBitrate(sample_rate, channels);
  s.frame_index = 0;
  s.pending.clear();

  std::string activate_error;
  HRESULT hr = ActivateAacTransform(true, s.transform.GetAddressOf(),
                                    &activate_error);
  if (FAILED(hr) || s.transform == nullptr) {
    s.transform.Reset();
    return fail(activate_error.empty() ? HResultText("创建 AAC 编码器", hr)
                                       : activate_error);
  }

  // 编码器必须先定输出类型，再定输入类型（MF 的编码器约定）。
  ComPtr<IMFMediaType> output_type;
  hr = MFCreateMediaType(output_type.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建 AAC 输出类型", hr));
  output_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  output_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
  output_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND,
                         static_cast<UINT32>(sample_rate));
  output_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS,
                         static_cast<UINT32>(channels));
  output_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  output_type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                         static_cast<UINT32>(s.bitrate / 8));
  // 负载类型 1 = ADTS：让 MFT 自己加 7 字节头，线上就只有一种封装。
  output_type->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 1);
  output_type->SetUINT32(MF_MT_AAC_AUDIO_PROFILE_LEVEL_INDICATION, kAacProfileLc);
  hr = s.transform->SetOutputType(0, output_type.Get(), 0);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("设置 AAC 输出类型", hr));
  }

  ComPtr<IMFMediaType> input_type;
  hr = MFCreateMediaType(input_type.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建 AAC 输入类型", hr));
  input_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  input_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  input_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND,
                        static_cast<UINT32>(sample_rate));
  input_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, static_cast<UINT32>(channels));
  input_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  input_type->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT,
                        static_cast<UINT32>(channels * 2));
  input_type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND,
                        static_cast<UINT32>(sample_rate * channels * 2));
  input_type->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
  hr = s.transform->SetInputType(0, input_type.Get(), 0);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("设置 AAC 输入类型", hr));
  }

  MFT_OUTPUT_STREAM_INFO stream_info = {};
  hr = s.transform->GetOutputStreamInfo(0, &stream_info);
  if (FAILED(hr)) {
    s.transform.Reset();
    return fail(HResultText("读取 AAC 输出流信息", hr));
  }
  s.provides_samples =
      (stream_info.dwFlags & MFT_OUTPUT_STREAM_PROVIDES_SAMPLES) != 0;
  // ADTS 帧最大 8191 字节，缓冲给足；MFT 报的 cbSize 更大就取更大。
  constexpr DWORD kMaxAdtsBytes = 8191;
  s.output_buffer_size =
      stream_info.cbSize > kMaxAdtsBytes ? stream_info.cbSize : kMaxAdtsBytes;
  s.transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
  s.transform->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
  s.transform->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
  s.running = true;
  return true;
}

void AacEncoder::Stop() {
  if (impl_ == nullptr) return;
  Impl& s = *impl_;
  s.running = false;
  if (s.transform != nullptr) {
    s.transform->ProcessMessage(MFT_MESSAGE_NOTIFY_END_OF_STREAM, 0);
    s.transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
  }
  s.transform.Reset();
  s.pending.clear();
  s.frame_index = 0;
  s.sample_rate = 0;
  s.channels = 0;
}

bool AacEncoder::Encode(const uint8_t* pcm, size_t size,
                        std::vector<uint8_t>* adts, std::string* error) {
  auto fail = [error](const std::string& message) {
    if (error != nullptr) *error = message;
    return false;
  };
  if (adts != nullptr) adts->clear();
  if (impl_ == nullptr || !impl_->running) return fail("AAC 编码器未启动");
  if (pcm == nullptr || size == 0) return true;
  Impl& s = *impl_;
  const size_t block = static_cast<size_t>(s.channels) * 2;

  // 不足整帧的字节先攒着：半帧喂进去会被 MFT 拒绝。
  s.pending.insert(s.pending.end(), pcm, pcm + size);
  const size_t usable = s.pending.size() - (s.pending.size() % block);
  if (usable == 0) return true;
  const std::vector<uint8_t> chunk(s.pending.begin(),
                                   s.pending.begin() +
                                       static_cast<std::ptrdiff_t>(usable));
  s.pending.erase(s.pending.begin(),
                  s.pending.begin() + static_cast<std::ptrdiff_t>(usable));

  ComPtr<IMFSample> sample;
  HRESULT hr = MFCreateSample(sample.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建 AAC 输入样本", hr));
  ComPtr<IMFMediaBuffer> buffer;
  hr = MFCreateMemoryBuffer(static_cast<DWORD>(chunk.size()),
                            buffer.GetAddressOf());
  if (FAILED(hr)) return fail(HResultText("创建 AAC 输入缓冲", hr));
  BYTE* target = nullptr;
  hr = buffer->Lock(&target, nullptr, nullptr);
  if (FAILED(hr) || target == nullptr) {
    return fail(HResultText("锁定 AAC 输入缓冲", hr));
  }
  std::memcpy(target, chunk.data(), chunk.size());
  buffer->Unlock();
  buffer->SetCurrentLength(static_cast<DWORD>(chunk.size()));
  sample->AddBuffer(buffer.Get());

  const int samples = static_cast<int>(chunk.size() / block);
  sample->SetSampleTime(s.frame_index * 10000LL * 1000 / s.sample_rate);
  sample->SetSampleDuration(static_cast<LONGLONG>(samples) * 10000LL * 1000 /
                            s.sample_rate);
  s.frame_index += 1;

  hr = s.transform->ProcessInput(0, sample.Get(), 0);
  if (hr == MF_E_NOTACCEPTING) {
    // MFT 还堵着上一段输出：先抽干净（这段字节确实还没被上层取走，直接丢掉，
    // 因为 `adts` 是调用方每次新建的，留也留不住），再喂一次。
    std::vector<uint8_t> dropped;
    if (!s.Drain(&dropped, error)) return false;
    hr = s.transform->ProcessInput(0, sample.Get(), 0);
  }
  if (FAILED(hr)) return fail(HResultText("喂入 AAC 数据", hr));
  return s.Drain(adts, error);
}

bool AacEncoderAvailable(std::string* detail) {
  if (detail != nullptr) detail->clear();
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    if (detail != nullptr) *detail = "Media Foundation 初始化失败";
    return false;
  }
  ComPtr<IMFTransform> transform;
  std::string activate_error;
  const HRESULT hr =
      ActivateAacTransform(true, transform.GetAddressOf(), &activate_error);
  if (FAILED(hr) || transform == nullptr) {
    if (detail != nullptr) {
      *detail = activate_error.empty() ? HResultText("探测 AAC 编码器", hr)
                                       : activate_error;
    }
    return false;
  }
  if (detail != nullptr) *detail = "Media Foundation AAC 编码可用";
  return true;
}

}  // namespace mesh_audio

#else  // 非 Windows：云端静态检查只有桩

namespace mesh_audio {

struct AacEncoder::Impl {};

AacEncoder::AacEncoder() : impl_(std::make_unique<Impl>()) {}
AacEncoder::~AacEncoder() = default;
bool AacEncoder::running() const { return false; }
int AacEncoder::sample_rate() const { return 0; }
int AacEncoder::channels() const { return 0; }
void AacEncoder::Stop() {}

bool AacEncoder::Start(int, int, int, std::string* error) {
  if (error != nullptr) *error = "当前平台没有 AAC 编码器";
  return false;
}

bool AacEncoder::Encode(const uint8_t*, size_t, std::vector<uint8_t>* adts,
                        std::string* error) {
  if (adts != nullptr) adts->clear();
  if (error != nullptr) *error = "当前平台没有 AAC 编码器";
  return false;
}

bool AacEncoderAvailable(std::string* detail) {
  if (detail != nullptr) *detail = "当前平台没有 AAC 编码器";
  return false;
}

}  // namespace mesh_audio

#endif
