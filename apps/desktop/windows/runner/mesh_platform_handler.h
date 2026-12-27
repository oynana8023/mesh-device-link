#pragma once

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>
#include <audioclient.h>
#include <atomic>
#include <chrono>
#include <memory>
#include <mutex>
#include <thread>

/// Windows 原生侧车：经 MethodChannel 与 Dart 侧互通。
///
/// 采集读数全部来自 Win32 真实系统 API；读不到的指标不回传伪造值。
/// 通道名与 Android 侧、Dart 采集器保持一致：`com.devicemesh/control`。
class MeshPlatformHandler {
 public:
  explicit MeshPlatformHandler(flutter::FlutterEngine* engine);
  ~MeshPlatformHandler();

  MeshPlatformHandler(const MeshPlatformHandler&) = delete;
  MeshPlatformHandler& operator=(const MeshPlatformHandler&) = delete;

 private:
  std::unique_ptr<flutter::MethodChannel<>> channel_;

  // CPU 两次采样基线，用于计算两次调用间的占用百分比。
  std::mutex cpu_mutex_;
  long long last_cpu_total_ = 0;
  long long last_cpu_idle_ = 0;

  // 网络两次采样基线，用于计算两次调用间的上下行速率（KB/s）。
  std::mutex net_mutex_;
  long long last_in_octets_ = 0;
  long long last_out_octets_ = 0;
  std::chrono::steady_clock::time_point last_net_time_;

  // WASAPI 渲染回放：默认渲染端点的音频客户端与渲染客户端惰性初始化；
  // 格式以端点混音格式为准，对端 PCM 编码匹配属编码协商阶段收尾。
  std::mutex audio_mutex_;
  IAudioClient* audio_client_ = nullptr;
  IAudioRenderClient* audio_render_ = nullptr;
  WAVEFORMATEX* audio_format_ = nullptr;
  bool audio_ready_ = false;

  // WASAPI loopback 采集：采集默认渲染端点的回环声（系统回放声），后台线程
  // 读包经 `onAudioFrame` 回传 Dart；与回放资源独立管理，互不释放。
  std::mutex capture_mutex_;
  std::thread capture_thread_;
  std::atomic<bool> capture_running_{false};
  IAudioClient* capture_client_ = nullptr;
  IAudioCaptureClient* audio_capture_ = nullptr;
  WAVEFORMATEX* capture_format_ = nullptr;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableValue ReadTelemetry();
  // 网络两次采样差值换算上下行速率（KB/s）；首次无基线不上报。
  flutter::EncodableMap NetworkThroughput();
  flutter::EncodableValue ReadBluetooth();
  flutter::EncodableValue ReadHardwareInfo();

  // 诊断：原生环境补充信息（系统版本 / 处理器架构），供诊断快照回填。
  flutter::EncodableValue ReadDiagnosticEnv();
  // 诊断：把日志文本写到临时目录，回传窄串路径；失败返回 false。
  bool ExportDiagnosticLog(const std::string& text, std::string& out_path);

  // 写/删 HKCU Run 自启动注册表项；失败回填 message 并返回 false。
  bool SetAutoStart(bool enabled, std::string& message);

  // 确保渲染客户端已初始化；失败回填 message 并返回 false。
  bool EnsureAudioRenderer(std::string& message);
  // 写入一帧对端 PCM 到默认渲染端点；空帧 / 初始化失败返回 false。
  bool PlayAudioFrame(const flutter::EncodableValue& payload,
                      std::string& message);
  // 释放 WASAPI 渲染资源；重复调用安全。
  void ReleaseAudioRenderer();

  // 启动采集线程；source 为 "mic" 时采物理麦克风（eCapture），其余采
  // 渲染端点 loopback 系统回放声；失败回填 message 并返回 false。
  bool StartAudioCapture(const std::string& source, std::string& message);
  // 停止采集线程并释放采集资源；重复调用安全。
  void StopAudioCapture();
  // 采集线程主循环：读包 → 组 PCM 字节列表 → 经 onAudioFrame 回传 Dart。
  void CaptureLoop();
};
