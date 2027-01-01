#pragma once

#include <cstddef>
#include <cstdint>
#include <vector>

/// Annex-B（H.264 字节流）解析：拆 NAL 单元、找 SPS/PPS、判 IDR。
///
/// 为什么不塞进 `h264_decoder.cpp`：这些是纯字节运算，跟平台无关。放在头文件里
/// 就能被云端 g++ 的算法测试直接覆盖（`tools/native/h264_annexb_test.cpp`），
/// 不必等 Windows CI 才知道拆包逻辑对不对。
namespace mesh_video {

/// 一个 NAL 单元在原始缓冲里的位置。
struct AnnexBNalUnit {
  /// NAL 头（不含起始码）在缓冲里的偏移。
  size_t header_offset = 0;
  /// NAL 负载字节数（含 NAL 头本身，不含起始码）。
  size_t size = 0;
  /// NAL 类型（nal_unit_type，5 位）：7 = SPS、8 = PPS、5 = IDR 切片、1 = 非 IDR 切片。
  int type = 0;
};

/// 拆出所有 NAL 单元。起始码支持 3 字节（00 00 01）与 4 字节（00 00 00 01），
/// 两者可混用（硬件编码器输出常见混用）。非法 / 空输入返回空表。
inline std::vector<AnnexBNalUnit> SplitAnnexB(const uint8_t* data, size_t size) {
  std::vector<AnnexBNalUnit> units;
  if (data == nullptr || size < 4) return units;
  // 先收集所有起始码位置：统一指向「00 00 01」里那个 1，4 字节起始码也一样
  // （前面的 00 算起始码的一部分，不算负载）。
  std::vector<size_t> starts;
  for (size_t i = 0; i + 2 < size; ++i) {
    if (data[i] != 0 || data[i + 1] != 0) continue;
    if (data[i + 2] == 1) {
      starts.push_back(i + 2);
      i += 2;
    } else if (data[i + 2] == 0 && i + 3 < size && data[i + 3] == 1) {
      starts.push_back(i + 3);
      i += 3;
    }
  }
  for (size_t index = 0; index < starts.size(); ++index) {
    const size_t payload = starts[index] + 1;
    size_t payload_end = index + 1 < starts.size() ? starts[index + 1] - 2 : size;
    if (payload_end > size) payload_end = size;
    // 下一个起始码若是 4 字节形式，其首字节 00 落在负载末尾，去掉；
    // NAL 的 trailing_zero_8bits 也一并去掉（对解码器无意义，留着反而易误判）。
    while (payload_end > payload && data[payload_end - 1] == 0) --payload_end;
    if (payload_end <= payload) continue;
    AnnexBNalUnit unit;
    unit.header_offset = payload;
    unit.size = payload_end - payload;
    unit.type = data[payload] & 0x1F;
    units.push_back(unit);
  }
  return units;
}

/// 码流里是否含指定类型的 NAL。
inline bool HasNalType(const uint8_t* data, size_t size, int type) {
  for (const AnnexBNalUnit& unit : SplitAnnexB(data, size)) {
    if (unit.type == type) return true;
  }
  return false;
}

/// 是否含 IDR 切片（新接入 / 丢参考帧时需要它才能起画面）。
inline bool HasIdrSlice(const uint8_t* data, size_t size) {
  return HasNalType(data, size, 5);
}

/// 从码流里抽出 SPS(7) + PPS(8)，统一成 4 字节起始码顺序拼好。
///
/// Media Foundation 的解码器要 `MF_MT_MPEG_SEQUENCE_HEADER` 才肯建输入类型；
/// 参数集来自码流本身（IDR 前的那几个 NAL），抽出来喂给它即可。缺少任一
/// 参数集时返回 false——这时候建解码器注定失败，早点如实报比黑屏好。
inline bool ExtractParameterSets(const uint8_t* data, size_t size,
                                 std::vector<uint8_t>* out) {
  if (out == nullptr) return false;
  out->clear();
  if (data == nullptr || size == 0) return false;
  std::vector<uint8_t> sps;
  std::vector<uint8_t> pps;
  for (const AnnexBNalUnit& unit : SplitAnnexB(data, size)) {
    std::vector<uint8_t>* target = nullptr;
    if (unit.type == 7 && sps.empty()) {
      target = &sps;
    } else if (unit.type == 8 && pps.empty()) {
      target = &pps;
    }
    if (target == nullptr) continue;
    target->insert(target->end(), {0x00, 0x00, 0x00, 0x01});
    target->insert(target->end(), data + unit.header_offset,
                   data + unit.header_offset + unit.size);
  }
  if (sps.empty() || pps.empty()) return false;
  out->reserve(sps.size() + pps.size());
  out->insert(out->end(), sps.begin(), sps.end());
  out->insert(out->end(), pps.begin(), pps.end());
  return true;
}

}  // namespace mesh_video
