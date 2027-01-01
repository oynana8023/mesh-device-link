// ADTS 头拼装 / 解析的纯算术测试（桌面侧车与 CI 共用同一份实现）。
//
// 这段代码决定「手机编的 AAC 电脑能不能解」——头里一个位错，对端就只能听到
// 电流声或者干脆没声。所以它在云端就跑断言，而不是等真机听感。

#include <cstdio>
#include <cstring>
#include <vector>

#include "audio_adts.h"

namespace {

int g_failures = 0;

void Check(bool ok, const char* what) {
  if (ok) return;
  std::printf("FAIL: %s\n", what);
  ++g_failures;
}

void CheckEq(long long actual, long long expected, const char* what) {
  if (actual == expected) return;
  std::printf("FAIL: %s（期望 %lld，实际 %lld）\n", what, expected, actual);
  ++g_failures;
}

}  // namespace

int main() {
  using mesh_audio::AdtsHeader;
  using mesh_audio::AdtsSampleRate;
  using mesh_audio::AdtsSampleRateIndex;
  using mesh_audio::BuildAdtsHeader;
  using mesh_audio::BuildAudioSpecificConfig;
  using mesh_audio::ParseAdtsHeader;

  // 采样率表：常用档位双向一致，不认识的采样率不猜近似值。
  CheckEq(AdtsSampleRateIndex(48000), 3, "48000 的索引");
  CheckEq(AdtsSampleRateIndex(44100), 4, "44100 的索引");
  CheckEq(AdtsSampleRateIndex(16000), 8, "16000 的索引");
  CheckEq(AdtsSampleRateIndex(8000), 11, "8000 的索引");
  CheckEq(AdtsSampleRateIndex(12345), -1, "未知采样率返回 -1");
  CheckEq(AdtsSampleRate(3), 48000, "索引 3 是 48000");
  CheckEq(AdtsSampleRate(99), 0, "越界索引返回 0");

  // 头字节逐个核对：这几个字节是「别人家解码器」唯一能看到的东西。
  uint8_t header[7] = {0};
  const size_t built = BuildAdtsHeader(header, 1, 3, 1, 100);
  CheckEq(static_cast<long long>(built), 7, "头长度是 7");
  CheckEq(header[0], 0xFF, "第 0 字节同步字高位");
  CheckEq(header[1], 0xF1, "第 1 字节：MPEG-4 + 无 CRC");
  CheckEq(header[2], 0x4C, "第 2 字节：AAC-LC + 48000 + 单声道高位");
  CheckEq(header[3], 0x40, "第 3 字节：声道低位 + 帧长高位");
  CheckEq(header[4], 0x0D, "第 4 字节：帧长中位（107 >> 3）");
  CheckEq(header[5], 0x7F, "第 5 字节：帧长低位（107 & 7）<< 5 | 0x1F");
  CheckEq(header[6], 0xFC, "第 6 字节：VBR 满标 + 1 个 raw block");

  // 解回来必须和写进去的一致（含 frame_length / payload_length）。
  std::vector<uint8_t> frame(header, header + 7);
  frame.resize(107, 0x5A);
  AdtsHeader parsed;
  Check(ParseAdtsHeader(frame.data(), frame.size(), &parsed), "解析自己写的头");
  CheckEq(parsed.profile, 1, "解析出的 profile");
  CheckEq(parsed.sample_rate_index, 3, "解析出的采样率索引");
  CheckEq(parsed.channel_config, 1, "解析出的声道");
  CheckEq(parsed.frame_length, 107, "解析出的帧长");
  CheckEq(parsed.header_length, 7, "解析出的头长");
  CheckEq(parsed.payload_length, 100, "解析出的负载长");

  // 立体声：声道字段跨第 2 / 3 字节，最容易写错。
  uint8_t stereo[7] = {0};
  CheckEq(static_cast<long long>(BuildAdtsHeader(stereo, 1, 4, 2, 200)), 7,
          "立体声头长度");
  AdtsHeader stereo_parsed;
  std::vector<uint8_t> stereo_frame(stereo, stereo + 7);
  stereo_frame.resize(207, 0);
  Check(ParseAdtsHeader(stereo_frame.data(), stereo_frame.size(),
                        &stereo_parsed),
        "解析立体声头");
  CheckEq(stereo_parsed.channel_config, 2, "立体声声道配置");
  CheckEq(stereo_parsed.sample_rate_index, 4, "立体声采样率索引");
  CheckEq(stereo_parsed.frame_length, 207, "立体声帧长");

  // 非法输入必须拒绝，不能「尽量解出点什么」。
  Check(!ParseAdtsHeader(nullptr, 0, &parsed), "空指针拒绝");
  const uint8_t short_buf[4] = {0xFF, 0xF1, 0x6C, 0x40};
  Check(!ParseAdtsHeader(short_buf, sizeof(short_buf), &parsed), "长度不足拒绝");
  std::vector<uint8_t> bad_sync(107, 0);
  bad_sync[0] = 0xFE;
  Check(!ParseAdtsHeader(bad_sync.data(), bad_sync.size(), &parsed),
        "同步字错拒绝");
  std::vector<uint8_t> bad_layer(107, 0);
  bad_layer[0] = 0xFF;
  bad_layer[1] = 0xF3;  // layer = 01，不是 ADTS
  Check(!ParseAdtsHeader(bad_layer.data(), bad_layer.size(), &parsed),
        "layer 非 0 拒绝");
  std::vector<uint8_t> zero_len(107, 0);
  zero_len[0] = 0xFF;
  zero_len[1] = 0xF1;
  Check(!ParseAdtsHeader(zero_len.data(), zero_len.size(), &parsed),
        "帧长为 0 拒绝");

  // 13 位帧长上限：超了必须拒绝，而不是截断出一个坏头。
  uint8_t too_big[7] = {0};
  CheckEq(static_cast<long long>(BuildAdtsHeader(too_big, 1, 3, 1, 0x2000)), 0,
          "超长负载拒绝");
  CheckEq(static_cast<long long>(BuildAdtsHeader(too_big, 1, 3, 1, 0x1FFF - 7)),
          7, "贴上限的负载可以封");
  CheckEq(static_cast<long long>(BuildAdtsHeader(too_big, 5, 3, 1, 10)), 0,
          "profile 越界拒绝");
  CheckEq(static_cast<long long>(BuildAdtsHeader(too_big, 1, 13, 1, 10)), 0,
          "采样率索引越界拒绝");
  CheckEq(static_cast<long long>(BuildAdtsHeader(too_big, 1, 3, 0, 10)), 0,
          "声道 0 拒绝");

  // AudioSpecificConfig：MediaCodec 解码器靠这 2 字节建解码器。
  uint8_t asc[2] = {0};
  CheckEq(static_cast<long long>(BuildAudioSpecificConfig(asc, 1, 3, 1)), 2,
          "ASC 长度 2");
  // object type = 2（AAC-LC）→ 010，采样率 3(0011) → 0011，声道 1
  CheckEq(asc[0], 0x11, "ASC[0]：object type 2 + 采样率高位");
  CheckEq(asc[1], 0x88, "ASC[1]：采样率低位 + 声道 << 3");

  if (g_failures == 0) {
    std::printf("audio_adts_test: 全部通过\n");
    return 0;
  }
  std::printf("audio_adts_test: %d 条失败\n", g_failures);
  return 1;
}
