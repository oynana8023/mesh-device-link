#ifndef RUNNER_GPU_TELEMETRY_H_
#define RUNNER_GPU_TELEMETRY_H_

#include <optional>
#include <string>
#include <vector>

namespace mesh_gpu {

/// 一次 GPU 采样结果：读不到的项留空，绝不填 0 冒充读数。
struct GpuSnapshot {
  std::optional<double> usage_percent;
  std::optional<double> memory_used_mb;
  std::optional<double> temperature_c;
  std::optional<double> power_w;
  /// 数据来源说明，写进诊断日志：`pdh` / `nvml` / `pdh+nvml` / 空。
  std::string source;
};

/// GPU 实时指标采集：两条互补的路子。
///
/// 1. **PDH GPU Engine 计数器**（`\GPU Engine(*)\Utilization Percentage`）：
///    WDDM 2.0+ 起由系统提供，**NVIDIA / AMD / Intel 通用**，不需要厂商 SDK，
///    也不需要管理员权限。Win7/8 没有这套计数器，读不到就留空。
/// 2. **NVML**（`nvml.dll`，NVIDIA 驱动自带）：拿温度与功耗，这类数据 WDDM
///    不暴露。动态 LoadLibrary + GetProcAddress，**编译期不依赖任何 SDK 头**，
///    没装 NVIDIA 卡时加载失败即跳过。
///
/// 参考实现思路：Windows 任务管理器同款的 GPU Engine 计数器（PDH），以及
/// 开源项目 ProjectPhysX/hw-smi、JeremyMain/NVMLQuery-Windows 的动态 NVML 用法。
/// 只读、不写任何 GPU 状态。
class GpuTelemetry {
 public:
  GpuTelemetry() = default;
  ~GpuTelemetry();

  GpuTelemetry(const GpuTelemetry&) = delete;
  GpuTelemetry& operator=(const GpuTelemetry&) = delete;

  /// 采样一次；内部按需惰性初始化 PDH 查询与 NVML。
  GpuSnapshot Read();

  /// PDH GPU Engine 计数器是否可用（诊断用）；未初始化时为 false。
  bool EngineCountersAvailable() const { return engine_ready_; }

  /// NVML 是否加载成功（诊断用）。
  bool NvmlAvailable() const { return nvml_ready_; }

  /// 最近一次 NVML / PDH 的错误说明，诊断日志展示用；空串表示无错误。
  const std::string& last_error() const { return last_error_; }

 private:
  bool EnsureEngineCounters();
  bool EnsureNvml();
  void CloseNvml();

  // PDH 句柄以 void* 存在，避免头文件里拉进 pdh.h。
  void* query_ = nullptr;
  void* usage_counter_ = nullptr;
  void* memory_counter_ = nullptr;
  bool engine_ready_ = false;
  bool engine_tried_ = false;

  void* nvml_library_ = nullptr;
  void* nvml_device_ = nullptr;
  bool nvml_ready_ = false;
  bool nvml_tried_ = false;

  std::string last_error_;
};

}  // namespace mesh_gpu

#endif  // RUNNER_GPU_TELEMETRY_H_
