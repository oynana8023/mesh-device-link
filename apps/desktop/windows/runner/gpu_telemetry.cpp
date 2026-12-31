#include "gpu_telemetry.h"

#include <windows.h>
#include <pdh.h>
#include <pdhmsg.h>  // PDH_MORE_DATA / PDH_CSTATUS_*：状态码在 pdhmsg.h 里，pdh.h 不带

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace mesh_gpu {
namespace {

// NVML 最小类型声明：只用到本文件涉及的几个导出函数，避免引入 SDK 头文件。
using nvmlDevice_t = void*;
using nvmlReturn_t = int;
constexpr nvmlReturn_t kNvmlSuccess = 0;
constexpr int kNvmlTemperatureGpu = 0;

struct nvmlUtilization_t {
  unsigned int gpu;
  unsigned int memory;
};

struct nvmlMemory_t {
  unsigned long long total;
  unsigned long long free;
  unsigned long long used;
};

using nvmlInit_t = nvmlReturn_t (*)();
using nvmlShutdown_t = nvmlReturn_t (*)();
using nvmlDeviceGetCount_t = nvmlReturn_t (*)(unsigned int*);
using nvmlDeviceGetHandleByIndex_t =
    nvmlReturn_t (*)(unsigned int, nvmlDevice_t*);
using nvmlDeviceGetTemperature_t =
    nvmlReturn_t (*)(nvmlDevice_t, int, unsigned int*);
using nvmlDeviceGetPowerUsage_t = nvmlReturn_t (*)(nvmlDevice_t, unsigned int*);
using nvmlDeviceGetUtilizationRates_t =
    nvmlReturn_t (*)(nvmlDevice_t, nvmlUtilization_t*);
using nvmlDeviceGetMemoryInfo_t = nvmlReturn_t (*)(nvmlDevice_t, nvmlMemory_t*);

struct NvmlApi {
  nvmlInit_t init = nullptr;
  nvmlShutdown_t shutdown = nullptr;
  nvmlDeviceGetCount_t get_count = nullptr;
  nvmlDeviceGetHandleByIndex_t get_handle = nullptr;
  nvmlDeviceGetTemperature_t get_temperature = nullptr;
  nvmlDeviceGetPowerUsage_t get_power = nullptr;
  nvmlDeviceGetUtilizationRates_t get_utilization = nullptr;
  nvmlDeviceGetMemoryInfo_t get_memory = nullptr;
};

NvmlApi g_nvml;

template <typename T>
void LoadSymbol(HMODULE module, const char* name, T* out) {
  *out = reinterpret_cast<T>(GetProcAddress(module, name));
}

// 一次性把用到的导出符号抓齐；缺哪个就把哪个留空，调用处据此跳过。
void LoadNvmlSymbols(HMODULE module) {
  LoadSymbol(module, "nvmlInit_v2", &g_nvml.init);
  if (g_nvml.init == nullptr) {
    LoadSymbol(module, "nvmlInit", &g_nvml.init);
  }
  LoadSymbol(module, "nvmlShutdown", &g_nvml.shutdown);
  LoadSymbol(module, "nvmlDeviceGetCount_v2", &g_nvml.get_count);
  if (g_nvml.get_count == nullptr) {
    LoadSymbol(module, "nvmlDeviceGetCount", &g_nvml.get_count);
  }
  LoadSymbol(module, "nvmlDeviceGetHandleByIndex_v2", &g_nvml.get_handle);
  if (g_nvml.get_handle == nullptr) {
    LoadSymbol(module, "nvmlDeviceGetHandleByIndex", &g_nvml.get_handle);
  }
  LoadSymbol(module, "nvmlDeviceGetTemperature", &g_nvml.get_temperature);
  LoadSymbol(module, "nvmlDeviceGetPowerUsage", &g_nvml.get_power);
  LoadSymbol(module, "nvmlDeviceGetUtilizationRates", &g_nvml.get_utilization);
  LoadSymbol(module, "nvmlDeviceGetMemoryInfo", &g_nvml.get_memory);
}

// 取一个含通配符的计数器全部实例值：返回原始 double 数组。
// 计数器不存在（Win7/8 无 WDDM2 GPU 计数器，或本机无 GPU）时返回空并记录原因，
// 调用方据此留空，不上报假读数。
bool CollectInstances(PDH_HCOUNTER counter, std::vector<double>* out,
                      std::string* error) {
  if (counter == nullptr) {
    if (error != nullptr && error->empty()) *error = "GPU 计数器不存在";
    return false;
  }

  DWORD size = 0;
  DWORD count = 0;
  PDH_STATUS status = PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &size, &count,
                                        nullptr);
  if (status != PDH_MORE_DATA || size == 0 || count == 0) {
    if (error != nullptr && error->empty()) *error = "GPU 计数器无实例";
    return false;
  }

  std::vector<BYTE> buffer(size);
  auto* items = reinterpret_cast<PDH_FMT_COUNTERVALUE_ITEM_W*>(buffer.data());
  status = PdhGetFormattedCounterArrayW(counter, PDH_FMT_DOUBLE, &size, &count,
                                        items);
  if (status != ERROR_SUCCESS || count == 0) {
    if (error != nullptr && error->empty()) *error = "GPU 计数器读取失败";
    return false;
  }

  for (DWORD i = 0; i < count; ++i) {
    if (items[i].FmtValue.CStatus != PDH_CSTATUS_VALID_DATA &&
        items[i].FmtValue.CStatus != PDH_CSTATUS_NEW_DATA) {
      continue;
    }
    const double value = items[i].FmtValue.doubleValue;
    if (!std::isfinite(value)) continue;
    out->push_back(value);
  }
  return !out->empty();
}

// 占用率取最忙的那个引擎：任务管理器的「GPU 占用」就是这个口径，
// 把各引擎加起来会算出 >100% 的假读数。
std::optional<double> MaxUsagePercent(PDH_HCOUNTER counter, std::string* error) {
  std::vector<double> values;
  if (!CollectInstances(counter, &values, error)) return std::nullopt;
  const double best = *std::max_element(values.begin(), values.end());
  return (std::min)((std::max)(best, 0.0), 100.0);
}

// 显存按适配器求和：多卡 / 核显独显混合时，任务管理器展示的是合计。
std::optional<double> SumBytes(PDH_HCOUNTER counter, std::string* error) {
  std::vector<double> values;
  if (!CollectInstances(counter, &values, error)) return std::nullopt;
  double total = 0.0;
  for (double value : values) total += value;
  return total;
}

}  // namespace

