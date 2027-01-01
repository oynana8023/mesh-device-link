#pragma once

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

/// 入站 H.264 解码（Windows：Media Foundation H.264 解码 MFT）。
///
/// 和 Android 侧 `H264FrameDecoder` 对称：Annex-B 码流进，JPEG 出。之所以解完
/// 还要再压 JPEG，是因为 Dart 侧的渲染路径是 `Image.memory`（只认图片），把
/// 画面重压一张小图就能复用同一条渲染链，不必注册 Flutter Texture。
///
/// 参数集（SPS/PPS）从码流里抽（`h264_annexb.h`），抽不到就如实失败——不给
/// 解码器喂半套配置，避免「建起来了但一直没画面」这种最难查的状态。
///
/// 非 Windows 平台（云端 Linux 静态检查）保留桩实现，一律返回失败。
namespace mesh_video {

class H264Decoder {
 public:
  H264Decoder();
  ~H264Decoder();
  H264Decoder(const H264Decoder&) = delete;
  H264Decoder& operator=(const H264Decoder&) = delete;

  /// 解一帧 Annex-B，成功时把 JPEG 写进 `jpeg`、返回 true。
  ///
  /// `timestamp_ms` 是发送端的采集时间：喂给解码器做时间轴（乱序 / 丢帧时
  /// 解码器能自己纠），不能全填 0，否则若干 MFT 会按「重复帧」处理。
  /// 返回 false 时 `error` 里是原因（空字符串表示「这帧还没解出画面」，
  /// 属于解码器攒延迟，不算错误）。
  bool Decode(const uint8_t* annexb, size_t size, int64_t timestamp_ms,
              std::vector<uint8_t>* jpeg, std::string* error);

  /// 释放 MFT / 缓存的参数集；重复调用安全。
  void Stop();

  bool running() const;

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

/// 本机 H.264 解码是否可用；不可用时 `detail` 给出原因（进诊断日志）。
bool H264DecoderAvailable(std::string* detail);

}  // namespace mesh_video
