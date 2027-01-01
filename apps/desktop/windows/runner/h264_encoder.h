#pragma once

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

/// H.264 硬件 / 系统编码（Windows：Media Foundation H.264 MFT）。
///
/// 为什么放在侧车而不是 Dart：Dart 侧没有系统 H.264 编码器，纯软件编码在
/// 1080p 上会吃掉一整颗核。这里只做「BGRA 帧进 → Annex-B 码流出」，
/// 采集、缩放（`h264_pixel_convert.h` 的面积平均）与上行节流都在外层。
///
/// 非 Windows 平台（云端 Linux 静态检查）保留桩实现，`Start` 一律返回 false，
/// 采集端据此自动回落 MJPEG，不会出现「声明支持但没有编码器」的假开关。
namespace mesh_video {

class H264Encoder {
 public:
  H264Encoder();
  ~H264Encoder();
  H264Encoder(const H264Encoder&) = delete;
  H264Encoder& operator=(const H264Encoder&) = delete;

  /// 以固定目标分辨率启动编码器；`bitrate_bps` <= 0 时按分辨率估算，
  /// `keyframe_interval` <= 0 时取 30 帧。失败时填 `error` 且 `running()` 保持 false。
  bool Start(int width, int height, int fps, int bitrate_bps,
             int keyframe_interval, std::string* error);

  /// 停止并释放 MFT；重复调用安全。
  void Stop();

  bool running() const;

  int width() const;
  int height() const;

  /// 编码一帧：源是任意尺寸的 BGRA（屏幕采集常见 1920×1080、行有 padding），
  /// 内部按 Start 时的目标分辨率做面积平均缩放后转 NV12 再编码。
  /// `annexb` 会被清空后写入本帧产出的 Annex-B 字节（首个 IDR 前自动补 SPS/PPS）；
  /// 编码器仍在攒延迟时可能产出空 vector，调用方按「这帧没有可发数据」处理。
  /// 返回 false 表示编码失败，`error` 里是原因，调用方应停止 H.264 并回落。
  bool Encode(const uint8_t* bgra, int src_stride, int src_width, int src_height,
              std::vector<uint8_t>* annexb, bool* keyframe, std::string* error);

  /// 请求下一帧出 IDR（切换画质 / 丢包后恢复用）。
  bool RequestKeyFrame();

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

/// 本机 H.264 编码是否可用；不可用时 `detail` 给出原因（进诊断日志）。
bool H264EncoderAvailable(std::string* detail);

}  // namespace mesh_video
