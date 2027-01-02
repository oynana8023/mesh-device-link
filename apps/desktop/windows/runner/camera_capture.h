#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

/// Windows 摄像头采集（Media Foundation SourceReader → H.264 / WIC JPEG）。
///
/// 与桌面复制采集（`desktop_capture.h`）对称：只负责把摄像头画面变成 JPEG 帧，
/// 帧交给回调由侧车经 `onVideoFrame` 上行。非 Windows 平台保留空实现，启动一律
/// 返回 false，不伪造采集能力。
namespace mesh_camera {

/// 一帧上行画面：H.264 码流或 JPEG，以及是否关键帧。
///
/// 编码格式随帧走：编码器运行期可能失败回落 JPEG，只在建会话时约定一次格式，
/// 回落那一帧对端必然解错。
struct CameraFrame {
  std::vector<uint8_t> data;
  /// `h264` = Annex-B 码流；`mjpeg` = 完整 JPEG。
  std::string codec = "mjpeg";
  /// H.264 关键帧（IDR）标记；JPEG 固定 true。
  bool keyframe = true;
};

struct CameraCaptureOptions {
  /// 长边上限（像素）；超出的帧等比缩到这个上限。
  int max_long_side = 960;
  /// JPEG 质量（0–100）。
  int jpeg_quality = 60;
  /// 上行最小间隔（毫秒）；不足则丢帧。
  int min_interval_ms = 100;
  /// 摄像头序号（多摄设备时选第几路，从 0 起）。
  int device_index = 0;
  /// 摄像头设备名（friendly name）；非空时优先按名字匹配，匹配不到才回落到
  /// `device_index`。名字比序号稳：插拔一次序号就变，名字不变。
  std::string device_name;
  /// 优先用 H.264 上行（摄像头 720p 下 JPEG 每帧两百多 KB，无线扛不住）。
  /// 编码器不可用或运行中失败时逐帧回落 JPEG，不掉整条链路。
  bool prefer_h264 = true;
  /// H.264 目标码率（bps）；0 表示按分辨率自动估算。
  int h264_bitrate = 0;
  /// H.264 关键帧间隔（帧数）；0 取默认 30。
  int h264_keyframe_interval = 30;
};

using CameraFrameCallback = std::function<void(CameraFrame)>;

/// 枚举当前可用的摄像头（设备名）。调用方用它在界面上让用户挑，不需要先
/// 启动采集；Media Foundation 不可用或没有设备时返回空列表。
///
/// 必须在 COM 已初始化的线程调用（侧车在平台线程上调用）。
std::vector<std::string> ListCameraDevices();

/// 启动采集；同步完成设备枚举 / 读取器初始化，失败返回 false 并填 `error`。
bool StartCameraCapture(const CameraCaptureOptions& options,
                        CameraFrameCallback on_frame, std::string* error);

/// 运行期热调画质：只改 JPEG 质量与最小帧间隔，不重启 Media Foundation 会话。
void SetCameraCaptureQuality(int jpeg_quality, int min_interval_ms);

/// 运行期热调 H.264 码率（bps）；<=0 表示按分辨率自动。
void SetCameraCaptureBitrate(int bitrate_bps);

/// 请求下一帧关键帧（对端解不出画面时用）；当前没在编 H.264 时返回 false。
bool RequestCameraKeyFrame();

/// 当前是否真的在用 H.264 上行；不可用时 `detail` 给出原因（进诊断日志）。
bool CameraCaptureH264Active(std::string* detail);

/// 停止采集并释放资源；重复调用安全。
void StopCameraCapture();

bool CameraCaptureRunning();

int CameraCaptureFrameCount();

int CameraCaptureErrorCount();

std::string CameraCaptureLastError();

/// 当前（或最近一次）采集的设备友好名，供诊断与回执展示；无则为空串。
std::string CameraCaptureDeviceName();

}  // namespace mesh_camera
