#pragma once

#include <cstddef>
#include <cstdint>

/// ADTS 封装（AAC on the wire）。
///
/// 为什么自己拼 ADTS 而不是直接用平台编码器的封装：Android MediaCodec 的 AAC
/// 编码器只吐**裸 AAC 帧** + 一个 2 字节 AudioSpecificConfig，Windows MF 的
/// AAC MFT 则可以选 ADTS 负载。两边不统一就必须在传输层做假设，所以这里统一成
/// 「线上只有 ADTS」：谁编谁负责加 7 字节头，谁解谁先剥头。
///
/// 这段是纯算术、不依赖任何平台头文件——桌面侧车与 CI 的 g++ 测试共用同一份
/// 实现，避免「云端测的和真机跑的不是同一段代码」。
namespace mesh_audio {

/// ADTS 头长度：不带 CRC（protection_absent = 1）。
inline constexpr size_t kAdtsHeaderSize = 7;

/// ADTS 头结构体（本工程只用到解出来的这几个字段）。
struct AdtsHeader {
  /// MPEG-4 object type - 1。AAC-LC 是 1（对应 object type 2）。
  int profile = 0;
  /// 采样率索引 0–12，见 [AdtsSampleRate]。
  int sample_rate_index = 0;
  /// 声道配置：1 单声道、2 立体声。
  int channel_config = 0;
  /// 整帧长度（含头）。
  int frame_length = 0;
  /// 头长度（7 或 9，本实现只产出 7）。
  int header_length = 0;
  /// 裸 AAC 负载长度 = frame_length - header_length。
  int payload_length = 0;
};

/// AAC 支持的采样率表，索引即 ADTS 里的 sampling_frequency_index。
inline constexpr int kAdtsSampleRates[13] = {96000, 88200, 64000, 48000, 44100,
                                             32000, 24000, 22050, 16000, 12000,
                                             11025, 8000,  7350};

/// 采样率 → 索引；不在表里返回 -1（调用方应拒绝协商，而不是猜一个近似值）。
inline int AdtsSampleRateIndex(int sample_rate) {
  for (int i = 0; i < 13; ++i) {
    if (kAdtsSampleRates[i] == sample_rate) return i;
  }
  return -1;
}

/// 索引 → 采样率；越界返回 0。
inline int AdtsSampleRate(int index) {
  if (index < 0 || index >= 13) return 0;
  return kAdtsSampleRates[index];
}

/// 写 7 字节 ADTS 头，返回头长度；参数非法返回 0（调用方按失败处理）。
///
/// `profile` 取 object type - 1，AAC-LC 传 1。`payload_size` 是裸 AAC 帧长度，
/// 上限 8191 - 7（13 位 frame_length 字段）。
inline size_t BuildAdtsHeader(uint8_t* out, int profile, int sample_rate_index,
                              int channel_config, size_t payload_size) {
  if (out == nullptr) return 0;
  if (profile < 0 || profile > 3) return 0;
  if (sample_rate_index < 0 || sample_rate_index > 12) return 0;
  if (channel_config < 1 || channel_config > 7) return 0;
  const size_t frame_length = payload_size + kAdtsHeaderSize;
  if (frame_length > 0x1FFF) return 0;

  out[0] = 0xFF;
  // syncword 低 4 位 1111 + ID=0（MPEG-4）+ layer=00 + protection_absent=1。
  out[1] = 0xF1;
  out[2] = static_cast<uint8_t>(((profile & 0x03) << 6) |
                                ((sample_rate_index & 0x0F) << 2) |
                                ((channel_config >> 2) & 0x01));
  out[3] = static_cast<uint8_t>(((channel_config & 0x03) << 6) |
                                ((frame_length >> 11) & 0x03));
  out[4] = static_cast<uint8_t>((frame_length >> 3) & 0xFF);
  out[5] = static_cast<uint8_t>(((frame_length & 0x07) << 5) | 0x1F);
  // adts_buffer_fullness = 0x7FF（VBR）+ 1 个 raw data block。
  out[6] = 0xFC;
  return kAdtsHeaderSize;
}

/// 由 ADTS 头还原 2 字节 AudioSpecificConfig（MediaCodec 的 csd-0 要它）。
///
/// 5bit object type + 4bit 采样率索引 + 4bit 声道 + 3bit 收尾填充。
inline size_t BuildAudioSpecificConfig(uint8_t* out, int profile,
                                       int sample_rate_index,
                                       int channel_config) {
  if (out == nullptr) return 0;
  if (profile < 0 || profile > 3) return 0;
  if (sample_rate_index < 0 || sample_rate_index > 12) return 0;
  if (channel_config < 1 || channel_config > 7) return 0;
  const int object_type = profile + 1;  // profile 0/1/2/3 → 1/2/3/4
  out[0] = static_cast<uint8_t>(((object_type & 0x1F) << 3) |
                                ((sample_rate_index >> 1) & 0x07));
  out[1] = static_cast<uint8_t>(((sample_rate_index & 0x01) << 7) |
                                ((channel_config & 0x0F) << 3));
  return 2;
}

/// 解 ADTS 头；不合法（同步字不对 / 长度不足 / 头长度越界）返回 false。
inline bool ParseAdtsHeader(const uint8_t* data, size_t size,
                            AdtsHeader* out) {
  if (data == nullptr || out == nullptr || size < kAdtsHeaderSize) return false;
  if (data[0] != 0xFF || (data[1] & 0xF0) != 0xF0) return false;
  // layer 必须为 00：ADTS 里出现 layer 说明这不是 ADTS 流。
  if ((data[1] & 0x06) != 0) return false;
  const bool protection_absent = (data[1] & 0x01) != 0;
  const int header_length = protection_absent ? 7 : 9;
  if (size < static_cast<size_t>(header_length)) return false;
  const int frame_length = ((data[3] & 0x03) << 11) |
                           (data[4] << 3) | ((data[5] >> 5) & 0x07);
  if (frame_length <= header_length) return false;

  out->profile = (data[2] >> 6) & 0x03;
  out->sample_rate_index = (data[2] >> 2) & 0x0F;
  out->channel_config =
      ((data[2] & 0x01) << 2) | ((data[3] >> 6) & 0x03);
  out->frame_length = frame_length;
  out->header_length = header_length;
  out->payload_length = frame_length - header_length;
  return true;
}

}  // namespace mesh_audio
