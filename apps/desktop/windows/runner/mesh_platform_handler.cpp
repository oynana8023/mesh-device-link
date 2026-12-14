#include "mesh_platform_handler.h"

#include <windows.h>
#include <tlhelp32.h>

#include <flutter/encodable_value.h>
#include <flutter/standard_method_codec.h>

namespace {

// 宽字符转 UTF-8 窄串；入参为空或转换失败时返回空串，不编造名称。
std::string WideToUtf8(const WCHAR* wide) {
  if (wide == nullptr) return {};
  int needed = WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
  if (needed <= 1) return {};
  std::string result(needed - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, result.data(), needed, nullptr, nullptr);
  return result;
}

// 枚举当前进程快照；读不到快照时返回空列表，不编造进程条目。
flutter::EncodableList ProcessList() {
  flutter::EncodableList out;
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return out;

  PROCESSENTRY32W entry;
  entry.dwSize = sizeof(entry);
  if (Process32FirstW(snapshot, &entry)) {
    do {
      flutter::EncodableMap item;
      item.emplace("name", WideToUtf8(entry.szExeFile));
      item.emplace("pid", static_cast<int64_t>(entry.th32ProcessID));
      // 前台进程需遍历窗口归属，快照本身不可靠；置 false，不估算。
      item.emplace("foreground", false);
      out.push_back(flutter::EncodableValue(std::move(item)));
    } while (Process32NextW(snapshot, &entry));
  }
  CloseHandle(snapshot);
  return out;
}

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

// 媒体控制 APPCOMMAND 命令码（winuser.h 不导出 APPCOMMAND_* 常量，按系统值定义）。
// 经 WM_APPCOMMAND 广播到前台媒体会话，等价于系统媒体按键。
constexpr int kAppCommandMediaNextTrack = 11;
constexpr int kAppCommandMediaPreviousTrack = 12;
constexpr int kAppCommandMediaPlayPause = 13;
constexpr int kAppCommandMediaStop = 14;
constexpr int kAppCommandVolumeMute = 8;

// 将命令名映射为系统媒体 APPCOMMAND；未识别写入说明并返回 false。
bool DispatchMediaAppCommand(const std::string& command, std::string& message) {
  int appCommand;
  if (command == "mediaPlayPause") {
    appCommand = kAppCommandMediaPlayPause;
  } else if (command == "mediaNext") {
    appCommand = kAppCommandMediaNextTrack;
  } else if (command == "mediaPrevious") {
    appCommand = kAppCommandMediaPreviousTrack;
  } else if (command == "mediaStop") {
    appCommand = kAppCommandMediaStop;
  } else if (command == "mediaMuteToggle") {
    appCommand = kAppCommandVolumeMute;
  } else {
    message = "未识别的媒体命令：" + command;
    return false;
  }
  SendMessage(HWND_BROADCAST, WM_APPCOMMAND, 0,
              static_cast<LPARAM>(MAKELPARAM(appCommand, 0)));
  return true;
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
  if (method == "playAudioFrame") {
    // Windows 音频回放需 WASAPI 渲染管线；未接入前不播放，返回明确
    // unsupported，不伪造回放成功。音频帧参数（采样率 / 声道 / 位宽）由 Dart 会话规范携带。
    result->Success(flutter::EncodableMap{
        {"success", false},
        {"errorCode", "unsupported"},
        {"message", "Windows 音频回放尚未接入（WASAPI 渲染待落地）"},
    });
    return;
  }
  if (method == "startSystemAudioCapture" || method == "stopSystemAudioCapture") {
    // 扬声器回传的电脑侧采集为 WASAPI loopback（系统回放声音）；采集管线未落地前
    // 启动回 unsupported，停止无资源可释放即成功。不伪造可运行采集。
    if (method == "startSystemAudioCapture") {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "unsupported"},
          {"message", "Windows 系统声音采集尚未接入（WASAPI loopback 待落地）"},
      });
    } else {
      result->Success(flutter::EncodableMap{{"success", true}});
    }
    return;
  }
  if (method == "renderVideoFrame") {
    // 对端视频画面解码 / 渲染管线未落地前不显示，返回明确 unsupported，
    // 不伪造渲染成功。视频规格（分辨率 / 帧率 / 编码）由 Dart 会话规范携带。
    result->Success(flutter::EncodableMap{
        {"success", false},
        {"errorCode", "unsupported"},
        {"message", "Windows 视频渲染尚未接入（解码 / 渲染管线待落地）"},
    });
    return;
  }
  if (method == "startVideoCapture" || method == "stopVideoCapture") {
    // 电脑侧摄像头 / 桌面画面采集（Media Foundation / Desktop Duplication）未落地前
    // 启动回 unsupported，停止无资源可释放即成功。不伪造可运行采集。
    if (method == "startVideoCapture") {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "unsupported"},
          {"message", "Windows 视频采集尚未接入（摄像头 / 桌面捕获待落地）"},
      });
    } else {
      result->Success(flutter::EncodableMap{{"success", true}});
    }
    return;
  }
  if (method == "startScreenCapture" || method == "stopScreenCapture") {
    // 副屏投屏源：本机屏幕画面采集（Desktop Duplication）未落地前启动回 unsupported，
    // 停止无资源可释放即成功。不伪造可运行采集。
    if (method == "startScreenCapture") {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "unsupported"},
          {"message", "Windows 屏幕采集尚未接入（桌面复制待落地）"},
      });
    } else {
      result->Success(flutter::EncodableMap{{"success", true}});
    }
    return;
  }
  if (method == "executeCommand") {
    // 入参：{"command": 命令名, "args": {...}}。命令名取自 Dart 侧下发的 DeviceCommand.name。
    std::string command;
    const flutter::EncodableValue* arguments = call.arguments();
    if (arguments != nullptr) {
      if (const auto* args = std::get_if<flutter::EncodableMap>(arguments)) {
        if (auto it = args->find(flutter::EncodableValue("command")); it != args->end()) {
          if (const auto* name = std::get_if<std::string>(&it->second)) {
            command = *name;
          }
        }
      }
    }
    // 首批落地：系统媒体键（播放/暂停、切歌、停止、静音切换）。
    std::string mediaMessage;
    if (DispatchMediaAppCommand(command, mediaMessage)) {
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"message", "媒体键已发送"},
      });
      return;
    }
    // 其余命令未在 Windows 落地，一律回 unsupported，不返回假成功。
    std::string message = command.empty()
        ? "命令名为空"
        : "该命令暂未在 Windows 落地：" + command;
    result->Success(flutter::EncodableMap{
        {"success", false},
        {"errorCode", "unsupported"},
        {"message", message},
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

  telemetry.emplace("processes", flutter::EncodableValue(std::move(ProcessList())));

  return flutter::EncodableValue(std::move(telemetry));
}

flutter::EncodableValue MeshPlatformHandler::ReadBluetooth() {
  // Windows 蓝牙枚举需 Windows.Devices.Bluetooth 异步 API 或 WMI；
  // 未接入前返回空列表，不编造蓝牙条目。
  return flutter::EncodableValue(flutter::EncodableList{});
}
