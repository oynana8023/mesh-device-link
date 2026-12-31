#pragma once

// 音频格式转换（可移植实现，不依赖 Windows / Flutter 头文件）。
//
// 为什么单独拆出来：端点混音格式与对端协商规格几乎永远不一致（Windows 常见
// 48kHz / 32 位浮点 / 立体声，会话协商多为 44.1kHz / PCM16 / 单声道），
// 原样搬运字节就是变调 + 噪声。这段转换逻辑是本项目最容易出错、也最难在
// 云端验证的部分，所以做成纯 C++17 单头文件：桌面侧车直接调用，CI 用 g++
// 编译并跑算法测试（tools/native/audio_format_convert_test.cpp）。

#include <cstdint>
#include <cstddef>
#include <cstring>
#include <vector>

namespace mesh_audio {

/// 转换状态：输入样点历史 + 重采样相位 + 源 / 目标速率与声道数。
///
/// 历史按「目标声道数」解交织存放（float，归一化到 [-1,1]），跨包保留，
/// 因此重采样相位连续、拼接处不出咔哒声；历史每次产出后裁掉已消费部分，
/// 长度有界，不随会话时长增长。
struct AudioConvertState {
  /// 下一个输出样点在输入历史中的位置（单位：输入帧）。
  double next_src_pos = 0.0;
  /// 已按目标声道数解交织的输入样点历史。
  std::vector<float> history;
  double src_rate = 0.0;
  double dst_rate = 0.0;
  int src_channels = 0;
  int dst_channels = 0;
};

/// 样点夹到 [-1,1]：任何来源的溢出都会变成爆音，宁可削波也不放过范围外值。
inline float ClampUnit(float v) {
  if (v < -1.0f) return -1.0f;
  if (v > 1.0f) return 1.0f;
  return v;
}

/// 读单个样点归一化为 float，支持 32/64 位浮点与 16/24/32 位整型。
/// 未知位宽返回 0（静音），不猜格式。
inline float ReadSampleFloat(const uint8_t* p, int bytes, bool is_float) {
  if (p == nullptr || bytes <= 0) return 0.0f;
  if (is_float) {
    if (bytes == 4) {
      float v = 0.0f;
      std::memcpy(&v, p, 4);
      return ClampUnit(v);
    }
    if (bytes == 8) {
      double v = 0.0;
      std::memcpy(&v, p, 8);
      return ClampUnit(static_cast<float>(v));
    }
    return 0.0f;
  }
  if (bytes == 2) {
    int16_t v = 0;
    std::memcpy(&v, p, 2);
    return ClampUnit(static_cast<float>(v) / 32768.0f);
  }
  if (bytes == 3) {
    const int v = static_cast<int>(p[0]) | (static_cast<int>(p[1]) << 8) |
                  (static_cast<int>(static_cast<int8_t>(p[2])) << 16);
    return ClampUnit(static_cast<float>(v) / 8388608.0f);
  }
  if (bytes == 4) {
    int32_t v = 0;
    std::memcpy(&v, p, 4);
    return ClampUnit(static_cast<float>(static_cast<double>(v) / 2147483648.0));
  }
  return 0.0f;
}

/// 重置转换状态并设定输入 / 输出规格；非法值按 44100 / 单声道兜底。
inline void Configure(AudioConvertState& state, int src_rate, int src_channels,
                      int dst_rate, int dst_channels) {
  state.history.clear();
  state.next_src_pos = 0.0;
  state.src_rate = src_rate > 0 ? src_rate : 44100;
  state.dst_rate = dst_rate > 0 ? dst_rate : 44100;
  state.src_channels = src_channels > 0 ? src_channels : 1;
  state.dst_channels = dst_channels > 0 ? dst_channels : 1;
}

/// 交错样点数据 → 按目标声道数解交织后追加历史。
///
/// 声道映射：目标单声道取各源声道均值（降混）；目标多声道时按索引取，
/// 源声道不够则复制最后一个（升混），保证永不读越界。
inline void AppendInterleaved(const uint8_t* data, size_t frames,
                              int src_channels, int bytes_per_sample,
                              bool is_float, size_t block_align,
                              AudioConvertState& state) {
  if (data == nullptr || frames == 0) return;
  const int dst_channels = state.dst_channels;
  if (src_channels <= 0 || dst_channels <= 0 || bytes_per_sample <= 0) return;
  if (block_align == 0) {
    block_align =
        static_cast<size_t>(src_channels) * static_cast<size_t>(bytes_per_sample);
  }
  state.history.reserve(state.history.size() + frames * static_cast<size_t>(dst_channels));
  for (size_t f = 0; f < frames; ++f) {
    const uint8_t* frame = data + f * block_align;
    if (dst_channels == 1) {
      float sum = 0.0f;
      for (int c = 0; c < src_channels; ++c) {
        sum += ReadSampleFloat(
            frame + static_cast<size_t>(c) * static_cast<size_t>(bytes_per_sample),
            bytes_per_sample, is_float);
      }
      state.history.push_back(sum / static_cast<float>(src_channels));
    } else {
      for (int c = 0; c < dst_channels; ++c) {
        const int src_index = c < src_channels ? c : src_channels - 1;
        state.history.push_back(ReadSampleFloat(
            frame + static_cast<size_t>(src_index) *
                        static_cast<size_t>(bytes_per_sample),
            bytes_per_sample, is_float));
      }
    }
  }
}

/// 对端 PCM16 交错帧 → 解交织后追加历史（字节序为小端）。
inline void AppendPcm16(const uint8_t* data, size_t total_bytes,
                        int src_channels, AudioConvertState& state) {
  if (data == nullptr || src_channels <= 0) return;
  const size_t frame_bytes = static_cast<size_t>(src_channels) * 2u;
  AppendInterleaved(data, total_bytes / frame_bytes, src_channels, 2, false,
                    frame_bytes, state);
}

/// 按 dst_rate 线性重采样历史并编码输出：[out_float] 真写 float32，否则 PCM16。
///
/// 只产出「能被两个输入帧夹住」的输出样点，剩一帧留给下一包插值；
/// 因此跨包相位连续，且历史裁剪后仍有界。
inline std::vector<uint8_t> Produce(AudioConvertState& state, bool out_float) {
  std::vector<uint8_t> out;
  const int dst_channels = state.dst_channels;
  if (dst_channels <= 0 || state.src_rate <= 0.0 || state.dst_rate <= 0.0) {
    return out;
  }
  const double step = state.src_rate / state.dst_rate;
  if (step <= 0.0) return out;
  const int out_bytes = out_float ? 4 : 2;
  const size_t frames_in =
      state.history.size() / static_cast<size_t>(dst_channels);
  while (state.next_src_pos + 1.0 < static_cast<double>(frames_in)) {
    const size_t i0 = static_cast<size_t>(state.next_src_pos);
    const float frac =
        static_cast<float>(state.next_src_pos - static_cast<double>(i0));
    const size_t base = out.size();
    out.resize(base + static_cast<size_t>(dst_channels) * static_cast<size_t>(out_bytes));
    for (int c = 0; c < dst_channels; ++c) {
      const float a = state.history[i0 * dst_channels + static_cast<size_t>(c)];
      const float b =
          state.history[(i0 + 1) * dst_channels + static_cast<size_t>(c)];
      const float v = ClampUnit(a + (b - a) * frac);
      uint8_t* dst = out.data() + base + static_cast<size_t>(c) * static_cast<size_t>(out_bytes);
      if (out_float) {
        const float sample = v;
        std::memcpy(dst, &sample, 4);
      } else {
        const int scaled = static_cast<int>(v * 32767.0f);
        const int16_t sample = static_cast<int16_t>(
            scaled < -32768 ? -32768 : (scaled > 32767 ? 32767 : scaled));
        std::memcpy(dst, &sample, 2);
      }
    }
    state.next_src_pos += step;
  }
  // 裁掉已消费输入，只留一帧供插值。
  const size_t consumed = static_cast<size_t>(state.next_src_pos);
  if (consumed > 0 &&
      consumed * static_cast<size_t>(dst_channels) <= state.history.size()) {
    state.history.erase(
        state.history.begin(),
        state.history.begin() + consumed * static_cast<size_t>(dst_channels));
    state.next_src_pos -= static_cast<double>(consumed);
  }
  return out;
}

}  // namespace mesh_audio
