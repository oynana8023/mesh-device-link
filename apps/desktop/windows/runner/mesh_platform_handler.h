#pragma once

#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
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

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableValue ReadTelemetry();
  flutter::EncodableValue ReadBluetooth();
};
