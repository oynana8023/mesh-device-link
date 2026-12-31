// PcmRing 算法测试：环形回绕、溢出丢最旧、不足补零、批写一致性。
// 与 audio_format_convert_test.cpp 同风格，随 analyze.yml 在 CI 编译运行。

#include <cstdio>
#include <cstring>
#include <vector>

#include "audio_pcm_ring.h"

namespace {

int g_failures = 0;

void Check(bool condition, const char* what) {
  if (condition) {
    std::printf("[ok] %s\n", what);
    return;
  }
  std::printf("[FAIL] %s\n", what);
  ++g_failures;
}

std::vector<uint8_t> Bytes(std::initializer_list<int> values) {
  std::vector<uint8_t> out;
  for (int v : values) out.push_back(static_cast<uint8_t>(v));
  return out;
}

std::vector<uint8_t> Take(mesh_audio::PcmRing& ring, size_t len) {
  std::vector<uint8_t> out(len, 0xEE);
  const size_t got = ring.Read(out.data(), len);
  out.resize(got);
  return out;
}

void TestBasicWriteRead() {
  mesh_audio::PcmRing ring(8);
  const auto src = Bytes({1, 2, 3});
  Check(ring.Write(src.data(), src.size()) == 0, "写入未满容量时无丢弃");
  Check(ring.Available() == 3, "已存字节数等于写入量");
  const auto got = Take(ring, 3);
  Check(got == src, "读出内容与写入一致");
  Check(ring.Empty(), "读空后为空");
}

void TestWrapAround() {
  mesh_audio::PcmRing ring(6);
  Check(ring.Write(Bytes({1, 2, 3, 4}).data(), 4) == 0, "首段 4 字节写入");
  Check(Take(ring, 3) == Bytes({1, 2, 3}), "先读 3 字节让读指针前移");
  // head=3, size=1（剩 4）；再写 5 字节会跨回绕点。
  Check(ring.Write(Bytes({5, 6, 7, 8, 9}).data(), 5) == 0, "跨回绕写入不丢弃");
  Check(ring.Available() == 6, "跨回绕后容量已满");
  Check(Take(ring, 6) == Bytes({4, 5, 6, 7, 8, 9}), "跨回绕读出顺序正确");
}

void TestOverflowDropsOldest() {
  mesh_audio::PcmRing ring(4);
  Check(ring.Write(Bytes({1, 2, 3, 4}).data(), 4) == 0, "填满容量");
  Check(ring.Write(Bytes({5, 6}).data(), 2) == 2, "溢出 2 字节被丢弃");
  Check(Take(ring, 4) == Bytes({3, 4, 5, 6}), "溢出后保留最新的 4 字节");
}

void TestOversizedWriteKeepsTail() {
  mesh_audio::PcmRing ring(4);
  Check(ring.Write(Bytes({1, 2, 3, 4, 5, 6, 7}).data(), 7) == 3,
        "一次写入超过容量时丢弃前 3 字节");
  Check(Take(ring, 4) == Bytes({4, 5, 6, 7}), "超量写入后只保留末尾数据");
}

void TestPartialReadAndSilenceFill() {
  mesh_audio::PcmRing ring(8);
  Check(ring.Write(Bytes({7, 8}).data(), 2) == 0, "写 2 字节");
  std::vector<uint8_t> dst(5, 0);
  const size_t got = ring.Read(dst.data(), dst.size());
  Check(got == 2, "读不足时只返回实际字节数");
  Check(dst[0] == 7 && dst[1] == 8, "读到的字节正确");
  Check(ring.Empty(), "读完后为空，渲染线程据此补静音");
}

void TestZeroCapacityIsNoOp() {
  mesh_audio::PcmRing ring(0);
  Check(ring.Write(Bytes({1, 2}).data(), 2) == 0, "零容量写入不崩溃");
  Check(ring.Read(nullptr, 0) == 0, "零容量读取返回 0");
  Check(ring.Available() == 0, "零容量始终为空");
}

void TestNullPointers() {
  mesh_audio::PcmRing ring(4);
  Check(ring.Write(nullptr, 4) == 0, "空源指针写入返回 0");
  Check(ring.Read(nullptr, 4) == 0, "空目标指针读取返回 0");
}

void TestClearKeepsCapacity() {
  mesh_audio::PcmRing ring(5);
  ring.Write(Bytes({1, 2, 3}).data(), 3);
  ring.Clear();
  Check(ring.Available() == 0 && ring.Capacity() == 5, "Clear 只清数据不动容量");
  ring.Write(Bytes({9}).data(), 1);
  Check(Take(ring, 1) == Bytes({9}), "Clear 后可继续写入读出");
}

void TestChunkedWriteMatchesSingleWrite() {
  // 同一批数据分多段写入，读出结果必须与一次写入逐字节一致（相位无关性）。
  std::vector<uint8_t> all(300);
  for (size_t i = 0; i < all.size(); ++i) all[i] = static_cast<uint8_t>(i % 251);

  mesh_audio::PcmRing single(512);
  single.Write(all.data(), all.size());

  mesh_audio::PcmRing chunked(512);
  size_t offset = 0;
  const size_t steps[] = {1, 7, 64, 3, 200, 25};
  size_t step_index = 0;
  while (offset < all.size()) {
    const size_t len = steps[step_index % (sizeof(steps) / sizeof(steps[0]))];
    const size_t take = offset + len > all.size() ? all.size() - offset : len;
    chunked.Write(all.data() + offset, take);
    offset += take;
    ++step_index;
  }

  std::vector<uint8_t> a(all.size(), 0);
  std::vector<uint8_t> b(all.size(), 0);
  single.Read(a.data(), a.size());
  chunked.Read(b.data(), b.size());
  Check(a == b, "分段写入与单次写入读出结果一致");
}

}  // namespace

int main() {
  TestBasicWriteRead();
  TestWrapAround();
  TestOverflowDropsOldest();
  TestOversizedWriteKeepsTail();
  TestPartialReadAndSilenceFill();
  TestZeroCapacityIsNoOp();
  TestNullPointers();
  TestClearKeepsCapacity();
  TestChunkedWriteMatchesSingleWrite();

  if (g_failures == 0) {
    std::printf("\n全部通过\n");
    return 0;
  }
  std::printf("\n失败 %d 项\n", g_failures);
  return 1;
}
