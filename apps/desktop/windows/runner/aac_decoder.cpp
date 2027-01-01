#include "aac_decoder.h"

#include <cstdio>
#include <cstring>

#if defined(_WIN32)

#include <windows.h>  // NOLINT(build/include_order)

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

/// MF AAC 解码器要求的 HEAACWAVEINFO：WAVEFORMATEX + 4 个附加字段，共 32 字节。
///
/// 少写这几个字段解码器会直接拒绝输入类型；payload type 传 1（ADTS）才算和
/// 我们线上封装对上。
struct HeaacWaveInfo {
  WAVEFORMATEX wfx;
  WORD payload_type;
  WORD audio_profile_level_indication;
  WORD struct_type;
  DWORD reserved1;
  DWORD reserved2;
};

}  // namespace

struct AacDecoder::Impl {
  ComPtr<IMFTransform> transform;
  ComPtr<IMFMediaType> output_type;
  int sample_rate = 0;
  int channels = 0;
  int profile = -1;
  bool input_ready = false;
  bool output_ready = false;
  bool provides_samples = false;
  DWORD output_buffer_size = 0;
  LONGLONG frame_index = 0;

  void Reset() {
    if (transform != nullptr) {
      transform->ProcessMessage(MFT_MESSAGE_NOTIFY_END_OF_STREAM, 0);
      transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
    }
    transform.Reset();
    output_type.Reset();
    sample_rate = 0;
    channels = 0;
    profile = -1;
    input_ready = false;
    output_ready = false;
    frame_index = 0;
  }

