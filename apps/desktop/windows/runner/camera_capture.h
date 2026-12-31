#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

/// Windows 摄像头采集（Media Foundation SourceReader → WIC JPEG）。
///
/// 与桌面复制采集（`desktop_capture.h`）对称：只负责把摄像头画面变成 JPEG 帧，
/// 帧交给回调由侧车经 `onVideoFrame` 上行。非 Windows 平台保留空实现，启动一律
/// 返回 false，不伪造采集能力。
namespace mesh_camera {

struct CameraCaptureOptions {
  /// 长边上限（像素）；超出的帧等比缩到这个上限。
  int max_long_side = 960;
  /// JPEG 质量（0–100）。
  int jpeg_quality = 60;
  /// 上行最小间隔（毫秒）；不足则丢帧。
  int min_interval_ms = 100;
  /// 摄像头序号（多摄设备时选第几路，从 0 起）。
  int device_index = 0;
};

using CameraFrameCallback = std::function<void(std::vector<uint8_t>)>;

/// 启动采集；同步完成设备枚举 / 读取器初始化，失败返回 false 并填 `error`。
bool StartCameraCapture(const CameraCaptureOptions& options,
                        CameraFrameCallback on_frame, std::string* error);

/// 运行期热调画质：只改 JPEG 质量与最小帧间隔，不重启 Media Foundation 会话。
void SetCameraCaptureQuality(int jpeg_quality, int min_interval_ms);

/// 停止采集并释放资源；重复调用安全。
void StopCameraCapture();

bool CameraCaptureRunning();

int CameraCaptureFrameCount();

int CameraCaptureErrorCount();

std::string CameraCaptureLastError();

/// 当前（或最近一次）采集的设备友好名，供诊断与回执展示；无则为空串。
std::string CameraCaptureDeviceName();

}  // namespace mesh_camera
