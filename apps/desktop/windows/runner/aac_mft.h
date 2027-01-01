#pragma once

/// AAC 编 / 解码 MFT 的查找（Windows）。
///
/// 为什么不用 `CoCreateInstance(CLSID_CMSAACEncoderMFT)`：这两个 CLSID 在
/// Windows SDK 里并不总是以常量形式暴露（`wmcodecdsp.h` 只保证 H.264 那两个，
/// MSVC 会直接报 undeclared identifier）。枚举 MFT 注册表反而更稳：系统装了
/// 哪家的 AAC MFT（微软自带、第三方解码包）都能拿到，也不必背 GUID。
#if defined(_WIN32)

#include <windows.h>  // NOLINT(build/include_order)

#include <mfapi.h>
#include <mfidl.h>
#include <mftransform.h>
#include <string>
#include <wrl/client.h>

namespace mesh_audio {

/// 找一个能做「PCM16 ⇄ AAC」的 MFT 并激活。
/// `encoder` 为真找编码器（PCM → AAC），否则找解码器（AAC → PCM）。
/// 返回失败时 `*out` 保持空，`HRESULT` 直接可以进诊断日志。
inline HRESULT ActivateAacTransform(bool encoder,
                                    IMFTransform** out,
                                    std::string* error) {
  if (out == nullptr) return E_POINTER;
  *out = nullptr;
  MFT_REGISTER_TYPE_INFO input_info = {};
  MFT_REGISTER_TYPE_INFO output_info = {};
  input_info.guidMajorType = MFMediaType_Audio;
  output_info.guidMajorType = MFMediaType_Audio;
  input_info.guidSubtype = encoder ? MFAudioFormat_PCM : MFAudioFormat_AAC;
  output_info.guidSubtype = encoder ? MFAudioFormat_AAC : MFAudioFormat_PCM;

  IMFActivate** activates = nullptr;
  UINT32 count = 0;
  const HRESULT enum_hr = MFTEnumEx(
      encoder ? MFT_CATEGORY_AUDIO_ENCODER : MFT_CATEGORY_AUDIO_DECODER,
      MFT_ENUM_FLAG_ALL, &input_info, &output_info, &activates, &count);
  if (FAILED(enum_hr)) {
    if (error != nullptr) *error = "枚举 AAC MFT 失败";
    return enum_hr;
  }
  if (activates == nullptr || count == 0) {
    if (activates != nullptr) CoTaskMemFree(activates);
    if (error != nullptr) *error = "系统里没有可用的 AAC MFT";
    return MF_E_NOT_FOUND;
  }
  // 取第一个：MFT_ENUM_FLAG_ALL 下排序已按「首选在前」给出。
  HRESULT hr = activates[0]->ActivateObject(IID_PPV_ARGS(out));
  for (UINT32 i = 0; i < count; ++i) activates[i]->Release();
  CoTaskMemFree(activates);
  if (FAILED(hr)) {
    if (error != nullptr) *error = "激活 AAC MFT 失败";
    *out = nullptr;
  }
  return hr;
}

}  // namespace mesh_audio

#endif  // defined(_WIN32)