  bool EnsureOutputType(std::string* error) {
    if (output_ready) return true;
    for (DWORD index = 0;; ++index) {
      ComPtr<IMFMediaType> candidate;
      const HRESULT hr = transform->GetOutputAvailableType(0, index, &candidate);
      if (FAILED(hr) || candidate == nullptr) break;
      GUID subtype = GUID_NULL;
      if (FAILED(candidate->GetGUID(MF_MT_SUBTYPE, &subtype))) continue;
      // 只接 16bit PCM：8bit / float 还得再转一道，而 MF 的 AAC 解码器本来
      // 就能直接给 16bit，没必要绕。
      if (subtype != MFAudioFormat_PCM) continue;
      UINT32 bits = 0;
      if (SUCCEEDED(candidate->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits)) &&
          bits != 16) {
        continue;
      }
      if (FAILED(transform->SetOutputType(0, candidate.Get(), 0))) continue;
      output_type = candidate;
      output_ready = true;
      UINT32 rate = 0;
      UINT32 ch = 0;
      if (SUCCEEDED(
              candidate->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate)) &&
          rate > 0) {
        sample_rate = static_cast<int>(rate);
      }
      if (SUCCEEDED(candidate->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &ch)) &&
          ch > 0) {
        channels = static_cast<int>(ch);
      }
      return true;
    }
    if (error != nullptr) *error = "AAC 解码器未提供 16bit PCM 输出类型";
    return false;
  }

  bool Start(int profile_in, int sample_rate_index, int channel_config,
             std::string* error) {
    Reset();
    const int rate = AdtsSampleRate(sample_rate_index);
    if (rate <= 0) {
      if (error != nullptr) *error = "ADTS 头里的采样率索引非法";
      return false;
    }
    EnsureMfStartup();
    if (FAILED(g_mf_result)) {
      if (error != nullptr) *error = HResultText("Media Foundation 初始化", g_mf_result);
      return false;
    }

    std::string activate_error;
    const HRESULT create_hr = ActivateAacTransform(
        false, transform.GetAddressOf(), &activate_error);
    if (FAILED(create_hr) || transform == nullptr) {
      if (error != nullptr) {
        *error = activate_error.empty() ? HResultText("创建 AAC 解码器", create_hr)
                                        : activate_error;
      }
      return false;
    }

    HeaacWaveInfo info = {};
    info.wfx.wFormatTag = WAVE_FORMAT_MPEG_HEAAC;
    info.wfx.nChannels = static_cast<WORD>(channel_config);
    info.wfx.nSamplesPerSec = static_cast<DWORD>(rate);
    info.wfx.wBitsPerSample = 16;
    info.wfx.nBlockAlign = static_cast<WORD>(channel_config * 2);
    info.wfx.nAvgBytesPerSec =
        static_cast<DWORD>(rate * channel_config * 2);
    info.wfx.cbSize = 0;
    info.payload_type = 1;  // ADTS
    info.audio_profile_level_indication = 0x29;  // AAC-LC
    info.struct_type = 0;

    ComPtr<IMFMediaType> input_type;
    HRESULT hr = MFCreateMediaType(input_type.GetAddressOf());
    if (FAILED(hr)) {
      if (error != nullptr) *error = HResultText("创建 AAC 解码输入类型", hr);
      Reset();
      return false;
    }
    input_type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    input_type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
    input_type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND,
                          static_cast<UINT32>(rate));
    input_type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS,
                          static_cast<UINT32>(channel_config));
    input_type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    input_type->SetUINT32(MF_MT_AAC_PAYLOAD_TYPE, 1);
    input_type->SetBlob(MF_MT_USER_DATA,
                        reinterpret_cast<const UINT8*>(&info),
                        static_cast<UINT32>(sizeof(info)));
    hr = transform->SetInputType(0, input_type.Get(), 0);
    if (FAILED(hr)) {
      if (error != nullptr) *error = HResultText("设置 AAC 解码输入类型", hr);
      Reset();
      return false;
    }

    MFT_OUTPUT_STREAM_INFO stream_info = {};
    hr = transform->GetOutputStreamInfo(0, &stream_info);
    if (FAILED(hr)) {
      if (error != nullptr) *error = HResultText("读取 AAC 解码输出流信息", hr);
      Reset();
      return false;
    }
    provides_samples =
        (stream_info.dwFlags & MFT_OUTPUT_STREAM_PROVIDES_SAMPLES) != 0;
    // 一帧 AAC 通常解 1024 样本；给 8k 单声道留够 4 帧的余量，立体声翻倍。
    const DWORD need = static_cast<DWORD>(1024 * 2 * 2 * 4);
    output_buffer_size = stream_info.cbSize > need ? stream_info.cbSize : need;

    this->sample_rate = rate;
    this->channels = channel_config;
    profile = profile_in;
    input_ready = true;
    transform->ProcessMessage(MFT_MESSAGE_COMMAND_FLUSH, 0);
    transform->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
    return true;
  }

  bool Drain(std::vector<uint8_t>* pcm, std::string* error) {
    for (int guard = 0; guard < 32; ++guard) {
      MFT_OUTPUT_DATA_BUFFER buffer = {};
      buffer.dwStreamID = 0;
      ComPtr<IMFSample> own_sample;
      ComPtr<IMFMediaBuffer> own_buffer;
      if (!provides_samples) {
        HRESULT hr = MFCreateSample(own_sample.GetAddressOf());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("创建 AAC 解码输出样本", hr);
          return false;
        }
        hr = MFCreateMemoryBuffer(output_buffer_size,
                                  own_buffer.GetAddressOf());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("创建 AAC 解码输出缓冲", hr);
          return false;
        }
        hr = own_sample->AddBuffer(own_buffer.Get());
        if (FAILED(hr)) {
          if (error != nullptr) *error = HResultText("挂接 AAC 解码输出缓冲", hr);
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
      if (hr == MF_E_TRANSFORM_STREAM_CHANGE) {
        if (buffer.pEvents != nullptr) buffer.pEvents->Release();
        output_ready = false;
        if (!EnsureOutputType(error)) return false;
        continue;
      }
      if (FAILED(hr)) {
        if (buffer.pEvents != nullptr) buffer.pEvents->Release();
        if (error != nullptr) *error = HResultText("取 AAC 解码输出", hr);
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
          *error = HResultText("取 AAC 解码输出缓冲", convert_hr);
        }
        return false;
      }
      BYTE* data = nullptr;
      DWORD length = 0;
      const HRESULT lock_hr = contiguous->Lock(&data, nullptr, &length);
      if (FAILED(lock_hr) || data == nullptr) {
        if (error != nullptr) *error = HResultText("锁定 AAC 解码输出", lock_hr);
        return false;
      }
      if (length > 0 && pcm != nullptr) {
        pcm->insert(pcm->end(), data, data + length);
      }
      contiguous->Unlock();
    }
    return true;
  }
};

AacDecoder::AacDecoder() : impl_(std::make_unique<Impl>()) {}

AacDecoder::~AacDecoder() { Reset(); }

void AacDecoder::Reset() {
  if (impl_ != nullptr) impl_->Reset();
}

bool AacDecoder::running() const {
  return impl_ != nullptr && impl_->input_ready;
}

