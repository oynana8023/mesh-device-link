#include "mesh_platform_handler.h"

#include <windows.h>

#include <flutter/encodable_value.h>
#include <flutter/standard_method_codec.h>

namespace {

long long FileTimeToLongLong(const FILETIME& ft) {
  ULARGE_INTEGER u;
  u.LowPart = ft.dwLowDateTime;
  u.HighPart = ft.dwHighDateTime;
  return static_cast<long long>(u.QuadPart);
}

flutter::EncodableMap BatteryStatus() {
  SYSTEM_POWER_STATUS status{};
  flutter::EncodableMap out;
  if (GetSystemPowerStatus(&status)) {
    if (status.BatteryLifePercent <= 100) {
      out.emplace("battery.level", static_cast<double>(status.BatteryLifePercent));
    }
    out.emplace("acOnline", status.ACLineStatus == 1);
  }
  return out;
}

flutter::EncodableMap MemoryStatus() {
  MEMORYSTATUSEX mem{};
  mem.dwLength = sizeof(mem);
  flutter::EncodableMap out;
  if (GlobalMemoryStatusEx(&mem)) {
    out.emplace("memory.total", static_cast<int64_t>(mem.ullTotalPhys));
    out.emplace("memory.available", static_cast<int64_t>(mem.ullAvailPhys));
  }
  return out;
}

flutter::EncodableMap StorageStatus() {
  ULARGE_INTEGER total{};
  ULARGE_INTEGER avail{};
  flutter::EncodableMap out;
  if (GetDiskFreeSpaceEx(nullptr, nullptr, &total, &avail)) {
    out.emplace("storage.total",
                static_cast<double>(total.QuadPart) / 1e9);
    out.emplace("storage.used",
                static_cast<double>(total.QuadPart - avail.QuadPart) / 1e9);
  }
  return out;
}

}  // namespace

MeshPlatformHandler::MeshPlatformHandler(flutter::FlutterEngine* engine) {
  channel_ = std::make_unique<flutter::MethodChannel<>>(
      engine->messenger(), "com.devicemesh/control",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HandleMethodCall(call, std::move(result));
      });
}

MeshPlatformHandler::~MeshPlatformHandler() = default;

void MeshPlatformHandler::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "getTelemetry") {
    result->Success(ReadTelemetry());
    return;
  }
  if (method == "getBluetooth") {
    result->Success(ReadBluetooth());
    return;
  }
  if (method == "executeCommand") {
    // 命令执行按 Windows 真实系统 API 映射；未落地的命令回 unsupported，
    // 不返回假成功。具体实现见下方 CommandDispatch。
    result->Success(flutter::EncodableMap{
        {"success", false},
        {"errorCode", "unsupported"},
        {"message", "该命令暂未在 Windows 落地"},
    });
    return;
  }

  result->NotImplemented();
}

flutter::EncodableValue MeshPlatformHandler::ReadTelemetry() {
  flutter::EncodableMap telemetry;

  auto battery = BatteryStatus();
  for (const auto& kv : battery) {
    telemetry.emplace(kv.first, kv.second);
  }
  auto memory = MemoryStatus();
  for (const auto& kv : memory) {
    telemetry.emplace(kv.first, kv.second);
  }
  auto storage = StorageStatus();
  for (const auto& kv : storage) {
    telemetry.emplace(kv.first, kv.second);
  }

  // CPU 占用：两次 GetSystemTimes 采样差值；首次调用无基线返回 null。
  FILETIME idle{}, kernel{}, user{};
  if (GetSystemTimes(&idle, &kernel, &user)) {
    long long total = FileTimeToLongLong(kernel) + FileTimeToLongLong(user);
    long long idle_now = FileTimeToLongLong(idle);
    std::lock_guard<std::mutex> lock(cpu_mutex_);
    if (last_cpu_total_ != 0) {
      long long total_delta = total - last_cpu_total_;
      long long idle_delta = idle_now - last_cpu_idle_;
      if (total_delta > 0) {
        double usage = 100.0 * (1.0 - static_cast<double>(idle_delta) /
                                          static_cast<double>(total_delta));
        usage = usage < 0 ? 0 : (usage > 100 ? 100 : usage);
        telemetry.emplace("cpu.usage", usage);
      }
    }
    last_cpu_total_ = total;
    last_cpu_idle_ = idle_now;
  }

  return flutter::EncodableValue(std::move(telemetry));
}

flutter::EncodableValue MeshPlatformHandler::ReadBluetooth() {
  // Windows 蓝牙枚举需 Windows.Devices.Bluetooth 异步 API 或 WMI；
  // 未接入前返回空列表，不编造蓝牙条目。
  return flutter::EncodableValue(flutter::EncodableList{});
}
