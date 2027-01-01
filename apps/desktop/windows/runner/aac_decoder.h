#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

/// AAC 解码：ADTS 帧 → PCM16（Windows：Media Foundation AAC 解码 MFT）。
///
/// 解码器由**收到的第一帧 ADTS 头**建立（采样率 / 声道 / profile 都在头里），
/// 参数一变就自己重建——手机换采样率、电脑换音频设备时，上层不需要再协商一次。
/// 非 Windows 平台保留桩实现，`Decode` 一律返回 false 并给出原因。
namespace mesh_audio {

class AacDecoder {
 public:
  AacDecoder();
  ~AacDecoder();
  AacDecoder(const AacDecoder&) = delete;
  AacDecoder& operator=(const AacDecoder&) = delete;

  /// 丢弃解码器（换会话 / 出错后重建）；重复调用安全。
  void Reset();

  bool running() const;

  /// 送一段（可能多帧拼接的）ADTS 数据，产出 PCM16。
  ///
  /// `sample_rate` / `channels` 回填当前解码参数，供回放端建播放器；首段可能
  /// 只建起解码器而暂未出声（解码器要攒够一帧），此时 `pcm` 为空但不报错。
  bool Decode(const uint8_t* adts, size_t size, int* sample_rate, int* channels,
              std::vector<uint8_t>* pcm, std::string* error);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

/// 本机 AAC 解码是否可用；不可用时 `detail` 给出原因（进诊断日志）。
bool AacDecoderAvailable(std::string* detail);

}  // namespace mesh_audio