bool AacDecoder::Decode(const uint8_t* adts, size_t size, int* sample_rate,
                        int* channels, std::vector<uint8_t>* pcm,
                        std::string* error) {
  auto fail = [error](const std::string& message) {
    if (error != nullptr) *error = message;
    return false;
  };
  if (pcm != nullptr) pcm->clear();
  if (impl_ == nullptr || adts == nullptr || size == 0) {
    return fail("AAC 解码输入为空");
  }
  Impl& s = *impl_;

  // 一段里可能是多帧拼接：按 ADTS 头逐帧切，MF 解码器一次只吃一帧。
  size_t offset = 0;
  while (offset + kAdtsHeaderSize <= size) {
    AdtsHeader header;
    const uint8_t* frame = adts + offset;
    const size_t remaining = size - offset;
    if (!ParseAdtsHeader(frame, remaining, &header)) {
      // 半帧 / 坏帧：丢掉尾巴，不让它把解码器带进坏状态。
      break;
    }
    const size_t frame_length = static_cast<size_t>(header.frame_length);
    if (frame_length > remaining) break;

    if (!s.input_ready || header.sample_rate_index != s.sample_rate ||
        header.channel_config != s.channels || header.profile != s.profile) {
      // 参数变了（或首次）就重建：解码器建起来才知道要不要重建，所以这里
      // 比较的是 ADTS 头里声明的参数。
      if (!s.Start(header.profile, header.sample_rate_index,
                   header.channel_config, error)) {
        return false;
      }
    }
    if (!s.EnsureOutputType(error)) {
      s.Reset();
      return false;
    }

    ComPtr<IMFSample> sample;
    HRESULT hr = MFCreateSample(sample.GetAddressOf());
    if (FAILED(hr)) return fail(HResultText("创建 AAC 解码样本", hr));
    ComPtr<IMFMediaBuffer> buffer;
    hr = MFCreateMemoryBuffer(static_cast<DWORD>(frame_length),
                              buffer.GetAddressOf());
    if (FAILED(hr)) return fail(HResultText("创建 AAC 解码缓冲", hr));
    BYTE* target = nullptr;
    hr = buffer->Lock(&target, nullptr, nullptr);
    if (FAILED(hr) || target == nullptr) {
      return fail(HResultText("锁定 AAC 解码缓冲", hr));
    }
    std::memcpy(target, frame, frame_length);
    buffer->Unlock();
    buffer->SetCurrentLength(static_cast<DWORD>(frame_length));
    sample->AddBuffer(buffer.Get());
    sample->SetSampleTime(s.frame_index * 10000LL * 1000 /
                          (s.sample_rate > 0 ? s.sample_rate : 48000));
    s.frame_index += 1;

    hr = s.transform->ProcessInput(0, sample.Get(), 0);
    if (hr == MF_E_NOTACCEPTING) {
      std::vector<uint8_t> pending;
      if (!s.Drain(&pending, error)) {
        s.Reset();
        return false;
      }
      if (pcm != nullptr) pcm->insert(pcm->end(), pending.begin(), pending.end());
      hr = s.transform->ProcessInput(0, sample.Get(), 0);
    }
    if (FAILED(hr)) {
      s.Reset();
      return fail(HResultText("喂入 AAC 解码数据", hr));
    }
    if (!s.Drain(pcm, error)) {
      s.Reset();
      return false;
    }
    offset += frame_length;
  }

  if (sample_rate != nullptr) *sample_rate = s.sample_rate;
  if (channels != nullptr) *channels = s.channels;
  return true;
}

bool AacDecoderAvailable(std::string* detail) {
  if (detail != nullptr) detail->clear();
  EnsureMfStartup();
  if (FAILED(g_mf_result)) {
    if (detail != nullptr) *detail = "Media Foundation 初始化失败";
    return false;
  }
  ComPtr<IMFTransform> transform;
  std::string activate_error;
  const HRESULT hr =
      ActivateAacTransform(false, transform.GetAddressOf(), &activate_error);
  if (FAILED(hr) || transform == nullptr) {
    if (detail != nullptr) {
      *detail = activate_error.empty() ? HResultText("探测 AAC 解码器", hr)
                                       : activate_error;
    }
    return false;
  }
  if (detail != nullptr) *detail = "Media Foundation AAC 解码可用";
  return true;
}

}  // namespace mesh_audio

#else  // 非 Windows：云端静态检查只有桩

namespace mesh_audio {

struct AacDecoder::Impl {};

AacDecoder::AacDecoder() : impl_(std::make_unique<Impl>()) {}
AacDecoder::~AacDecoder() = default;
void AacDecoder::Reset() {}
bool AacDecoder::running() const { return false; }

bool AacDecoder::Decode(const uint8_t*, size_t, int* sample_rate, int* channels,
                        std::vector<uint8_t>* pcm, std::string* error) {
  if (pcm != nullptr) pcm->clear();
  if (sample_rate != nullptr) *sample_rate = 0;
  if (channels != nullptr) *channels = 0;
  if (error != nullptr) *error = "当前平台没有 AAC 解码器";
  return false;
}

bool AacDecoderAvailable(std::string* detail) {
  if (detail != nullptr) *detail = "当前平台没有 AAC 解码器";
  return false;
}

}  // namespace mesh_audio

#endif
