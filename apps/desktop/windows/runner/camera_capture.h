#pragma once

#include <cmath>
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

/// 摄像头硬件控制参数（曝光 / 对焦）。
///
/// 单位对用户友好：曝光用毫秒、对焦用屈光度（0 = 无限远，越大越近）；
/// 各驱动自己的量程 / 对数档位换算在采集层做，界面不关心。
struct CameraControlOptions {
  /// 自动曝光；false 时按 `exposure_ms` 手动下发。
  bool auto_exposure = true;
  /// 手动曝光目标时长（毫秒）；仅 `auto_exposure` 为 false 时生效。
  int exposure_ms = 15;
  /// 自动对焦；false 时按 `focus_dip` 手动下发。
  bool auto_focus = true;
  /// 手动焦距（屈光度 0–10）；仅 `auto_focus` 为 false 时生效。
  double focus_dip = 0;
};

/// 曝光毫秒 → DirectShow 的 log2(秒) 档位，并按设备量程夹住。
///
/// DirectShow（IAMCameraControl）里曝光值就是 `log2(曝光秒数)`：-6 ≈ 1/64 s。
/// 抽成纯函数是为了能在 Linux 上直接跑断言——云端编不了 Windows 侧车，但这
/// 段换算是唯一容易算错的地方（把毫秒当秒、漏夹量程都会让画面全黑或全白）。
///
/// `range_valid` 为 false 表示没拿到设备量程，此时只做 1–200 ms 的粗夹。
inline long CameraExposureRawValue(int exposure_ms, bool range_valid,
                                   long range_min, long range_max) {
  int clamped_ms = exposure_ms;
  if (clamped_ms < 1) clamped_ms = 1;
  if (clamped_ms > 200) clamped_ms = 200;
  const double seconds = static_cast<double>(clamped_ms) / 1000.0;
  long value = static_cast<long>(std::lround(std::log2(seconds)));
  if (range_valid) {
    if (value < range_min) value = range_min;
    if (value > range_max) value = range_max;
  }
  return value;
}

/// 屈光度（0–10，越大越近）→ 设备量程内的对焦值。
///
/// 每颗镜头的量程与标定都不同，屈光度没法反推米制焦距，只能按量程归一：
/// dip 0 → 量程下限（多为无限远），dip 10 → 量程上限。拿不到量程时按常见的
/// 0–250 归一，保持同样的单调方向。
inline long CameraFocusRawValue(double focus_dip, bool range_valid,
                                long range_min, long range_max) {
  double ratio = focus_dip / 10.0;
  if (ratio < 0.0) ratio = 0.0;
  if (ratio > 1.0) ratio = 1.0;
  if (range_valid && range_max > range_min) {
    const double span = static_cast<double>(range_max - range_min);
    return range_min + static_cast<long>(std::lround(ratio * span));
  }
  return static_cast<long>(std::lround(ratio * 250.0));
}

using CameraFrameCallback = std::function<void(CameraFrame)>;

/// 枚举当前可用的摄像头（设备名）。调用方用它在界面上让用户挑，不需要先
/// 启动采集；Media Foundation 不可用或没有设备时返回空列表。
///
/// 必须在 COM 已初始化的线程调用（侧车在平台线程上调用）。
std::vector<std::string> ListCameraDevices();

/// 当前摄像头是否暴露硬件控制接口（IAMCameraControl）。未启动采集时为 false。
bool CameraControlsSupported();

/// 下发曝光 / 对焦控制；真的调到设备才返回 true。
///
/// 驱动不提供 IAMCameraControl（很多内置 / 虚拟摄像头就是不提供）时返回 false，
/// 并在 `detail` 里写清原因——调用方据此如实回 unsupported，不假装生效。
bool SetCameraControls(const CameraControlOptions& options, std::string* detail);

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
