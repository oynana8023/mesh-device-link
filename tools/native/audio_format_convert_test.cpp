// 音频格式转换算法测试（纯 C++17，可在任意 Linux / macOS / Windows 编译运行）。
//
// 这段逻辑负责「端点混音格式 ↔ 会话协商规格」的双向转换，出错的直接后果是
// 变调、爆音、声道错位。桌面侧车跑不了单测，所以把算法拆成可移植头文件，
// 由 CI 用 g++ 编译并跑这些用例。

#include "../../apps/desktop/windows/runner/audio_format_convert.h"

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

namespace {

int g_failures = 0;

void Check(bool ok, const char* what) {
  if (ok) {
    std::printf("[ok] %s\n", what);
    return;
  }
  std::printf("[FAIL] %s\n", what);
  ++g_failures;
}

void CheckNear(float actual, float expected, float tolerance, const char* what) {
  const float diff = std::fabs(actual - expected);
  if (diff <= tolerance) {
    std::printf("[ok] %s\n", what);
    return;
  }
  std::printf("[FAIL] %s（实际 %.6f，期望 %.6f）\n", what, actual, expected);
  ++g_failures;
}

float FloatAt(const std::vector<uint8_t>& bytes, size_t index) {
  float v = 0.0f;
  std::memcpy(&v, bytes.data() + index * 4, 4);
  return v;
}

int16_t Int16At(const std::vector<uint8_t>& bytes, size_t index) {
  int16_t v = 0;
  std::memcpy(&v, bytes.data() + index * 2, 2);
  return v;
}

// 位深解码：float32 / int16 / int24 / int32 都要能还原成同一归一值。
void TestSampleDecoding() {
  float f = 0.5f;
  uint8_t f32[4];
  std::memcpy(f32, &f, 4);
  CheckNear(mesh_audio::ReadSampleFloat(f32, 4, true), 0.5f, 1e-6f,
            "float32 解码");

  const int16_t s16 = 16384;
  uint8_t b16[2];
  std::memcpy(b16, &s16, 2);
  CheckNear(mesh_audio::ReadSampleFloat(b16, 2, false), 0.5f, 1e-4f,
            "PCM16 解码");

  // 24 位小端 0x400000 = 0.5 * 8388608。
  const uint8_t b24[3] = {0x00, 0x00, 0x40};
  CheckNear(mesh_audio::ReadSampleFloat(b24, 3, false), 0.5f, 1e-4f,
            "PCM24 解码");

  const int32_t s32 = 1073741824;
  uint8_t b32[4];
  std::memcpy(b32, &s32, 4);
  CheckNear(mesh_audio::ReadSampleFloat(b32, 4, false), 0.5f, 1e-4f,
            "PCM32 解码");

  // 越界必须削波，不能把 3.0 原样带进缓冲（那是爆音）。
  const float loud = 3.0f;
  uint8_t b_loud[4];
  std::memcpy(b_loud, &loud, 4);
  CheckNear(mesh_audio::ReadSampleFloat(b_loud, 4, true), 1.0f, 1e-6f,
            "浮点越界削波到 1.0");

  CheckNear(mesh_audio::ReadSampleFloat(nullptr, 4, true), 0.0f, 1e-6f,
            "空指针安全");
}

// 48kHz float32 立体声 → 44.1kHz PCM16 单声道：帧数按比例减少、左右取均值。
void TestStereoFloatToMonoPcm16() {
  mesh_audio::AudioConvertState state;
  mesh_audio::Configure(state, 48000, 2, 44100, 1);

  // 左声道 0.5、右声道 -0.5 → 单声道应为 0（均值）。
  const size_t frames = 4800;  // 100ms
  std::vector<uint8_t> input(frames * 2 * 4, 0);
  std::vector<float> plane(frames * 2, 0.0f);
  for (size_t i = 0; i < frames; ++i) {
    plane[i * 2] = 0.5f;
    plane[i * 2 + 1] = -0.5f;
  }
  std::memcpy(input.data(), plane.data(), plane.size() * 4);

  mesh_audio::AppendInterleaved(input.data(), frames, 2, 4, true, 8, state);
  const std::vector<uint8_t> out = mesh_audio::Produce(state, false);

  const size_t expected = static_cast<size_t>(frames * 44100.0 / 48000.0);
  Check(out.size() / 2 >= expected - 2 && out.size() / 2 <= expected + 2,
        "48k→44.1k 帧数按比例缩减");
  CheckNear(static_cast<float>(Int16At(out, 0)), 0.0f, 2.0f,
            "立体声降单声道取均值");
}

// 44.1kHz PCM16 单声道 → 48kHz float32 立体声：帧数按比例增加、双声道复制。
void TestMonoPcm16ToStereoFloat() {
  mesh_audio::AudioConvertState state;
  mesh_audio::Configure(state, 44100, 1, 48000, 2);

  const size_t frames = 4410;  // 100ms
  std::vector<uint8_t> input(frames * 2, 0);
  const int16_t sample = 16384;  // 0.5
  for (size_t i = 0; i < frames; ++i) {
    std::memcpy(input.data() + i * 2, &sample, 2);
  }

  mesh_audio::AppendPcm16(input.data(), input.size(), 1, state);
  const std::vector<uint8_t> out = mesh_audio::Produce(state, true);

  const size_t out_frames = out.size() / 8;  // 2 声道 × 4 字节
  const size_t expected = static_cast<size_t>(frames * 48000.0 / 44100.0);
  Check(out_frames + 2 >= expected && out_frames <= expected + 2,
        "44.1k→48k 帧数按比例扩展");
  CheckNear(FloatAt(out, 0), 0.5f, 0.01f, "左声道数值保持");
  CheckNear(FloatAt(out, 1), 0.5f, 0.01f, "右声道由单声道复制");
}

// 分两包喂入必须与一次喂入结果一致：重采样相位跨包连续，否则拼接咔哒。
void TestChunkedEqualsSingleShot() {
  const size_t frames = 960;  // 20ms @48k
  std::vector<uint8_t> input(frames * 2 * 4, 0);
  std::vector<float> plane(frames * 2, 0.0f);
  for (size_t i = 0; i < frames; ++i) {
    const float v = static_cast<float>(std::sin(0.05 * static_cast<double>(i)));
    plane[i * 2] = v;
    plane[i * 2 + 1] = v;
  }
  std::memcpy(input.data(), plane.data(), plane.size() * 4);

  mesh_audio::AudioConvertState once;
  mesh_audio::Configure(once, 48000, 2, 44100, 1);
  mesh_audio::AppendInterleaved(input.data(), frames, 2, 4, true, 8, once);
  const std::vector<uint8_t> whole = mesh_audio::Produce(once, false);

  mesh_audio::AudioConvertState chunked;
  mesh_audio::Configure(chunked, 48000, 2, 44100, 1);
  const size_t half = frames / 2;
  mesh_audio::AppendInterleaved(input.data(), half, 2, 4, true, 8, chunked);
  std::vector<uint8_t> pieces = mesh_audio::Produce(chunked, false);
  mesh_audio::AppendInterleaved(input.data() + half * 8, frames - half, 2, 4,
                                true, 8, chunked);
  const std::vector<uint8_t> tail = mesh_audio::Produce(chunked, false);
  pieces.insert(pieces.end(), tail.begin(), tail.end());

  // 一次喂入会多产出终段插值所需的最后一帧，允许尾部 2 帧差异。
  const size_t compare = whole.size() < pieces.size() ? whole.size() : pieces.size();
  bool same = compare > 100;
  if (same) {
    const size_t bytes = compare - 2;
    same = std::memcmp(whole.data(), pieces.data(), bytes) == 0;
  }
  Check(same, "分两包与一次喂入输出一致（相位连续）");
}

// 历史裁剪：长时间喂入后缓冲不能无限增长。
void TestHistoryStaysBounded() {
  mesh_audio::AudioConvertState state;
  mesh_audio::Configure(state, 48000, 1, 48000, 1);
  std::vector<uint8_t> block(480 * 2, 0);  // 10ms @48k 单声道
  size_t produced = 0;
  for (int i = 0; i < 200; ++i) {
    mesh_audio::AppendPcm16(block.data(), block.size(), 1, state);
    produced += mesh_audio::Produce(state, false).size();
  }
  Check(state.history.size() <= 4, "200 包后历史仍有界（≤4 样点）");
  Check(produced >= 199 * 480 * 2, "等速率下几乎不丢样点");
}

// 非法规格兜底：不能除零、不能空指针崩溃。
void TestGuards() {
  mesh_audio::AudioConvertState state;
  mesh_audio::Configure(state, 0, 0, 0, 0);
  Check(state.src_rate == 44100 && state.src_channels == 1 &&
            state.dst_rate == 44100 && state.dst_channels == 1,
        "非法规格回落 44100 / 单声道");

  mesh_audio::AppendInterleaved(nullptr, 10, 2, 4, true, 8, state);
  mesh_audio::AppendPcm16(nullptr, 100, 1, state);
  const std::vector<uint8_t> empty = mesh_audio::Produce(state, false);
  Check(empty.empty(), "空输入不产出样点");
}

}  // namespace

int main() {
  TestSampleDecoding();
  TestStereoFloatToMonoPcm16();
  TestMonoPcm16ToStereoFloat();
  TestChunkedEqualsSingleShot();
  TestHistoryStaysBounded();
  TestGuards();

  if (g_failures == 0) {
    std::printf("\n全部通过\n");
    return 0;
  }
  std::printf("\n失败 %d 项\n", g_failures);
  return 1;
}
