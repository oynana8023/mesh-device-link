// Annex-B 解析的算法自测：云端 g++ 直接跑，不依赖 Windows。
//
// 覆盖点：3 / 4 字节起始码混用、NAL 类型识别、SPS/PPS 抽取（MF 建解码器要用）、
// IDR 判定、空输入与缺参数集的拒绝路径。
#include <cstdio>
#include <cstring>
#include <vector>

#include "h264_annexb.h"

namespace {

int g_failed = 0;

void Check(bool ok, const char* name) {
  if (ok) {
    std::printf("[ok] %s\n", name);
  } else {
    std::printf("[FAIL] %s\n", name);
    ++g_failed;
  }
}

void Append4(std::vector<uint8_t>* data, std::initializer_list<uint8_t> payload) {
  data->insert(data->end(), {0x00, 0x00, 0x00, 0x01});
  data->insert(data->end(), payload);
}

void Append3(std::vector<uint8_t>* data, std::initializer_list<uint8_t> payload) {
  data->insert(data->end(), {0x00, 0x00, 0x01});
  data->insert(data->end(), payload);
}

/// 一段像样的码流：SPS(7) + PPS(8) + IDR(5)，全部 4 字节起始码。
std::vector<uint8_t> SampleStream() {
  std::vector<uint8_t> data;
  Append4(&data, {0x67, 0x42, 0xC0, 0x1F, 0xDA, 0x01, 0x40, 0x16});
  Append4(&data, {0x68, 0xCE, 0x38, 0x80});
  Append4(&data, {0x65, 0x88, 0x84, 0x21, 0xA0});
  return data;
}

void TestSplitFourByteStartCodes() {
  const std::vector<uint8_t> stream = SampleStream();
  const std::vector<mesh_video::AnnexBNalUnit> units =
      mesh_video::SplitAnnexB(stream.data(), stream.size());
  Check(units.size() == 3, "4 字节起始码：拆出 3 个 NAL");
  if (units.size() != 3) return;
  Check(units[0].type == 7, "第 1 个是 SPS(7)");
  Check(units[1].type == 8, "第 2 个是 PPS(8)");
  Check(units[2].type == 5, "第 3 个是 IDR(5)");
  Check(units[0].size == 8, "SPS 负载长度取到 8（不含起始码）");
  Check(stream[units[0].header_offset] == 0x67, "SPS 头偏移指向 0x67");
  Check(stream[units[2].header_offset] == 0x65, "IDR 头偏移指向 0x65");
}

void TestMixedStartCodes() {
  std::vector<uint8_t> stream;
  Append4(&stream, {0x67, 0x4D, 0x00, 0x1F});
  Append3(&stream, {0x68, 0xEE, 0x3C, 0x80});
  Append3(&stream, {0x65, 0xB8, 0x00, 0x04});
  const std::vector<mesh_video::AnnexBNalUnit> units =
      mesh_video::SplitAnnexB(stream.data(), stream.size());
  Check(units.size() == 3, "3 / 4 字节起始码混用仍拆出 3 个 NAL");
  if (units.size() == 3) {
    Check(units[1].type == 8 && units[2].type == 5, "混用时类型识别正确");
  }
}

void TestNonIdrSlice() {
  std::vector<uint8_t> stream;
  Append4(&stream, {0x67, 0x42, 0xC0, 0x1F});
  Append4(&stream, {0x68, 0xCE, 0x38, 0x80});
  Append4(&stream, {0x41, 0x9A, 0x22, 0x33});
  Check(!mesh_video::HasIdrSlice(stream.data(), stream.size()),
        "非 IDR 切片流不会误判成关键帧");
  stream.push_back(0x00);
  stream.insert(stream.end(), {0x00, 0x00, 0x01, 0x65, 0x88});
  Check(mesh_video::HasIdrSlice(stream.data(), stream.size()),
        "追加 IDR 后识别为关键帧");
}

void TestExtractParameterSets() {
  const std::vector<uint8_t> stream = SampleStream();
  std::vector<uint8_t> params;
  Check(mesh_video::ExtractParameterSets(stream.data(), stream.size(), &params),
        "SPS + PPS 都能抽出来");
  Check(params.size() == 4 + 8 + 4 + 4, "参数集长度 = 两段起始码 + SPS + PPS");
  const std::vector<uint8_t> head = {0x00, 0x00, 0x00, 0x01, 0x67};
  bool head_ok = params.size() >= head.size();
  for (size_t i = 0; head_ok && i < head.size(); ++i) {
    head_ok = params[i] == head[i];
  }
  Check(head_ok, "参数集以 4 字节起始码 + 0x67 开头");
  // PPS 段起始位置：4 + 8 = 12 处应是新的起始码。
  Check(params.size() > 16 && params[12] == 0 && params[13] == 0 &&
            params[14] == 0 && params[15] == 1 && params[16] == 0x68,
        "SPS 之后紧跟 PPS 起始码");
}

void TestMissingParameterSets() {
  std::vector<uint8_t> stream;
  Append4(&stream, {0x68, 0xCE, 0x38, 0x80});  // 只有 PPS
  Append4(&stream, {0x65, 0x88, 0x84});
  std::vector<uint8_t> params;
  Check(!mesh_video::ExtractParameterSets(stream.data(), stream.size(), &params),
        "缺 SPS 时拒绝返回参数集");
  Check(params.empty(), "拒绝时参数集为空（不给半套数据）");

  std::vector<uint8_t> slice_only;
  Append4(&slice_only, {0x65, 0x88, 0x84});
  Check(!mesh_video::ExtractParameterSets(slice_only.data(), slice_only.size(),
                                          &params),
        "只有切片时同样拒绝");
}

void TestEmptyAndGarbage() {
  std::vector<mesh_video::AnnexBNalUnit> units = mesh_video::SplitAnnexB(nullptr, 0);
  Check(units.empty(), "空输入返回空表");
  const uint8_t garbage[6] = {0x11, 0x22, 0x33, 0x44, 0x55, 0x66};
  units = mesh_video::SplitAnnexB(garbage, sizeof(garbage));
  Check(units.empty(), "没有起始码的数据不误拆");
  const uint8_t too_short[2] = {0x00, 0x00};
  units = mesh_video::SplitAnnexB(too_short, sizeof(too_short));
  Check(units.empty(), "短于 4 字节不拆");
}

void TestMultiSliceFrame() {
  // 一帧被拆成多个切片（硬件编码器常见）：类型都是 1 或 5。
  std::vector<uint8_t> stream;
  Append4(&stream, {0x67, 0x42, 0xC0, 0x1F});
  Append4(&stream, {0x68, 0xCE, 0x38, 0x80});
  for (int i = 0; i < 4; ++i) {
    Append4(&stream, {0x65, static_cast<uint8_t>(0x80 + i), 0x33, 0x77});
  }
  const std::vector<mesh_video::AnnexBNalUnit> units =
      mesh_video::SplitAnnexB(stream.data(), stream.size());
  Check(units.size() == 6, "多切片帧拆出 6 个 NAL");
  int idr = 0;
  for (const mesh_video::AnnexBNalUnit& unit : units) {
    if (unit.type == 5) ++idr;
  }
  Check(idr == 4, "四个切片都识别为 IDR");
}

}  // namespace

int main() {
  TestSplitFourByteStartCodes();
  TestMixedStartCodes();
  TestNonIdrSlice();
  TestExtractParameterSets();
  TestMissingParameterSets();
  TestEmptyAndGarbage();
  TestMultiSliceFrame();
  if (g_failed == 0) {
    std::printf("h264_annexb_test: 全部通过\n");
    return 0;
  }
  std::printf("h264_annexb_test: 失败 %d 项\n", g_failed);
  return 1;
}
