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
#include <vector>

/// 音频格式转换状态（双向共用）。
///
/// 端点混音格式常见为 48kHz / 32 位浮点 / 立体声，而会话协商规格通常是
/// 44.1kHz / PCM16 / 单声道。把原样字节直接对端播放会变调、出噪，所以采集侧
/// 转成协商规格、回放侧转成端点格式：位深解码 / 声道映射 / 线性重采样。
struct AudioConvertState {
  /// 下一个输出样点在输入历史中的位置（单位：输入帧）。
  double next_src_pos = 0.0;
  /// 已按目标声道数解交织的输入样点历史（float，[-1,1]）。
  std::vector<float> history;
  double src_rate = 0.0;
  double dst_rate = 0.0;
  int src_channels = 0;
  int dst_channels = 0;
};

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
  // 端点格式回放侧做转换，不要求对端送端点原生格式。
  std::mutex audio_mutex_;
  IAudioClient* audio_client_ = nullptr;
  IAudioRenderClient* audio_render_ = nullptr;
  WAVEFORMATEX* audio_format_ = nullptr;
  bool audio_ready_ = false;
  /// 回放转换状态：输入为对端 PCM16（会话协商规格），输出为端点混音格式。
  AudioConvertState render_convert_;
  /// 当前回放侧使用的对端规格（采样率 / 声道）；变化时重置转换状态。
  int render_spec_rate_ = 0;
  int render_spec_channels_ = 0;

  // WASAPI loopback 采集：采集默认渲染端点的回环声（系统回放声），后台线程
  // 读包经 `onAudioFrame` 回传 Dart；与回放资源独立管理，互不释放。
  std::mutex capture_mutex_;
  std::thread capture_thread_;
  std::atomic<bool> capture_running_{false};
  IAudioClient* capture_client_ = nullptr;
  IAudioCaptureClient* audio_capture_ = nullptr;
  WAVEFORMATEX* capture_format_ = nullptr;
  /// 采集转换状态：输入为端点混音格式，输出为会话协商规格（PCM16）。
  AudioConvertState capture_convert_;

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
  /// 写入一帧对端 PCM16 到默认渲染端点：按 [spec_rate] / [spec_channels]
  /// 声明输入规格，内部转换为端点混音格式后再写；空帧 / 失败返回 false。
  bool PlayAudioFrame(const flutter::EncodableValue& payload, int spec_rate,
                      int spec_channels, std::string& message);
  // 释放 WASAPI 渲染资源；重复调用安全。
  void ReleaseAudioRenderer();

  /// 启动采集线程；source 为 "mic" 时采物理麦克风（eCapture），其余采
  /// 渲染端点 loopback 系统回放声；[spec_rate] / [spec_channels] 为会话协商规格，采集侧按它
  /// 转换采样率与声道数（0 表示未协商，按 44100 / 单声道处理）。
  bool StartAudioCapture(const std::string& source, int spec_rate,
                         int spec_channels, std::string& message);
  // 停止采集线程并释放采集资源；重复调用安全。
  void StopAudioCapture();
  // 采集线程主循环：读包 → 组 PCM 字节列表 → 经 onAudioFrame 回传 Dart。
  void CaptureLoop();
};