GpuTelemetry::~GpuTelemetry() {
  if (query_ != nullptr) {
    PdhCloseQuery(static_cast<PDH_HQUERY>(query_));
    query_ = nullptr;
  }
  CloseNvml();
}

void GpuTelemetry::CloseNvml() {
  if (nvml_library_ != nullptr) {
    if (g_nvml.shutdown != nullptr && nvml_ready_) {
      g_nvml.shutdown();
    }
    FreeLibrary(static_cast<HMODULE>(nvml_library_));
  }
  nvml_library_ = nullptr;
  nvml_device_ = nullptr;
  nvml_ready_ = false;
}

bool GpuTelemetry::EnsureEngineCounters() {
  if (engine_tried_) return engine_ready_;
  engine_tried_ = true;

  PDH_HQUERY query = nullptr;
  PDH_STATUS status = PdhOpenQueryW(nullptr, 0, &query);
  if (status != ERROR_SUCCESS) {
    last_error_ = "PDH 查询打开失败";
    return false;
  }
  query_ = query;

  // 计数器句柄必须缓存：每次采样都 PdhAddEnglishCounterW 会把同一个计数器
  // 反复挂进查询，句柄越攒越多，采样越来越慢。
  PDH_HCOUNTER usage = nullptr;
  if (PdhAddEnglishCounterW(query, L"\\GPU Engine(*)\\Utilization Percentage", 0,
                            &usage) == ERROR_SUCCESS) {
    usage_counter_ = usage;
  }
  PDH_HCOUNTER memory = nullptr;
  if (PdhAddEnglishCounterW(query, L"\\GPU Adapter Memory(*)\\Dedicated Usage",
                            0, &memory) == ERROR_SUCCESS) {
    memory_counter_ = memory;
  }
  // 第一次采集建立基线，第二次起才有数值；这里不判断结果，交给 Read 处理。
  PdhCollectQueryData(query);
  engine_ready_ = usage_counter_ != nullptr;
  if (!engine_ready_) {
    last_error_ = "本机无 WDDM2 GPU 计数器（Win7/8 或虚拟机）";
  }
  return engine_ready_;
}

