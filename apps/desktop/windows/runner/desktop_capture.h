#pragma once

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

/// Windows 桌面画面采集（DXGI Desktop Duplication → WIC JPEG）。
///
/// 只负责「把本机主屏画面变成一串 JPEG 帧」，不含网络与协议：帧交给回调，
/// 由侧车经 `onVideoFrame` 上行，与 Android 侧 `MediaProjection` 一路对称。
/// 非 Windows 平台（云端 Linux 静态检查）保留空实现，启动一律返回 false。
namespace mesh_capture {

/// 一帧上行画面：JPEG 或 H.264 码流，以及是否关键帧。
///
/// 编码格式随帧走而不是靠会话配置猜：编码器运行期可能失败回落 JPEG，
/// 若只在建会话时约定一次格式，回落那一帧对端就必然解错。
struct DesktopFrame {
  std::vector<uint8_t> data;
  /// `h264` = Annex-B 码流；`mjpeg` = 完整 JPEG。
  std::string codec = "mjpeg";
  /// H.264 关键帧（IDR）标记；JPEG 固定 true。
  bool keyframe = true;
};

struct DesktopCaptureOptions {
  /// 长边上限（像素）；超出的帧等比缩到这个上限。
  int max_long_side = 960;
  /// JPEG 质量（0–100）。
  int jpeg_quality = 60;
  /// 上行最小间隔（毫秒）；不足则丢帧，避免无线带宽被刷穿。
  int min_interval_ms = 100;
  /// 抓第几块屏（0 起，按虚拟屏从左到右排）。-1 表示不限：DXGI 取第一块输出，
  /// GDI 抓整块虚拟屏（多屏横向拼在一起）。
  int monitor_index = -1;
  /// 是否把系统鼠标指针合成进画面。桌面复制与 BitBlt 默认都不含光标，
  /// 不合成的话手机上看不到鼠标，也就不可能「点哪儿是哪儿」。
  bool include_cursor = true;
  /// 优先用 H.264 上行（1080p 下 JPEG 每帧两三百 KB，无线根本扛不住）。
  /// 编码器不可用或运行中失败时**自动逐帧回落** JPEG，不掉整条链路。
  bool prefer_h264 = true;
  /// H.264 目标码率（bps）；0 表示按分辨率自动估算。
  int h264_bitrate = 0;
  /// H.264 关键帧间隔（帧数）；0 取默认 30。
  int h264_keyframe_interval = 30;
};

/// 帧回调：在采集线程上触发。调用方需自行保证线程安全。
using DesktopFrameCallback = std::function<void(DesktopFrame)>;

/// 启动采集。同步完成设备 / 输出 / 复制会话初始化，初始化失败返回 false 并填
/// `error`；成功后帧从回调流出，直到 `Stop()`。
bool StartDesktopCapture(const DesktopCaptureOptions& options,
                         DesktopFrameCallback on_frame, std::string* error);

/// 停止采集并释放全部资源；重复调用安全。
void StopDesktopCapture();

/// 运行期热调画质：只改 JPEG 质量与最小帧间隔，不重启采集会话。
/// 采集未在运行时仅记录目标值，供下次启动沿用；参数越界按钳位处理。
void SetDesktopCaptureQuality(int jpeg_quality, int min_interval_ms);

/// 是否正在采集。
bool DesktopCaptureRunning();

/// 已成功上行的帧数（自上次启动累计）。
int DesktopCaptureFrameCount();

/// 采集 / 编码失败次数（自上次启动累计；不含正常的「无新帧」超时）。
int DesktopCaptureErrorCount();

/// 最近一次失败原因（成功启动后为空）。
std::string DesktopCaptureLastError();

/// 当前是否真的在用 H.264 上行（编码器已启动且未回落）。
bool DesktopCaptureH264Active();

/// H.264 编码器的一句话状态（进诊断日志，如「未启用」/「启动失败：…」）。
std::string DesktopCaptureH264Status();

/// 请求下一个关键帧（画质热调 / 对端丢包恢复时用）。
bool RequestDesktopCaptureKeyFrame();

/// 当前采集通道：`dxgi`（桌面复制，Win8+）或 `gdi`（BitBlt 兜底，Win7 可用）。
std::string DesktopCaptureMode();

/// 本机显示器数量（多屏选择用）。非 Windows 返回 0。
int DesktopOutputCount();

/// 第 [index] 块屏的尺寸与位置描述，如 `1920x1080+0+0`；越界返回空串。
std::string DesktopOutputGeometry(int index);

}  // namespace mesh_capture
