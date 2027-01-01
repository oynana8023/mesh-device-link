#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

/// AAC-LC 音频压缩（Windows：Media Foundation AAC MFT，手机：MediaCodec）。
///
/// 为什么值得做：一路 48kHz 立体声 PCM16 是 1.536Mbps，IMA-ADPCM 压到约
/// 384kbps，AAC-LC 128kbps 就够听——手机当电脑音响、或投屏带声音时，这是
/// 「能不能在弱 Wi-Fi 上用」的分水岭。
///
/// 只做 PCM16 进 / ADTS 出，容器、重传、静音闸门都在外层。非 Windows 平台
/// 保留桩实现，`Start` 一律返回 false，协商时就不会声明 AAC。
namespace mesh_audio {

class AacEncoder {
 public:
  AacEncoder();
  ~AacEncoder();
  AacEncoder(const AacEncoder&) = delete;
  AacEncoder& operator=(const AacEncoder&) = delete;

  /// 以固定采样率 / 声道启动；`bitrate_bps` <= 0 时按声道数估算
  /// （单声道 64k、立体声 128k）。失败时填 `error` 且 `running()` 保持 false。
  bool Start(int sample_rate, int channels, int bitrate_bps, std::string* error);

  /// 停止并释放 MFT；重复调用安全。
  void Stop();

  bool running() const;

  int sample_rate() const;
  int channels() const;

  /// 压一段 PCM16（交错、小端）：内部可能吃掉一部分样本等下一次凑满一帧，
  /// 所以 `adts` 常常是空的——那不是失败，调用方按「这段还没到发的时候」处理。
  /// 产出的字节是**一个或多个完整 ADTS 帧**的拼接。
  bool Encode(const uint8_t* pcm, size_t size, std::vector<uint8_t>* adts,
              std::string* error);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

/// 本机 AAC 编码是否可用；不可用时 `detail` 给出原因（进诊断日志）。
bool AacEncoderAvailable(std::string* detail);

}  // namespace mesh_audio