bool GpuTelemetry::EnsureNvml() {
  if (nvml_tried_) return nvml_ready_;
  nvml_tried_ = true;

  // 驱动把 nvml.dll 装进 System32；个别精简安装放在 NVSMI 目录，这里都试一遍。
  const wchar_t* candidates[] = {
      L"nvml.dll",
      L"C:\\Windows\\System32\\nvml.dll",
      L"C:\\Program Files\\NVIDIA Corporation\\NVSMI\\nvml.dll",
  };
  HMODULE module = nullptr;
  for (const wchar_t* path : candidates) {
    module = LoadLibraryW(path);
    if (module != nullptr) break;
  }
  if (module == nullptr) {
    return false;
  }
  LoadNvmlSymbols(module);
  if (g_nvml.init == nullptr || g_nvml.get_count == nullptr ||
      g_nvml.get_handle == nullptr) {
    FreeLibrary(module);
    return false;
  }
  if (g_nvml.init() != kNvmlSuccess) {
    FreeLibrary(module);
    return false;
  }
  unsigned int count = 0;
  if (g_nvml.get_count(&count) != kNvmlSuccess || count == 0) {
    if (g_nvml.shutdown != nullptr) g_nvml.shutdown();
    FreeLibrary(module);
    return false;
  }
  nvmlDevice_t device = nullptr;
  if (g_nvml.get_handle(0, &device) != kNvmlSuccess || device == nullptr) {
    if (g_nvml.shutdown != nullptr) g_nvml.shutdown();
    FreeLibrary(module);
    return false;
  }
  nvml_library_ = module;
  nvml_device_ = device;
  nvml_ready_ = true;
  return true;
}

GpuSnapshot GpuTelemetry::Read() {
  GpuSnapshot snapshot;
  bool used_pdh = false;
  bool used_nvml = false;

  // 计数器可能只挂上显存这一路（部分虚拟机会缺 GPU Engine），
  // 所以判据是查询句柄是否存在，而不是 engine_ready_。
  EnsureEngineCounters();
  if (query_ != nullptr) {
    PDH_STATUS status = PdhCollectQueryData(static_cast<PDH_HQUERY>(query_));
    if (status == ERROR_SUCCESS) {
      const auto usage = MaxUsagePercent(
          static_cast<PDH_HCOUNTER>(usage_counter_), &last_error_);
      if (usage.has_value()) {
        snapshot.usage_percent = usage;
        used_pdh = true;
      }
      // 显存：按适配器汇总「专用显存已用」，与任务管理器同口径。
      std::string memory_error;
      const auto memory =
          SumBytes(static_cast<PDH_HCOUNTER>(memory_counter_), &memory_error);
      if (memory.has_value()) {
        snapshot.memory_used_mb = *memory / (1024.0 * 1024.0);
        used_pdh = true;
      }
    }
  }

  if (EnsureNvml() && nvml_device_ != nullptr) {
    if (snapshot.usage_percent == std::nullopt &&
        g_nvml.get_utilization != nullptr) {
      nvmlUtilization_t utilization{};
      if (g_nvml.get_utilization(nvml_device_, &utilization) == kNvmlSuccess) {
        snapshot.usage_percent = static_cast<double>(utilization.gpu);
        used_nvml = true;
      }
    }
    if (snapshot.memory_used_mb == std::nullopt &&
        g_nvml.get_memory != nullptr) {
      nvmlMemory_t memory{};
      if (g_nvml.get_memory(nvml_device_, &memory) == kNvmlSuccess) {
        snapshot.memory_used_mb =
            static_cast<double>(memory.used) / (1024.0 * 1024.0);
        used_nvml = true;
      }
    }
    if (g_nvml.get_temperature != nullptr) {
      unsigned int celsius = 0;
      if (g_nvml.get_temperature(nvml_device_, kNvmlTemperatureGpu, &celsius) ==
          kNvmlSuccess) {
        snapshot.temperature_c = static_cast<double>(celsius);
        used_nvml = true;
      }
    }
    if (g_nvml.get_power != nullptr) {
      unsigned int milliwatts = 0;
      if (g_nvml.get_power(nvml_device_, &milliwatts) == kNvmlSuccess) {
        snapshot.power_w = static_cast<double>(milliwatts) / 1000.0;
        used_nvml = true;
      }
    }
  }

  if (used_pdh && used_nvml) {
    snapshot.source = "pdh+nvml";
  } else if (used_pdh) {
    snapshot.source = "pdh";
  } else if (used_nvml) {
    snapshot.source = "nvml";
  }
  return snapshot;
}

}  // namespace mesh_gpu
