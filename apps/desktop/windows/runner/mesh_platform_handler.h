#pragma once

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <audioclient.h>
#include <memory>
#include <mutex>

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

  // WASAPI 渲染回放：默认渲染端点的音频客户端与渲染客户端惰性初始化；
  // 格式以端点混音格式为准，对端 PCM 编码匹配属编码协商阶段收尾。
  std::mutex audio_mutex_;
  IAudioClient* audio_client_ = nullptr;
  IAudioRenderClient* audio_render_ = nullptr;
  WAVEFORMATEX* audio_format_ = nullptr;
  bool audio_ready_ = false;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableValue ReadTelemetry();
  flutter::EncodableValue ReadBluetooth();

  // 确保渲染客户端已初始化；失败回填 message 并返回 false。
  bool EnsureAudioRenderer(std::string& message);
  // 写入一帧对端 PCM 到默认渲染端点；空帧 / 初始化失败返回 false。
  bool PlayAudioFrame(const flutter::EncodableValue& payload,
                      std::string& message);
  // 释放 WASAPI 渲染资源；重复调用安全。
  void ReleaseAudioRenderer();
};
