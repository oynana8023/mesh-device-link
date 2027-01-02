#include "mesh_platform_handler.h"

#include "camera_capture.h"
#include "desktop_capture.h"
#include "h264_annexb.h"
#include "h264_decoder.h"
#include "gamma_ramp.h"
#include "h264_encoder.h"

#include <windows.h>
#include <dpapi.h>
#include <winbase.h>
#include <tlhelp32.h>
#include <iphlpapi.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <functiondiscoverykeys_devpkey.h>
#include <wbemidl.h>
#include <comdef.h>
#include <oleauto.h>
#include <physicalmonitorenumerationapi.h>
#include <lowlevelmonitorconfigurationapi.h>
#include <shellapi.h>
#include <powrprof.h>

#include <atomic>
#include <array>
#include <mutex>
#include <string>
#include <vector>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include "tray_bridge.h"
#include <functional>
#include <optional>
#include <cmath>
#include <algorithm>
#include <cstdlib>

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

// UTF-8 窄串转宽串；入参为空返回空串。端点 ID 取回后再用它查设备。
std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  int needed = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                                   static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring wide(needed, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(),
                      static_cast<int>(utf8.size()), wide.data(), needed);
  return wide;
}

// GetIfTable 枚举结果：错误码、非回环接口数、入 / 出八位组累计。
struct IfTableSnapshot {
  DWORD error = 0;
  ULONG nonLoopback = 0;
  long long inOctets = 0;
  long long outOctets = 0;
};

// 枚举接口表；先 NULL 首参查大小，失败则按固定初始 buffer 兜底重试。
IfTableSnapshot CollectIfTable() {
  IfTableSnapshot snap;
  ULONG size = 0;
  DWORD hr = GetIfTable(nullptr, &size, FALSE);
  if (hr != ERROR_BUFFER_OVERFLOW) {
    size = sizeof(MIB_IFTABLE) + 64 * sizeof(MIB_IFROW);
  }
  PMIB_IFTABLE table = static_cast<PMIB_IFTABLE>(malloc(size));
  if (table == nullptr) {
    snap.error = ERROR_OUTOFMEMORY;
    return snap;
  }
  hr = GetIfTable(table, &size, FALSE);
  if (hr != NO_ERROR) {
    free(table);
    snap.error = hr;
    return snap;
  }
  for (ULONG i = 0; i < table->dwNumEntries; ++i) {
    const auto& row = table->table[i];
    if (row.dwType == IF_TYPE_SOFTWARE_LOOPBACK) continue;
    ++snap.nonLoopback;
    snap.inOctets += static_cast<long long>(row.dwInOctets);
    snap.outOctets += static_cast<long long>(row.dwOutOctets);
  }
  free(table);
  return snap;
}

// 网络接口表错误码转短文案，便于诊断日志定位具体失败原因。
std::string IfTableErrorText(DWORD err) {
  switch (err) {
    case ERROR_INVALID_PARAMETER:
      return "ERROR_INVALID_PARAMETER";
    case ERROR_NOT_SUPPORTED:
      return "ERROR_NOT_SUPPORTED";
    case ERROR_OUTOFMEMORY:
      return "ERROR_OUTOFMEMORY";
    case ERROR_INSUFFICIENT_BUFFER:
      return "ERROR_INSUFFICIENT_BUFFER";
    default:
      return "GetIfTable hr=" + std::to_string(err);
  }
}

// 活动显示器枚举结果：友好名、当前分辨率、是否主屏。
struct MonitorInfo {
  std::string name;
  long long widthPx = 0;
  long long heightPx = 0;
  bool primary = false;
};

// 用 user32 枚举活动显示器；Win32_DesktopMonitor 在新系统常不回填 EDID/分辨率。
// 取不到分辨率的条目宽高记 0，不臆造数值。
std::vector<MonitorInfo> EnumActiveMonitors() {
  std::vector<MonitorInfo> out;
  DWORD devIndex = 0;
  DISPLAY_DEVICE dd{};
  dd.cb = sizeof(dd);
  while (EnumDisplayDevicesW(nullptr, devIndex++, &dd, 0)) {
    if (!(dd.StateFlags & DISPLAY_DEVICE_ACTIVE)) {
      dd = DISPLAY_DEVICE{};
      dd.cb = sizeof(dd);
      continue;
    }
    DISPLAY_DEVICE mon{};
    mon.cb = sizeof(mon);
    std::string friendly;
    if (EnumDisplayDevicesW(dd.DeviceName, 0, &mon, 0)) {
      friendly = WideToUtf8(mon.DeviceString);
    }
    DEVMODEW dm{};
    dm.dmSize = sizeof(dm);
    long long w = 0;
    long long h = 0;
    if (EnumDisplaySettingsW(dd.DeviceName, ENUM_CURRENT_SETTINGS, &dm)) {
      w = dm.dmPelsWidth;
      h = dm.dmPelsHeight;
    }
    out.push_back({friendly.empty() ? WideToUtf8(dd.DeviceString) : friendly, w, h,
                   (dd.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE) != 0});
    dd = DISPLAY_DEVICE{};
    dd.cb = sizeof(dd);
  }
  return out;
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

// 读取本机系统剪贴板文本（CF_UNICODETEXT）；无文本或读取失败返回空映射，不编造内容。
flutter::EncodableMap ReadClipboard() {
  flutter::EncodableMap out;
  if (!OpenClipboard(nullptr)) return out;
  HANDLE h = GetClipboardData(CF_UNICODETEXT);
  if (h != nullptr) {
    LPCWSTR locked = static_cast<LPCWSTR>(GlobalLock(h));
    if (locked != nullptr) {
      FILETIME ft;
      GetSystemTimeAsFileTime(&ft);
      out.emplace("timestamp", static_cast<int64_t>(FileTimeToLongLong(ft)));
      out.emplace("text", WideToUtf8(locked));
      GlobalUnlock(h);
    }
  }
  CloseClipboard();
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



// 从 WMI 实例读取字符串属性；缺失或类型不符返回空串，不编造。
std::string WmiPropString(IWbemClassObject* obj, const wchar_t* prop) {
  VARIANT var;
  VariantInit(&var);
  HRESULT hr = obj->Get(_bstr_t(prop), 0, &var, nullptr, nullptr);
  std::string out;
  if (SUCCEEDED(hr)) {
    if (var.vt == VT_BSTR && var.bstrVal != nullptr) {
      out = WideToUtf8(var.bstrVal);
    } else if (var.vt == VT_I4 || var.vt == VT_UI4) {
      out = std::to_string(var.lVal);
    }
  }
  VariantClear(&var);
  return out;
}

// 从 WMI 实例读取整数属性；缺失或类型不符返回 0。
// 容量 / 速率等大数值可能以 BSTR 或 64 位类型返回，BSTR 必须走 64 位解析，
// 避免超过 int32 范围的字节数 / 速率被 _wtoi 截成 INT_MAX。
long long WmiPropInt(IWbemClassObject* obj, const wchar_t* prop) {
  VARIANT var;
  VariantInit(&var);
  HRESULT hr = obj->Get(_bstr_t(prop), 0, &var, nullptr, nullptr);
  long long out = 0;
  if (SUCCEEDED(hr)) {
    if (var.vt == VT_I4) {
      out = var.lVal;
    } else if (var.vt == VT_UI4) {
      out = var.ulVal;
    } else if (var.vt == VT_I2 || var.vt == VT_UI2) {
      out = var.iVal;
    } else if (var.vt == VT_UI1) {
      out = var.bVal;
    } else if (var.vt == VT_I8) {
      out = var.llVal;
    } else if (var.vt == VT_UI8) {
      out = static_cast<long long>(var.ullVal);
    } else if (var.vt == VT_R8) {
      out = static_cast<long long>(var.dblVal);
    } else if (var.vt == VT_R4) {
      out = static_cast<long long>(var.fltVal);
    } else if (var.vt == VT_BSTR && var.bstrVal != nullptr) {
      out = _wtoi64(var.bstrVal);
    }
  }
  VariantClear(&var);
  return out;
}

// 执行 WQL，逐个回调实例；枚举到的实例在回调内由调用方 Release。
void ForEachWmiInstance(
    IWbemServices* services,
    const wchar_t* wql,
    const std::function<void(IWbemClassObject*)>& visit) {
  IEnumWbemClassObject* enumerator = nullptr;
  HRESULT hr = services->ExecQuery(
      _bstr_t(L"WQL"), _bstr_t(wql), WBEM_FLAG_FORWARD_ONLY, nullptr,
      &enumerator);
  if (FAILED(hr) || enumerator == nullptr) return;

  IWbemClassObject* obj = nullptr;
  ULONG returned = 0;
  while (enumerator->Next(WBEM_INFINITE, 1, &obj, &returned) ==
             WBEM_S_NO_ERROR &&
         returned > 0 && obj != nullptr) {
    visit(obj);
    obj->Release();
    obj = nullptr;
  }
  if (obj != nullptr) obj->Release();
  enumerator->Release();
}

// ACPI 热区温度（°C）。标准 WMI 不区分 CPU/GPU/主板，首条有效读数作为综合温度；
// 部分机型仅暴露主板 / 机箱热区，不保证是 CPU 核心温度。CurrentTemperature 单位
// 为 0.1 开尔文；读不到或越界返回空映射，不估算填充。
flutter::EncodableMap ThermalZoneTemperatures() {
  flutter::EncodableMap out;
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) return out;

  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\wmi"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    locator->Release();
    return out;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                    RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                    EOAC_NONE);

  double cpuTemp = NAN;
  // 首选 MSAcpi_ThermalZoneTemperature。
  ForEachWmiInstance(
      services, L"SELECT * FROM MSAcpi_ThermalZoneTemperature",
      [&](IWbemClassObject* inst) {
        if (!std::isnan(cpuTemp)) return;
        long long kelvin = WmiPropInt(inst, L"CurrentTemperature");
        if (kelvin > 0) {
          double c = kelvin / 10.0 - 273.15;
          if (c > -20.0 && c < 150.0) cpuTemp = c;
        }
      });
  // 备选性能计数器热区 HighPrecisionTemperature。
  if (std::isnan(cpuTemp)) {
    ForEachWmiInstance(
        services,
        L"SELECT * FROM Win32_PerfFormattedData_Counters_ThermalZoneInformation",
        [&](IWbemClassObject* inst) {
          if (!std::isnan(cpuTemp)) return;
          long long kelvin = WmiPropInt(inst, L"HighPrecisionTemperature");
          if (kelvin > 0) {
            double c = kelvin / 10.0 - 273.15;
            if (c > -20.0 && c < 150.0) cpuTemp = c;
          }
        });
  }
  if (!std::isnan(cpuTemp)) {
    out.emplace("cpu.temperature", cpuTemp);
  }

  services->Release();
  locator->Release();
  return out;
}

// 风扇转速（RPM）。标准 WMI Win32_Fan 多数消费机不暴露，常为空；
// CurrentRPM 缺失时回退 DesiredSpeed，均读不到返回空映射。
flutter::EncodableMap FanSpeeds() {
  flutter::EncodableMap out;
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) return out;

  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\cimv2"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    locator->Release();
    return out;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                    RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                    EOAC_NONE);

  std::optional<long long> rpm;
  ForEachWmiInstance(services, L"SELECT * FROM Win32_Fan",
      [&](IWbemClassObject* inst) {
        if (rpm.has_value()) return;
        long long current = WmiPropInt(inst, L"CurrentRPM");
        if (current <= 0) current = WmiPropInt(inst, L"DesiredSpeed");
        if (current > 0) rpm = current;
      });
  if (rpm.has_value()) {
    out.emplace("fan.speed", static_cast<double>(*rpm));
  }

  services->Release();
  locator->Release();
  return out;
}

// CPU 当前运行频率（MHz）。标准 WMI Win32_Processor.CurrentClockSpeed；
// 多处理器取首条有效读数，读不到不上报该键，不估算填充。
flutter::EncodableMap CurrentCpuClock() {
  flutter::EncodableMap out;
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) return out;

  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\cimv2"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    locator->Release();
    return out;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                    RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                    EOAC_NONE);

  std::optional<long long> mhz;
  ForEachWmiInstance(services, L"SELECT * FROM Win32_Processor",
      [&](IWbemClassObject* inst) {
        if (mhz.has_value()) return;
        long long cur = WmiPropInt(inst, L"CurrentClockSpeed");
        if (cur > 0) mhz = cur;
      });
  if (mhz.has_value()) {
    out.emplace("cpu.frequency", static_cast<double>(*mhz));
  }

  services->Release();
  locator->Release();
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

// ---- 指针（鼠标）注入：相对位移模型，经 SetCursorPos + SendInput ----

bool MapMouseButton(const std::string& button, DWORD& down, DWORD& up) {
  if (button == "left") {
    down = MOUSEEVENTF_LEFTDOWN;
    up = MOUSEEVENTF_LEFTUP;
    return true;
  }
  if (button == "right") {
    down = MOUSEEVENTF_RIGHTDOWN;
    up = MOUSEEVENTF_RIGHTUP;
    return true;
  }
  if (button == "middle") {
    down = MOUSEEVENTF_MIDDLEDOWN;
    up = MOUSEEVENTF_MIDDLEUP;
    return true;
  }
  return false;
}

// ---- DPAPI：把敏感字符串加密成 Base64（当前用户作用域） ----

bool DpapiCrypt(const std::string& input, bool protect, std::string* out,
                std::string* error) {
  DATA_BLOB in_blob = {};
  in_blob.pbData = reinterpret_cast<BYTE*>(
      const_cast<char*>(input.data()));
  in_blob.cbData = static_cast<DWORD>(input.size());
  DATA_BLOB out_blob = {};
  const DWORD flags = CRYPTPROTECT_UI_FORBIDDEN;
  const BOOL ok = protect
                      ? CryptProtectData(&in_blob, L"DeviceMesh secret", nullptr,
                                         nullptr, nullptr, flags, &out_blob)
                      : CryptUnprotectData(&in_blob, nullptr, nullptr, nullptr,
                                           nullptr, flags, &out_blob);
  if (!ok) {
    *error = protect ? "DPAPI 加密失败" : "DPAPI 解密失败（可能换了用户或机器）";
    return false;
  }
  // 二进制 → Base64（无换行）
  DWORD chars = 0;
  if (!CryptBinaryToStringA(out_blob.pbData, out_blob.cbData,
                            CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF, nullptr,
                            &chars)) {
    LocalFree(out_blob.pbData);
    *error = "Base64 编码失败";
    return false;
  }
  std::string encoded(chars, '\0');
  if (!CryptBinaryToStringA(out_blob.pbData, out_blob.cbData,
                            CRYPT_STRING_BASE64 | CRYPT_STRING_NOCRLF,
                            encoded.data(), &chars)) {
    LocalFree(out_blob.pbData);
    *error = "Base64 编码失败";
    return false;
  }
  LocalFree(out_blob.pbData);
  encoded.resize(chars);
  while (!encoded.empty() &&
         (encoded.back() == '\n' || encoded.back() == '\r' ||
          encoded.back() == '\0')) {
    encoded.pop_back();
  }
  *out = encoded;
  return true;
}

bool DpapiProtect(const std::string& plain, std::string* out,
                  std::string* error) {
  return DpapiCrypt(plain, /*protect=*/true, out, error);
}

bool DpapiUnprotect(const std::string& encoded, std::string* out,
                    std::string* error) {
  // Base64 → 二进制，再交给 DPAPI 解密。
  DWORD bytes = 0;
  if (!CryptStringToBinaryA(encoded.c_str(), 0, CRYPT_STRING_BASE64, nullptr,
                            &bytes, nullptr, nullptr)) {
    *error = "Base64 解码失败";
    return false;
  }
  std::vector<BYTE> buffer(bytes);
  if (!CryptStringToBinaryA(encoded.c_str(), 0, CRYPT_STRING_BASE64,
                            buffer.data(), &bytes, nullptr, nullptr)) {
    *error = "Base64 解码失败";
    return false;
  }
  std::string binary(reinterpret_cast<char*>(buffer.data()), bytes);
  return DpapiCrypt(binary, /*protect=*/false, out, error);
}

void InjectMouseEvent(DWORD flags, DWORD mouseData) {
  INPUT input{};
  input.type = INPUT_MOUSE;
  input.mi.dx = 0;
  input.mi.dy = 0;
  input.mi.mouseData = mouseData;
  input.mi.dwFlags = flags;
  input.mi.dwExtraInfo = 0;
  SendInput(1, &input, sizeof(INPUT));
}

bool MovePointerBy(int dx, int dy) {
  POINT p;
  if (!GetCursorPos(&p)) return false;
  return SetCursorPos(p.x + dx, p.y + dy) != 0;
}

// 归一化坐标（0–1）落在虚拟屏上：投屏预览里的点按位置直接换算成远端像素点，
// 多屏合一的虚拟桌面下也不会只落在主屏。越界由调用方钳位，这里再钳一次。
bool MovePointerToUnit(double ux, double uy) {
  if (ux < 0.0) ux = 0.0;
  if (ux > 1.0) ux = 1.0;
  if (uy < 0.0) uy = 0.0;
  if (uy > 1.0) uy = 1.0;
  const int vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  if (vw <= 0 || vh <= 0) return false;
  // 落在最后一个像素内，避免 1.0 换算后正好越界到屏幕外。
  const int px = vx + static_cast<int>(ux * (vw - 1));
  const int py = vy + static_cast<int>(uy * (vh - 1));
  return SetCursorPos(px, py) != 0;
}

bool ClickPointer(const std::string& button, bool doubleTap) {
  DWORD down, up;
  if (!MapMouseButton(button, down, up)) return false;
  auto tap = [&] {
    InjectMouseEvent(down, 0);
    InjectMouseEvent(up, 0);
  };
  tap();
  if (doubleTap) {
    // 两次 down/up 之间留一点间隔：同一次输入队列里连发两次，部分驱动 / 目标
    // 窗口会合成一次单击。60ms 落在系统双击判窗（默认 500ms）内，肉眼无感。
    Sleep(60);
    tap();
  }
  return true;
}

bool ScrollPointer(int dx, int dy) {
  bool ok = true;
  if (dy != 0) {
    INPUT input{};
    input.type = INPUT_MOUSE;
    input.mi.mouseData = static_cast<DWORD>(static_cast<short>(dy * WHEEL_DELTA));
    input.mi.dwFlags = MOUSEEVENTF_WHEEL;
    ok = SendInput(1, &input, sizeof(INPUT)) != 0 && ok;
  }
  if (dx != 0) {
    INPUT input{};
    input.type = INPUT_MOUSE;
    input.mi.mouseData = static_cast<DWORD>(static_cast<short>(dx * WHEEL_DELTA));
    input.mi.dwFlags = MOUSEEVENTF_HWHEEL;
    ok = SendInput(1, &input, sizeof(INPUT)) != 0 && ok;
  }
  return ok;
}

bool DragPointer(const std::string& button, const std::string& phase,
                 int dx, int dy) {
  DWORD down, up;
  if (!MapMouseButton(button, down, up)) return false;
  if (phase == "start") {
    InjectMouseEvent(down, 0);
    return true;
  }
  if (phase == "move") {
    return MovePointerBy(dx, dy);
  }
  if (phase == "end") {
    InjectMouseEvent(up, 0);
    return true;
  }
  return false;
}

// ---- 键盘（全局快捷键）注入：SendInput 模拟修饰键 + 主键 ----

// 键名 → 虚拟键码；未识别返回 false。键名大小写不敏感。
bool MapKeyToVk(const std::string& key, WORD& vk) {
  if (key.empty()) return false;
  std::string k;
  k.reserve(key.size());
  for (char c : key) k.push_back(c >= 'A' && c <= 'Z' ? char(c - 'A' + 'a') : c);

  if (k.size() == 1) {
    const char c = k[0];
    if (c >= 'a' && c <= 'z') {
      vk = static_cast<WORD>(c - 'a' + 'A');
      return true;
    }
  }
  if (k == "tab") {
    vk = VK_TAB;
  } else if (k == "enter" || k == "return") {
    vk = VK_RETURN;
  } else if (k == "esc" || k == "escape") {
    vk = VK_ESCAPE;
  } else if (k == "space") {
    vk = VK_SPACE;
  } else if (k == "backspace" || k == "back") {
    vk = VK_BACK;
  } else if (k == "delete" || k == "del") {
    vk = VK_DELETE;
  } else if (k == "home") {
    vk = VK_HOME;
  } else if (k == "end") {
    vk = VK_END;
  } else if (k == "pageup" || k == "pgup") {
    vk = VK_PRIOR;
  } else if (k == "pagedown" || k == "pgdn") {
    vk = VK_NEXT;
  } else if (k == "up") {
    vk = VK_UP;
  } else if (k == "down") {
    vk = VK_DOWN;
  } else if (k == "left") {
    vk = VK_LEFT;
  } else if (k == "right") {
    vk = VK_RIGHT;
  } else if (k.size() == 2 && k[0] == 'f' && k[1] >= '1' && k[1] <= '9') {
    vk = static_cast<WORD>(VK_F1 + (k[1] - '1'));
  } else if (k == "f10" || k == "f11" || k == "f12") {
    const int n = k[1] - '0';
    vk = static_cast<WORD>(VK_F1 + n - 1);
  } else {
    return false;
  }
  return true;
}

// 按下 / 抬起一个虚拟键。
void KeyEvent(WORD vk, bool down) {
  INPUT input{};
  input.type = INPUT_KEYBOARD;
  input.ki.wVk = vk;
  input.ki.wScan = 0;
  input.ki.dwFlags = down ? 0 : KEYEVENTF_KEYUP;
  input.ki.time = 0;
  input.ki.dwExtraInfo = 0;
  SendInput(1, &input, sizeof(INPUT));
}

// 向当前前台窗口注入一段 Unicode 文本（SendInput KEYEVENTF_UNICODE）。
// UTF-8 先转 UTF-16；非 BMP 字符按代理对两个码元依次注入。文本为空 / 转换失败
// 返回 false 并写入说明；注入被 UIPI / 前台窗口拦截同样回执失败，不假成功。
bool SendUnicodeText(const std::string& utf8, std::string& message) {
  if (utf8.empty()) {
    message = "待输入文本为空";
    return false;
  }
  const int wlen = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (wlen <= 1) {
    message = "文本编码转换失败";
    return false;
  }
  std::wstring wide(static_cast<size_t>(wlen - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, wide.data(), wlen);

  std::vector<INPUT> inputs;
  inputs.reserve(wide.size() * 2);
  for (const wchar_t ch : wide) {
    INPUT down{};
    down.type = INPUT_KEYBOARD;
    down.ki.wVk = 0;
    down.ki.wScan = static_cast<WORD>(ch);
    down.ki.dwFlags = KEYEVENTF_UNICODE;
    inputs.push_back(down);

    INPUT up{};
    up.type = INPUT_KEYBOARD;
    up.ki.wVk = 0;
    up.ki.wScan = static_cast<WORD>(ch);
    up.ki.dwFlags = KEYEVENTF_UNICODE | KEYEVENTF_KEYUP;
    inputs.push_back(up);
  }
  const UINT sent =
      SendInput(static_cast<UINT>(inputs.size()), inputs.data(), sizeof(INPUT));
  if (sent != inputs.size()) {
    message = "文本注入被系统拦截（UIPI / 前台窗口）";
    return false;
  }
  return true;
}

// 发送组合快捷键：先按修饰键 → 按主键 → 抬主键 → 逆序抬修饰键。
bool SendShortcut(bool ctrl, bool alt, bool shift, bool meta,
                  const std::string& key, std::string& message) {
  WORD vk;
  if (!MapKeyToVk(key, vk)) {
    message = "未识别的按键：" + key;
    return false;
  }
  std::vector<WORD> mods;
  if (ctrl) mods.push_back(static_cast<WORD>(VK_CONTROL));
  if (alt) mods.push_back(static_cast<WORD>(VK_MENU));
  if (shift) mods.push_back(static_cast<WORD>(VK_SHIFT));
  if (meta) mods.push_back(static_cast<WORD>(VK_LWIN));

  for (WORD m : mods) KeyEvent(m, true);
  KeyEvent(vk, true);
  KeyEvent(vk, false);
  for (auto it = mods.rbegin(); it != mods.rend(); ++it) KeyEvent(*it, false);
  return true;
}

// 系统音量变化回调：用户在混音器 / 音量键里改音量时 Core Audio 直接回调。
// 只把变化交给持有者处理，不在这里读设备（回调线程里少做事）。
class VolumeCallbackSink : public IAudioEndpointVolumeCallback {
 public:
  explicit VolumeCallbackSink(std::function<void(double)> on_change)
      : on_change_(std::move(on_change)) {}

  IFACEMETHODIMP OnNotify(PAUDIO_VOLUME_NOTIFICATION_DATA data) override {
    if (data != nullptr && on_change_) on_change_(data->fMasterVolume);
    return S_OK;
  }

  IFACEMETHODIMP QueryInterface(REFIID riid, void** ppv) override {
    if (ppv == nullptr) return E_POINTER;
    if (riid == __uuidof(IAudioEndpointVolumeCallback) || riid == IID_IUnknown) {
      *ppv = static_cast<IAudioEndpointVolumeCallback*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  IFACEMETHODIMP_(ULONG) AddRef() override { return ++refs_; }

  IFACEMETHODIMP_(ULONG) Release() override {
    const ULONG refs = --refs_;
    if (refs == 0) delete this;
    return refs;
  }

 private:
  std::function<void(double)> on_change_;
  std::atomic<ULONG> refs_{1};
};

// 主音量调节：经 Core Audio 端点音量设主音量标量（0..1）。
// 主线程已初始化 STA COM，此处不再 CoInitialize/CoUninitialize。
bool SetMasterVolume(double scalar, std::string& message) {
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "音频枚举器不可用";
    return false;
  }

  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  if (FAILED(hr)) {
    if (device != nullptr) device->Release();
    enumerator->Release();
    message = "未找到默认播放设备";
    return false;
  }

  IAudioEndpointVolume* endpoint_volume = nullptr;
  hr = device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&endpoint_volume));
  device->Release();
  if (FAILED(hr)) {
    enumerator->Release();
    message = "端点音量接口不可用";
    return false;
  }

  hr = endpoint_volume->SetMasterVolumeLevelScalar(
      static_cast<float>(scalar), nullptr);
  endpoint_volume->Release();
  enumerator->Release();
  if (FAILED(hr)) {
    message = "设置主音量失败";
    return false;
  }
  return true;
}

// 默认渲染端点静音开关（不动音量值）。用于「本机声音借给对端」时静音本机：
// 只翻转端点静音位，复原时音量仍是推流前的数值。
bool SetMasterMute(bool mute, std::string& message) {
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "音频枚举器不可用";
    return false;
  }

  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  if (FAILED(hr)) {
    if (device != nullptr) device->Release();
    enumerator->Release();
    message = "未找到默认播放设备";
    return false;
  }

  IAudioEndpointVolume* endpoint_volume = nullptr;
  hr = device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&endpoint_volume));
  device->Release();
  if (FAILED(hr)) {
    enumerator->Release();
    message = "端点音量接口不可用";
    return false;
  }

  hr = endpoint_volume->SetMute(mute ? TRUE : FALSE, nullptr);
  endpoint_volume->Release();
  enumerator->Release();
  if (FAILED(hr)) {
    message = "设置端点静音失败";
    return false;
  }
  return true;
}

// 默认端点是否存在（capture=true 查录音端点，否则查渲染端点）。
// 用于外设会话起手闸门：端点不存在就当场回执失败，而不是等第一帧才静默无声。
bool HasDefaultAudioEndpoint(bool capture, std::string& message) {
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "音频枚举器不可用";
    return false;
  }
  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(capture ? eCapture : eRender, eConsole,
                                           &device);
  enumerator->Release();
  if (device != nullptr) device->Release();
  if (FAILED(hr)) {
    message = capture ? "无默认录音端点（未接麦克风）" : "无默认播放端点";
    return false;
  }
  return true;
}

// 内置面板亮度：经 root\wmi 的 WmiMonitorBrightnessMethods 遍历所有监视器实例设亮度（0..100）。
// 笔记本内置面板走此路径；外接显示器通常不暴露该 WMI 接口，由下方 DDC/CI 兜底。
bool SetBrightnessWmi(int percent, std::string& message) {
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) {
    message = "WMI 定位器不可用";
    return false;
  }

  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\wmi"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    locator->Release();
    message = "WMI root\\wmi 连接失败";
    return false;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                     RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                     EOAC_NONE);

  IEnumWbemClassObject* enumerator = nullptr;
  hr = services->ExecQuery(
      _bstr_t(L"WQL"), _bstr_t(L"SELECT * FROM WmiMonitorBrightnessMethods"),
      WBEM_FLAG_FORWARD_ONLY, nullptr, &enumerator);
  if (FAILED(hr)) {
    services->Release();
    locator->Release();
    message = "亮度 WMI 查询失败";
    return false;
  }

  bool applied = false;
  std::string lastError = "本机显示器不支持软件亮度调节";
  IWbemClassObject* methods = nullptr;
  ULONG returned = 0;
  while (enumerator->Next(WBEM_INFINITE, 1, &methods, &returned) ==
             WBEM_S_NO_ERROR &&
         returned > 0 && methods != nullptr) {
    VARIANT rel_path;
    VariantInit(&rel_path);
    methods->Get(_bstr_t(L"__RELPATH"), 0, &rel_path, nullptr, nullptr);
    _bstr_t rel_path_str(rel_path.bstrVal != nullptr ? rel_path.bstrVal : L"");
    VariantClear(&rel_path);

    IWbemClassObject* in_params = nullptr;
    methods->GetMethod(_bstr_t(L"WmiSetBrightness"), 0, &in_params, nullptr);
    if (in_params != nullptr) {
      VARIANT var_timeout;
      VariantInit(&var_timeout);
      var_timeout.vt = VT_I4;
      var_timeout.lVal = 1;
      in_params->Put(_bstr_t(L"Timeout"), 0, &var_timeout, 0);

      VARIANT var_brightness;
      VariantInit(&var_brightness);
      var_brightness.vt = VT_UI1;
      var_brightness.bVal = static_cast<unsigned char>(percent);
      in_params->Put(_bstr_t(L"Brightness"), 0, &var_brightness, 0);

      IWbemClassObject* out_params = nullptr;
      hr = services->ExecMethod(rel_path_str, _bstr_t(L"WmiSetBrightness"), 0,
                                nullptr, in_params, &out_params, nullptr);
      VariantClear(&var_timeout);
      VariantClear(&var_brightness);
      in_params->Release();
      if (out_params != nullptr) out_params->Release();
      if (SUCCEEDED(hr)) {
        applied = true;
      } else {
        lastError = "设置屏幕亮度失败";
      }
    }
    methods->Release();
    methods = nullptr;
  }
  enumerator->Release();
  services->Release();
  locator->Release();

  if (applied) return true;
  message = lastError;
  return false;
}

// DDC/CI（VESA MCCS over I2C）兜底：外接便携屏 / 扩展屏经物理显示器句柄写亮度 VCP 0x10。
struct DdcBrightnessCtx {
  int percent;
  bool applied = false;
  bool touchedMonitor = false;
};

BOOL CALLBACK DdcMonitorProc(HMONITOR hMonitor, HDC /*hdc*/, LPRECT /*rect*/,
                             LPARAM dwData) {
  auto* ctx = reinterpret_cast<DdcBrightnessCtx*>(dwData);
  DWORD count = 0;
  if (!GetNumberOfPhysicalMonitorsFromHMONITOR(hMonitor, &count) || count == 0) {
    return TRUE;
  }
  std::vector<PHYSICAL_MONITOR> monitors(count);
  if (!GetPhysicalMonitorsFromHMONITOR(hMonitor, count, monitors.data())) {
    return TRUE;
  }
  ctx->touchedMonitor = true;
  for (DWORD i = 0; i < count; ++i) {
    if (SetVCPFeature(monitors[i].hPhysicalMonitor, 0x10,
                      static_cast<DWORD>(ctx->percent))) {
      ctx->applied = true;
    }
  }
  DestroyPhysicalMonitors(count, monitors.data());
  return TRUE;
}

bool SetBrightnessDdcCi(int percent, std::string& message) {
  DdcBrightnessCtx ctx;
  ctx.percent = percent;
  EnumDisplayMonitors(nullptr, nullptr, DdcMonitorProc,
                       reinterpret_cast<LPARAM>(&ctx));
  if (ctx.applied) return true;
  message = ctx.touchedMonitor
                ? "外接屏 DDC/CI 未开启或不响应亮度指令"
                : "未枚举到可控制的物理显示器";
  return false;
}

// 第三条兜底：显卡伽马查找表（软件压暗 / 提亮）。
// 只有 WMI 内置面板与外接屏 DDC/CI 都失败时才走这条路——它不是真实背光，
// 对比度会跟着压，所以不能抢在前面。反过来，一旦前两条恢复可用，必须把
// 伽马表写回原始值，否则会出现「DDC 调亮了但画面还是暗的」。
std::atomic<int> g_gamma_percent{-1};
std::mutex g_gamma_mutex;
std::array<uint16_t, mesh_gamma::kGammaTotalEntries> g_gamma_base{};
bool g_gamma_base_ready = false;

// 取一次当前显示器的原始 ramp 作为基准（失败则用恒等表，仍可压暗）。
void EnsureGammaBaseLocked() {
  if (g_gamma_base_ready) return;
  mesh_gamma::FillIdentityGammaRamp(g_gamma_base.data());
  HDC dc = CreateDCW(L"DISPLAY", nullptr, nullptr, nullptr);
  if (dc != nullptr) {
    GetDeviceGammaRamp(dc, static_cast<LPVOID>(g_gamma_base.data()));
    DeleteDC(dc);
  }
  g_gamma_base_ready = true;
}

// 把伽马表恢复成基准值（前两条路径接管亮度时调用）；失败不报错，回退无害。
void ResetGammaCompensation() {
  if (g_gamma_percent.exchange(-1) < 0) return;
  std::lock_guard<std::mutex> lock(g_gamma_mutex);
  EnsureGammaBaseLocked();
  HDC dc = CreateDCW(L"DISPLAY", nullptr, nullptr, nullptr);
  if (dc == nullptr) return;
  SetDeviceGammaRamp(dc, static_cast<LPVOID>(g_gamma_base.data()));
  DeleteDC(dc);
}

bool SetBrightnessGamma(int percent, std::string& message) {
  std::lock_guard<std::mutex> lock(g_gamma_mutex);
  EnsureGammaBaseLocked();
  std::array<uint16_t, mesh_gamma::kGammaTotalEntries> scaled{};
  mesh_gamma::ScaleGammaRamp(g_gamma_base.data(), scaled.data(),
                             mesh_gamma::FactorFromPercent(percent));
  HDC dc = CreateDCW(L"DISPLAY", nullptr, nullptr, nullptr);
  if (dc == nullptr) {
    message = "取显示器设备上下文失败";
    return false;
  }
  const BOOL applied = SetDeviceGammaRamp(dc, static_cast<LPVOID>(scaled.data()));
  DeleteDC(dc);
  if (!applied) {
    message = "显卡驱动拒绝写入伽马表（全屏独占 / 部分驱动不支持）";
    return false;
  }
  g_gamma_percent.store(percent);
  return true;
}

// 屏幕亮度：内置面板 WMI → 外接屏 DDC/CI → 显卡伽马表（前两条都不通时）。
// 每条失败原因都保留下来，三条全败时如实回报，而不是给一句「设置失败」。
bool SetScreenBrightness(int percent, std::string& message) {
  if (SetBrightnessWmi(percent, message)) {
    ResetGammaCompensation();
    return true;
  }
  const std::string wmi_message = message;
  if (SetBrightnessDdcCi(percent, message)) {
    ResetGammaCompensation();
    return true;
  }
  const std::string ddc_message = message;
  if (SetBrightnessGamma(percent, message)) {
    message = "背光接口不可用，已改显卡伽马表压到 " + std::to_string(percent) + "%";
    return true;
  }
  message = "内置面板 WMI：" + wmi_message + "；外接屏 DDC/CI：" + ddc_message +
            "；伽马表：" + message;
  return false;
}

// 当前主音量（0-1）：经默认渲染端点回读；端点不可用或读取失败返回 nullopt。
std::optional<double> GetMasterVolumeScalar() {
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) return std::nullopt;

  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  if (FAILED(hr)) {
    if (device != nullptr) device->Release();
    enumerator->Release();
    return std::nullopt;
  }

  IAudioEndpointVolume* endpoint_volume = nullptr;
  hr = device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&endpoint_volume));
  device->Release();
  if (FAILED(hr)) {
    enumerator->Release();
    return std::nullopt;
  }

  float scalar = 0.0f;
  hr = endpoint_volume->GetMasterVolumeLevelScalar(&scalar);
  endpoint_volume->Release();
  enumerator->Release();
  if (FAILED(hr)) return std::nullopt;
  if (scalar < 0.0f) scalar = 0.0f;
  if (scalar > 1.0f) scalar = 1.0f;
  return static_cast<double>(scalar);
}

// 渲染端点清单：设备 ID、友好名、是否系统默认。
// 让用户能把「对端的声音」钉到指定音响（蓝牙音箱 / HDMI 副屏喇叭），
// 而不是只能落在系统默认端点。取不到属性时名称回落为端点 ID，不编造。
struct RenderEndpointInfo {
  std::string id;
  std::string name;
  bool is_default = false;
};

std::string FriendlyNameOf(IMMDevice* device) {
  IPropertyStore* store = nullptr;
  std::string name;
  if (SUCCEEDED(device->OpenPropertyStore(STGM_READ, &store)) &&
      store != nullptr) {
    PROPVARIANT prop;
    PropVariantInit(&prop);
    if (SUCCEEDED(store->GetValue(PKEY_Device_FriendlyName, &prop)) &&
        prop.vt == VT_LPWSTR) {
      name = WideToUtf8(prop.pwszVal);
    }
    PropVariantClear(&prop);
    store->Release();
  }
  return name;
}

std::vector<RenderEndpointInfo> ListRenderEndpoints(std::string& message) {
  std::vector<RenderEndpointInfo> out;
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "枚举音频端点失败（COM 不可用）";
    return out;
  }

  // 先记默认端点 ID，列表里标给用户看。
  std::string default_id;
  IMMDevice* default_device = nullptr;
  if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eRender, eConsole,
                                                    &default_device)) &&
      default_device != nullptr) {
    LPWSTR wide_id = nullptr;
    if (SUCCEEDED(default_device->GetId(&wide_id)) && wide_id != nullptr) {
      default_id = WideToUtf8(wide_id);
      CoTaskMemFree(wide_id);
    }
    default_device->Release();
  }

  IMMDeviceCollection* collection = nullptr;
  hr = enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &collection);
  if (FAILED(hr) || collection == nullptr) {
    enumerator->Release();
    message = "枚举渲染端点失败";
    return out;
  }

  UINT count = 0;
  collection->GetCount(&count);
  for (UINT i = 0; i < count; ++i) {
    IMMDevice* device = nullptr;
    if (FAILED(collection->Item(i, &device)) || device == nullptr) continue;
    RenderEndpointInfo info;
    LPWSTR wide_id = nullptr;
    if (SUCCEEDED(device->GetId(&wide_id)) && wide_id != nullptr) {
      info.id = WideToUtf8(wide_id);
      CoTaskMemFree(wide_id);
    }
    info.name = FriendlyNameOf(device);
    if (info.name.empty()) info.name = info.id;
    info.is_default = !info.id.empty() && info.id == default_id;
    if (!info.id.empty()) out.push_back(info);
    device->Release();
  }

  collection->Release();
  enumerator->Release();
  if (out.empty()) message = "系统当前没有可用的渲染端点";
  return out;
}

// 音频端点探测结果：是否可打开、混音格式、失败备注。
struct AudioEndpointProbe {
  bool available = false;
  std::string format;
  std::string message;
};

// 探测默认录音 / 渲染端点能否被 WASAPI 打开：枚举默认端点 → 激活 IAudioClient
// → 取混音格式。读不到端点或激活失败如实记 message，不伪造可用。
AudioEndpointProbe ProbeAudioEndpoint(EDataFlow flow) {
  AudioEndpointProbe out;
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    out.message = "COM 枚举不可用";
    return out;
  }

  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(flow, eConsole, &device);
  if (FAILED(hr)) {
    if (device != nullptr) device->Release();
    enumerator->Release();
    out.message = "无默认音频端点";
    return out;
  }

  IAudioClient* client = nullptr;
  hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&client));
  if (FAILED(hr)) {
    device->Release();
    enumerator->Release();
    out.message = "IAudioClient 激活失败";
    return out;
  }

  WAVEFORMATEX* fmt = nullptr;
  if (SUCCEEDED(client->GetMixFormat(&fmt))) {
    out.format = std::to_string(fmt->nSamplesPerSec) + "Hz/" +
                 std::to_string(fmt->nChannels) + "ch/" +
                 std::to_string(fmt->wBitsPerSample) + "bit";
    CoTaskMemFree(fmt);
  }
  client->Release();
  device->Release();
  enumerator->Release();
  out.available = true;
  return out;
}

// 内置面板亮度读数（0-100）：root\wmi WmiMonitorBrightnessInstances 首条
// CurrentBrightness；监视器不暴露 WMI 亮度接口时返回 nullopt，不估算填充。
std::optional<int> GetWmiBrightnessPercent() {
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) return std::nullopt;

  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\wmi"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    locator->Release();
    return std::nullopt;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                    RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                    EOAC_NONE);

  std::optional<int> result;
  ForEachWmiInstance(
      services, L"SELECT * FROM WmiMonitorBrightnessInstances",
      [&](IWbemClassObject* inst) {
        if (result.has_value()) return;
        long long val = WmiPropInt(inst, L"CurrentBrightness");
        if (val >= 0 && val <= 100) result = static_cast<int>(val);
      });

  services->Release();
  locator->Release();
  return result;
}

// DDC/CI 读亮度结果：主屏读数优先，其次任意一块读到的屏。
struct DdcReadCtx {
  int primary = -1;
  int any = -1;
};

// 读单块物理显示器的亮度 VCP 0x10（MCCS），按 max 归一化到 0-100。
BOOL CALLBACK DdcReadMonitorProc(HMONITOR h_monitor, HDC /*hdc*/,
                                 LPRECT /*rect*/, LPARAM data) {
  auto* ctx = reinterpret_cast<DdcReadCtx*>(data);
  DWORD count = 0;
  if (!GetNumberOfPhysicalMonitorsFromHMONITOR(h_monitor, &count) || count == 0) {
    return TRUE;
  }
  std::vector<PHYSICAL_MONITOR> monitors(count);
  if (!GetPhysicalMonitorsFromHMONITOR(h_monitor, count, monitors.data())) {
    return TRUE;
  }
  MONITORINFO info{};
  info.cbSize = sizeof(MONITORINFO);
  const bool is_primary = GetMonitorInfoW(h_monitor, &info) &&
                          (info.dwFlags & MONITORINFOF_PRIMARY) != 0;
  for (DWORD i = 0; i < count; ++i) {
    DWORD current = 0;
    DWORD max_value = 0;
    if (!GetVCPFeatureAndVCPFeatureReply(monitors[i].hPhysicalMonitor, 0x10,
                                         nullptr, &current, &max_value)) {
      continue;
    }
    if (max_value == 0) continue;
    long long percent =
        static_cast<long long>(current) * 100 / static_cast<long long>(max_value);
    if (percent < 0) percent = 0;
    if (percent > 100) percent = 100;
    if (ctx->any < 0) ctx->any = static_cast<int>(percent);
    if (is_primary) ctx->primary = static_cast<int>(percent);
  }
  DestroyPhysicalMonitors(count, monitors.data());
  return TRUE;
}

// 外接屏亮度读数：DDC/CI 是台式机 / 显示器不经 Windows 面板控制的唯一可读路径。
std::optional<int> ReadBrightnessDdcCi() {
  DdcReadCtx ctx;
  EnumDisplayMonitors(nullptr, nullptr, DdcReadMonitorProc,
                     reinterpret_cast<LPARAM>(&ctx));
  if (ctx.primary >= 0) return ctx.primary;
  if (ctx.any >= 0) return ctx.any;
  return std::nullopt;
}

// 当前屏幕亮度（0-100）：内置面板走 WMI；WMI 不可读时退回 DDC/CI。
// DDC/CI 单次读经 I2C，部分显示器要数百毫秒，5 秒内复用上次读数，
// 避免拖慢遥测循环；读数本身仍来自真实硬件，不做估算。
std::optional<int> GetCurrentBrightnessPercent() {
  if (auto wmi = GetWmiBrightnessPercent()) return wmi;
  static std::optional<int> cached_ddc;
  static ULONGLONG cached_at = 0;
  const ULONGLONG now = GetTickCount64();
  if (cached_ddc.has_value() && now - cached_at < 5000) return cached_ddc;
  cached_ddc = ReadBrightnessDdcCi();
  cached_at = now;
  if (cached_ddc.has_value()) return cached_ddc;
  // 两条硬件路径都读不到时，回读自己写过的伽马表亮度（不是估算，是实设值）。
  const int gamma_level = g_gamma_percent.load();
  if (gamma_level >= 0) return gamma_level;
  return std::nullopt;
}

// 单条诊断探测结果；value 为空时不带该字段，message 记录失败原因 / 备注。
flutter::EncodableMap ProbeEntry(const std::string& key,
                                const std::string& interfaceName,
                                const std::string& method,
                                const std::string& status,
                                const flutter::EncodableValue& value,
                                const std::string& message) {
  flutter::EncodableMap e;
  e.emplace("key", flutter::EncodableValue(key));
  e.emplace("interface", flutter::EncodableValue(interfaceName));
  e.emplace("method", flutter::EncodableValue(method));
  e.emplace("status", flutter::EncodableValue(status));
  if (!value.IsNull()) e.emplace("value", value);
  if (!message.empty()) e.emplace("message", flutter::EncodableValue(message));
  return e;
}

// 诊断暗门：枚举本机计划读取的原生接口，逐个试跑一次，记录
// 接口 / 方法 / 状态（ok / empty / error）/ 取值 / 备注，随诊断日志导出回传。
// 云端无法替代真机验证；读不到的项如实记 empty / error，不伪造读数。
// 双向转换参数快照：起点是「端点混音格式」，终点是「会话协商规格」（采集）
// 或反之（回放）。诊断探测直接读它，下线日志据此判断转换是否真的生效——
// 只写「应该有转换」是不够的，得能看见具体数字。
struct ConvertSnapshot {
  int src_rate = 0;
  int src_channels = 0;
  int dst_rate = 0;
  int dst_channels = 0;
  bool src_float = false;
  bool dst_float = false;
  bool valid = false;
};

struct ConvertInfo {
  std::mutex mutex;
  ConvertSnapshot capture;
  ConvertSnapshot render;
};

ConvertInfo g_convert_info;

// 推流期间是否已静音本机输出（loopback 采集时置位，停止采集时复原）。
// 放全局是因为诊断探测表是自由函数、读不到成员；只用一个原子布尔。
std::atomic<bool> g_self_output_muted{false};

// 软件回声消除的运行快照：诊断探针是自由函数（拿不到 handler 成员），
// 这里放一份受锁保护的只读副本，由采集路径写入、诊断路径读取。
struct AecProbeSnapshot {
  bool enabled = true;
  bool processed = false;
  float erle_db = 0.0f;
  int delay_ms = 30;
  std::string reason;
};

std::mutex g_aec_probe_mutex;
AecProbeSnapshot g_aec_probe;

void UpdateAecProbe(bool enabled, bool processed, float erle_db, int delay_ms,
                    const std::string& reason) {
  std::lock_guard<std::mutex> lock(g_aec_probe_mutex);
  g_aec_probe.enabled = enabled;
  g_aec_probe.processed = processed;
  g_aec_probe.erle_db = erle_db;
  g_aec_probe.delay_ms = delay_ms;
  g_aec_probe.reason = reason;
}

AecProbeSnapshot ReadAecProbe() {
  std::lock_guard<std::mutex> lock(g_aec_probe_mutex);
  return g_aec_probe;
}

// 回放侧观测：渲染线程是否在跑、最近一次抽取后环形缓冲里还剩多少字节、
// 累计「抽空到补静音」的次数。欠载次数是判断断续来源最直接的证据。
std::atomic<bool> g_render_started{false};
std::atomic<long long> g_render_buffered{0};
std::atomic<long long> g_render_underruns{0};

void RecordConvert(bool capture, int src_rate, int src_channels, int dst_rate,
                   int dst_channels, bool src_float, bool dst_float) {
  ConvertSnapshot snapshot;
  snapshot.src_rate = src_rate;
  snapshot.src_channels = src_channels;
  snapshot.dst_rate = dst_rate;
  snapshot.dst_channels = dst_channels;
  snapshot.src_float = src_float;
  snapshot.dst_float = dst_float;
  snapshot.valid = true;
  std::lock_guard<std::mutex> lock(g_convert_info.mutex);
  if (capture) {
    g_convert_info.capture = snapshot;
  } else {
    g_convert_info.render = snapshot;
  }
}

void ClearConvert(bool capture) {
  std::lock_guard<std::mutex> lock(g_convert_info.mutex);
  if (capture) {
    g_convert_info.capture = ConvertSnapshot{};
  } else {
    g_convert_info.render = ConvertSnapshot{};
  }
}

ConvertSnapshot ReadConvert(bool capture) {
  std::lock_guard<std::mutex> lock(g_convert_info.mutex);
  return capture ? g_convert_info.capture : g_convert_info.render;
}

// 把快照拼成可读串，例如「48000Hz/2ch float32 → 44100Hz/1ch PCM16」。
std::string DescribeConvert(const ConvertSnapshot& snapshot) {
  if (!snapshot.valid) return {};
  return std::to_string(snapshot.src_rate) + "Hz/" +
         std::to_string(snapshot.src_channels) + "ch " +
         (snapshot.src_float ? "float32" : "PCM16") + " → " +
         std::to_string(snapshot.dst_rate) + "Hz/" +
         std::to_string(snapshot.dst_channels) + "ch " +
         (snapshot.dst_float ? "float32" : "PCM16");
}

flutter::EncodableList BuildDiagnosticProbes(mesh_gpu::GpuTelemetry* gpu,
                                            bool clipboardWatching) {
  flutter::EncodableList probes;

  // —— 不经 WMI 的原生 API ——
  SYSTEM_INFO sys_info{};
  GetSystemInfo(&sys_info);
  probes.push_back(ProbeEntry("system.arch", "GetSystemInfo", "wProcessorArchitecture",
      "ok", static_cast<int64_t>(sys_info.wProcessorArchitecture), ""));

  // DPAPI 自检：加密一个探针串，能过就说明原生加密后端可用（设置里的
  // 中继令牌、设备 ID 就走这条路落盘）。
  {
    std::string sealed;
    std::string plain;
    std::string error;
    if (DpapiProtect("devicemesh-probe", &sealed, &error) &&
        DpapiUnprotect(sealed, &plain, &error) &&
        plain == "devicemesh-probe") {
      probes.push_back(ProbeEntry("secret.dpapi", "CryptProtectData",
          "当前用户作用域", "ok", "roundtrip", ""));
    } else {
      probes.push_back(ProbeEntry("secret.dpapi", "CryptProtectData",
          "当前用户作用域", "error", 0,
          error.empty() ? "往返校验失败" : error));
    }
  }

  auto mem = MemoryStatus();
  if (mem.count("memory.total")) {
    probes.push_back(ProbeEntry("memory.total", "GlobalMemoryStatusEx", "ullTotalPhys",
        "ok", mem["memory.total"], ""));
  } else {
    probes.push_back(ProbeEntry("memory.total", "GlobalMemoryStatusEx", "ullTotalPhys",
        "error", flutter::EncodableValue(), "GlobalMemoryStatusEx 失败"));
  }

  if (auto vol = GetMasterVolumeScalar()) {
    probes.push_back(ProbeEntry("audio.volume", "IMMDeviceEnumerator",
        "GetMasterVolumeLevelScalar", "ok", static_cast<double>(*vol * 100.0), ""));
  } else {
    probes.push_back(ProbeEntry("audio.volume", "IMMDeviceEnumerator",
        "GetMasterVolumeLevelScalar", "error", flutter::EncodableValue(),
        "默认渲染端点不可用"));
  }

  // 剪贴板：能不能读到文本，是「剪贴板同步」真正可用的前提。
  {
    auto clip = ReadClipboard();
    auto it = clip.find(flutter::EncodableValue("text"));
    const auto* text = it == clip.end()
                           ? nullptr
                           : std::get_if<std::string>(&it->second);
    if (text != nullptr && !text->empty()) {
      probes.push_back(ProbeEntry("clipboard.text",
          "OpenClipboard/GetClipboardData(CF_UNICODETEXT)", "读文本", "ok",
          static_cast<int64_t>(text->size()), ""));
    } else {
      probes.push_back(ProbeEntry("clipboard.text",
          "OpenClipboard/GetClipboardData(CF_UNICODETEXT)", "读文本", "empty",
          flutter::EncodableValue(), "当前剪贴板没有文本"));
    }
    probes.push_back(ProbeEntry("clipboard.watch", "GetClipboardSequenceNumber",
        "监听线程", clipboardWatching ? "ok" : "empty",
        flutter::EncodableValue(), clipboardWatching ? ""
                                                     : "监听未启动（同步开关关闭）"));
  }

  // 录音端点（麦克风）：默认 eCapture 端点能否被 WASAPI 打开，并记录混音格式。
  {
    auto cap = ProbeAudioEndpoint(eCapture);
    probes.push_back(ProbeEntry("audio.capture", "IMMDeviceEnumerator",
        "GetDefaultAudioEndpoint(eCapture)/IAudioClient",
        cap.available ? "ok" : "error",
        cap.available ? flutter::EncodableValue(cap.format)
                       : flutter::EncodableValue(),
        cap.message));
  }
  // 渲染端点（喇叭 / 外置音响）：默认 eRender 端点能否被 WASAPI 打开，并记录混音格式。
  {
    auto ren = ProbeAudioEndpoint(eRender);
    probes.push_back(ProbeEntry("audio.render", "IMMDeviceEnumerator",
        "GetDefaultAudioEndpoint(eRender)/IAudioClient",
        ren.available ? "ok" : "error",
        ren.available ? flutter::EncodableValue(ren.format)
                       : flutter::EncodableValue(),
        ren.message));
  }

  // 亮度读数是「WMI 内置面板 + DDC/CI 外接屏」两条路径，分开记录，
  // 便于按诊断日志判断这台机器到底卡在哪一条。
  if (auto wmi = GetWmiBrightnessPercent()) {
    probes.push_back(ProbeEntry("display.brightness", "WMI root\\wmi",
        "WmiMonitorBrightnessInstances.CurrentBrightness", "ok",
        static_cast<int64_t>(*wmi), ""));
  } else {
    probes.push_back(ProbeEntry("display.brightness", "WMI root\\wmi",
        "WmiMonitorBrightnessInstances.CurrentBrightness", "empty",
        flutter::EncodableValue(), "监视器未暴露 WMI 亮度接口"));
  }
  if (auto ddc = ReadBrightnessDdcCi()) {
    probes.push_back(ProbeEntry("display.brightness.ddc", "DDC/CI",
        "GetVCPFeatureAndVCPFeatureReply(0x10)", "ok",
        static_cast<int64_t>(*ddc), ""));
  } else {
    probes.push_back(ProbeEntry("display.brightness.ddc", "DDC/CI",
        "GetVCPFeatureAndVCPFeatureReply(0x10)", "empty",
        flutter::EncodableValue(),
        "外接屏未响应亮度 VCP 0x10（显示器 DDC/CI 未开启或不支持）"));
  }

  // 第三条亮度路径：显卡伽马表。WMI / DDC 都读不到时，这是唯一能「调得出
  // 效果且能读回」的手段；写入被驱动拒绝时如实记 error，便于判断是否需要换机器。
  {
    const int gamma_level = g_gamma_percent.load();
    if (gamma_level >= 0) {
      probes.push_back(ProbeEntry("display.brightness.gamma", "GDI",
          "SetDeviceGammaRamp", "ok", static_cast<int64_t>(gamma_level),
          "显示器背光接口不可用，当前亮度由显卡伽马表软件实现"));
    } else {
      HDC dc = CreateDCW(L"DISPLAY", nullptr, nullptr, nullptr);
      const bool dc_ok = dc != nullptr;
      if (dc != nullptr) DeleteDC(dc);
      probes.push_back(ProbeEntry("display.brightness.gamma", "GDI",
          "SetDeviceGammaRamp", dc_ok ? "empty" : "error",
          flutter::EncodableValue(),
          dc_ok ? "伽马表可写，但尚未用它调过亮度"
                : "取显示器设备上下文失败"));
    }
  }

  // 回放渲染线程状态：是否在跑、缓冲水位、累计欠载次数。
  // 「有声音但断续」时先看这里：欠载次数为 0 说明数据够用，问题在音源侧。
  {
    const bool started = g_render_started.load();
    probes.push_back(ProbeEntry("audio.renderer", "WASAPI", "IAudioRenderClient",
        started ? "ok" : "empty",
        flutter::EncodableValue(std::string(started ? "渲染线程运行中" : "未启动")),
        started ? ("缓冲 " + std::to_string(g_render_buffered.load()) + "B / 欠载 " +
                   std::to_string(g_render_underruns.load()) + " 次")
                : "本次未回放对端音频"));
  }

  // 摄像头采集（Media Foundation SourceReader + WIC JPEG）运行状态。
  {
    const bool running = mesh_camera::CameraCaptureRunning();
    const std::string name = mesh_camera::CameraCaptureDeviceName();
    probes.push_back(ProbeEntry(
        "video.camera", "MediaFoundation", "IMFSourceReader",
        running ? "ok" : "empty",
        flutter::EncodableValue(name.empty() ? std::string(running ? "运行中" : "未启动")
                                             : name),
        running ? ("已上行 " + std::to_string(mesh_camera::CameraCaptureFrameCount()) +
                   " 帧 / 失败 " +
                   std::to_string(mesh_camera::CameraCaptureErrorCount()) + " 次")
                : mesh_camera::CameraCaptureLastError()));
  }

  // 摄像头枚举：日志里能看出这台机器一共几颗摄像头、分别叫什么。
  // 用户报「选了外接摄像头没画面」时，靠它判断是没枚举到还是名字对不上。
  {
    std::vector<std::string> names;
    HRESULT co = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (SUCCEEDED(co) || co == RPC_E_CHANGED_MODE) {
      names = mesh_camera::ListCameraDevices();
      if (co == S_OK || co == S_FALSE) {
        CoUninitialize();
      }
    }
    std::string listed;
    for (const auto& item : names) {
      if (!listed.empty()) listed += " / ";
      listed += item;
    }
    probes.push_back(ProbeEntry(
        "video.camera.devices", "MediaFoundation", "MFEnumDeviceSources",
        names.empty() ? "empty" : "ok",
        flutter::EncodableValue(names.empty()
                                    ? std::string("未枚举到摄像头")
                                    : std::to_string(names.size()) + " 颗"),
        names.empty() ? std::string("Media Foundation 未就绪或本机没有摄像头")
                      : listed));
  }

  // 摄像头手动控制能力：Windows 侧走 IAMCameraControl（DirectShow 的
  // PROPSETID_VIDCAP_CAMERACONTROL）。探针分开写「没启动采集」和
  // 「启动了但这颗摄像头不提供控制」，免得日志里两种完全不同的原因混成一团。
  {
    const bool running = mesh_camera::CameraCaptureRunning();
    const bool controllable = mesh_camera::CameraControlsSupported();
    probes.push_back(ProbeEntry(
        "video.camera.controls", "IAMCameraControl",
        "PROPSETID_VIDCAP_CAMERACONTROL",
        controllable ? "ok" : "empty",
        flutter::EncodableValue(std::string(
            controllable ? "已接（可手动曝光 / 对焦）"
                         : (running ? "摄像头未提供 IAMCameraControl"
                                    : "未启动摄像头采集"))),
        controllable
            ? std::string("曝光按 log2(秒) 下发，对焦按设备量程归一")
            : std::string("驱动未暴露 IAMCameraControl，setCameraControls 会如实回 "
                          "unsupported；内置 / 虚拟摄像头常见如此")));
  }

  // 桌面采集（Desktop Duplication + WIC JPEG）运行状态：看投屏到底是
  // 「没启动」还是「启动了但取不到帧」。
  {
    const bool running = mesh_capture::DesktopCaptureRunning();
    const std::string mode = mesh_capture::DesktopCaptureMode();
    const std::string channel =
        mode == "gdi" ? std::string("GDI BitBlt")
                      : (mode == "dxgi" ? std::string("IDXGIOutputDuplication")
                                        : std::string("未启动"));
    probes.push_back(ProbeEntry(
        "video.desktopCapture", "DXGI/GDI", channel.c_str(),
        running ? "ok" : "empty",
        flutter::EncodableValue(
            std::string(running ? ("桌面采集运行中（" + channel + "）")
                                : "未启动")),
        running ? ("已上行 " + std::to_string(mesh_capture::DesktopCaptureFrameCount()) +
                   " 帧 / 失败 " +
                   std::to_string(mesh_capture::DesktopCaptureErrorCount()) + " 次")
                : mesh_capture::DesktopCaptureLastError()));
  }

  // 多屏清单：投屏只能抓一块屏，用户得知道自己有几块、序号怎么排（从左到右）。
  {
    const int outputs = mesh_capture::DesktopOutputCount();
    std::string list;
    for (int i = 0; i < outputs; ++i) {
      if (!list.empty()) list += " / ";
      list += "#" + std::to_string(i) + " " +
              mesh_capture::DesktopOutputGeometry(i);
    }
    const bool any = outputs > 0;
    probes.push_back(ProbeEntry(
        "video.desktopOutputs", "EnumDisplayMonitors", "HMONITOR",
        any ? "ok" : "empty",
        flutter::EncodableValue(
            std::string(any ? (std::to_string(outputs) + " 块显示器")
                            : std::string("未枚举到显示器"))),
        any ? list : std::string("EnumDisplayMonitors 未返回任何屏幕矩形")));
  }

  // 推流期间本机输出是否被静音：为 true 时本机不出声，声音只在对端。
  probes.push_back(ProbeEntry("audio.selfMute", "IAudioEndpointVolume", "SetMute",
      g_self_output_muted.load() ? "ok" : "empty",
      flutter::EncodableValue(std::string(g_self_output_muted.load()
                                              ? "已静音本机输出（推流中）"
                                              : "未静音")),
      g_self_output_muted.load() ? "" : "当前无上行采集，本机输出正常发声"));

  // 双向音频转换参数：采集侧「端点格式 → 协商规格」、回放侧反之。
  // 未启动对应方向时记 empty，并说明原因，避免误以为转换没生效。
  {
    const ConvertSnapshot cap = ReadConvert(true);
    if (cap.valid) {
      probes.push_back(ProbeEntry("audio.convert.capture", "mesh_audio",
          "AppendInterleaved/Produce", "ok", DescribeConvert(cap), ""));
    } else {
      probes.push_back(ProbeEntry("audio.convert.capture", "mesh_audio",
          "AppendInterleaved/Produce", "empty", flutter::EncodableValue(),
          "本次未启动采集，无转换参数"));
    }
    const ConvertSnapshot rnd = ReadConvert(false);
    if (rnd.valid) {
      probes.push_back(ProbeEntry("audio.convert.render", "mesh_audio",
          "AppendPcm16/Produce", "ok", DescribeConvert(rnd), ""));
    } else {
      probes.push_back(ProbeEntry("audio.convert.render", "mesh_audio",
          "AppendPcm16/Produce", "empty", flutter::EncodableValue(),
          "本次未回放过对端音频，无转换参数"));
    }
  }

  // 软件回声消除：Windows 没有系统级 AEC，这里的 NLMS 抵消是否真的在跑。
  {
    const AecProbeSnapshot aec = ReadAecProbe();
    const bool running = aec.enabled && aec.processed;
    const std::string status =
        !aec.enabled ? "disabled" : (running ? "ok" : "empty");
    std::string note = aec.reason;
    if (note.empty() && !running) note = "尚未处理过麦克风采集（没有可用参考）";
    probes.push_back(ProbeEntry(
        "audio.echoCancel", "mesh_aec::EchoCanceller", "Process(NLMS 512 阶)",
        status,
        flutter::EncodableValue(std::string(
            "ERLE " + std::to_string(static_cast<int>(aec.erle_db)) +
            " dB · 参考延迟 " + std::to_string(aec.delay_ms) + " ms")),
        note));
  }

  // 开机以来运行时长（ms）：kernel32 GetTickCount64，恒可读。
  probes.push_back(ProbeEntry("system.uptime", "kernel32", "GetTickCount64",
      "ok", static_cast<int64_t>(GetTickCount64()), ""));

  // 网络接口字节计数：GetIfTable 枚举非回环接口数；取不到表记 error 并带错误码。
  {
    IfTableSnapshot snap = CollectIfTable();
    if (snap.error == NO_ERROR) {
      probes.push_back(ProbeEntry("network.interfaces", "IP Helper",
          "GetIfTable", "ok", static_cast<int64_t>(snap.nonLoopback), ""));
    } else {
      probes.push_back(ProbeEntry("network.interfaces", "IP Helper",
          "GetIfTable", "error", flutter::EncodableValue(),
          IfTableErrorText(snap.error)));
    }
  }

  // H.264 上行编解码：编码器是否真的能建起来（建不起来就一直跑 MJPEG），
  // 以及当前投屏到底用的是哪种编码。诊断日志一眼看得出瓶颈在哪。
  {
    std::string detail;
    const bool encode_ok = mesh_video::H264EncoderAvailable(&detail);
    probes.push_back(ProbeEntry("video.h264.encode", "Media Foundation",
        "CLSID_CMSH264EncoderMFT", encode_ok ? "ok" : "error",
        flutter::EncodableValue(encode_ok ? std::string("可用")
                                          : std::string("不可用")),
        detail));
    std::string decode_detail;
    const bool decode_ok = mesh_video::H264DecoderAvailable(&decode_detail);
    probes.push_back(ProbeEntry("video.h264.decode", "Media Foundation",
        "CLSID_CMSH264DecoderMFT", decode_ok ? "ok" : "error",
        flutter::EncodableValue(decode_ok ? std::string("可用")
                                          : std::string("不可用")),
        decode_detail));
    std::string aac_encode_detail;
    const bool aac_encode_ok = mesh_audio::AacEncoderAvailable(&aac_encode_detail);
    probes.push_back(ProbeEntry("audio.aac.encode", "Media Foundation",
        "CLSID_CMSAACEncoderMFT", aac_encode_ok ? "ok" : "error",
        flutter::EncodableValue(aac_encode_ok ? std::string("可用")
                                              : std::string("不可用")),
        aac_encode_detail));
    std::string aac_decode_detail;
    const bool aac_decode_ok = mesh_audio::AacDecoderAvailable(&aac_decode_detail);
    probes.push_back(ProbeEntry("audio.aac.decode", "Media Foundation",
        "CLSID_CMSAACDecMFT", aac_decode_ok ? "ok" : "error",
        flutter::EncodableValue(aac_decode_ok ? std::string("可用")
                                              : std::string("不可用")),
        aac_decode_detail));
    std::string camera_detail;
    const bool camera_ok = mesh_camera::CameraCaptureH264Active(&camera_detail);
    probes.push_back(ProbeEntry("video.h264.camera", "mesh_camera",
        "CameraCaptureH264Active", camera_ok ? "ok" : "empty",
        flutter::EncodableValue(std::string(camera_ok ? "摄像头正在用 H.264"
                                                     : "摄像头未用 H.264")),
        camera_detail));
    probes.push_back(ProbeEntry("video.h264.capture", "mesh_capture",
        "DesktopCaptureH264Active",
        mesh_capture::DesktopCaptureH264Active() ? "ok" : "empty",
        flutter::EncodableValue(
            std::string(mesh_capture::DesktopCaptureH264Active()
                            ? "投屏正在用 H.264 上行"
                            : "投屏当前未用 H.264")),
        mesh_capture::DesktopCaptureH264Status()));
  }

  // —— WMI root\cimv2 ——
  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (FAILED(hr)) {
    probes.push_back(ProbeEntry("wmi.cimv2", "IWbemLocator", "ConnectServer",
        "error", flutter::EncodableValue(), "WMI 定位器创建失败"));
    return probes;
  }
  IWbemServices* services = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\cimv2"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &services);
  if (FAILED(hr)) {
    probes.push_back(ProbeEntry("wmi.cimv2", "IWbemLocator", "ConnectServer",
        "error", flutter::EncodableValue(), "root\\cimv2 连接失败"));
    locator->Release();
    return probes;
  }
  CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                    RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                    EOAC_NONE);

  auto wmiProbe = [&](const char* key, const wchar_t* wql, const wchar_t* prop,
                      bool numeric, const char* iface) {
    bool found = false;
    std::string text;
    long long num = 0;
    ForEachWmiInstance(services, wql, [&](IWbemClassObject* inst) {
      if (found) return;
      found = true;
      if (numeric) {
        num = WmiPropInt(inst, prop);
      } else {
        text = WmiPropString(inst, prop);
      }
    });
    if (!found) {
      probes.push_back(ProbeEntry(key, iface, WideToUtf8(prop), "empty",
          flutter::EncodableValue(), "未枚举到实例"));
    } else if (!numeric && text.empty()) {
      probes.push_back(ProbeEntry(key, iface, WideToUtf8(prop), "empty",
          flutter::EncodableValue(), "属性为空"));
    } else {
      probes.push_back(ProbeEntry(key, iface, WideToUtf8(prop), "ok",
          numeric ? flutter::EncodableValue(num) : flutter::EncodableValue(text), ""));
    }
  };

  wmiProbe("os.caption", L"SELECT * FROM Win32_OperatingSystem", L"Caption",
           false, "Win32_OperatingSystem");
  wmiProbe("os.version", L"SELECT * FROM Win32_OperatingSystem", L"Version",
           false, "Win32_OperatingSystem");
  wmiProbe("cpu.model", L"SELECT * FROM Win32_Processor", L"Name",
           false, "Win32_Processor");
  wmiProbe("cpu.cores", L"SELECT * FROM Win32_Processor", L"NumberOfCores",
           true, "Win32_Processor");
  wmiProbe("cpu.load", L"SELECT * FROM Win32_Processor", L"LoadPercentage",
           true, "Win32_Processor");
  wmiProbe("cpu.frequency", L"SELECT * FROM Win32_Processor",
           L"CurrentClockSpeed", true, "Win32_Processor");
  wmiProbe("gpu.name", L"SELECT * FROM Win32_VideoController", L"Name",
           false, "Win32_VideoController");
  // GPU 实时指标两条通路自检：PDH GPU Engine 计数器（跨厂商）与 NVML（NVIDIA）。
  // 这里跑一次真实采样，把「能不能读」写进日志，而不是等用户看空图表去猜。
  if (gpu != nullptr) {
    const mesh_gpu::GpuSnapshot snapshot = gpu->Read();
    probes.push_back(ProbeEntry(
        "gpu.engine", "PDH", "PdhGetFormattedCounterArrayW",
        snapshot.usage_percent.has_value() ? "ok" : "empty",
        snapshot.usage_percent.has_value()
            ? flutter::EncodableValue(*snapshot.usage_percent)
            : flutter::EncodableValue(),
        gpu->EngineCountersAvailable() ? "\\GPU Engine(*)\\Utilization Percentage"
                                       : gpu->last_error()));
    probes.push_back(ProbeEntry(
        "gpu.nvml", "nvml.dll", "nvmlDeviceGetTemperature",
        snapshot.temperature_c.has_value()
            ? "ok"
            : (gpu->NvmlAvailable() ? "empty" : "error"),
        snapshot.temperature_c.has_value()
            ? flutter::EncodableValue(*snapshot.temperature_c)
            : flutter::EncodableValue(),
        gpu->NvmlAvailable() ? "" : "未加载到 nvml.dll（非 NVIDIA 显卡或未装驱动）"));
    probes.push_back(ProbeEntry(
        "gpu.source", "mesh_gpu", "Read", snapshot.source.empty() ? "empty" : "ok",
        snapshot.source.empty() ? flutter::EncodableValue()
                                : flutter::EncodableValue(snapshot.source),
        ""));
  }

  wmiProbe("system.model", L"SELECT * FROM Win32_ComputerSystem", L"Model",
           false, "Win32_ComputerSystem");
  wmiProbe("memory.type", L"SELECT * FROM Win32_PhysicalMemory",
           L"SMBIOSMemoryType", true, "Win32_PhysicalMemory");

  // 物理内存条条数：枚举计数，取不到实例记 empty。
  {
    long long moduleCount = 0;
    bool memFound = false;
    ForEachWmiInstance(services, L"SELECT * FROM Win32_PhysicalMemory",
        [&](IWbemClassObject*) { memFound = true; ++moduleCount; });
    if (memFound) {
      probes.push_back(ProbeEntry("memory.modules", "Win32_PhysicalMemory",
          "count", "ok", moduleCount, ""));
    } else {
      probes.push_back(ProbeEntry("memory.modules", "Win32_PhysicalMemory",
          "count", "empty", flutter::EncodableValue(), "未枚举到内存条"));
    }
  }

  wmiProbe("battery.remaining", L"SELECT * FROM Win32_Battery",
           L"EstimatedChargeRemaining", true, "Win32_Battery");
  wmiProbe("fan.speed", L"SELECT * FROM Win32_Fan", L"CurrentRPM",
           true, "Win32_Fan");

  services->Release();

  // —— WMI root\wmi 热区温度 ——
  IWbemServices* wmi = nullptr;
  hr = locator->ConnectServer(_bstr_t(L"root\\wmi"), nullptr, nullptr, nullptr,
                              0, nullptr, nullptr, &wmi);
  if (SUCCEEDED(hr) && wmi != nullptr) {
    CoSetProxyBlanket(wmi, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                      RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE, nullptr,
                      EOAC_NONE);
    bool found = false;
    long long kelvin = 0;
    ForEachWmiInstance(wmi, L"SELECT * FROM MSAcpi_ThermalZoneTemperature",
        [&](IWbemClassObject* inst) {
          if (found) return;
          found = true;
          kelvin = WmiPropInt(inst, L"CurrentTemperature");
        });
    if (found && kelvin > 0) {
      double c = kelvin / 10.0 - 273.15;
      probes.push_back(ProbeEntry("cpu.temperature", "MSAcpi_ThermalZoneTemperature",
          "CurrentTemperature", "ok", c, ""));
    } else {
      probes.push_back(ProbeEntry("cpu.temperature", "MSAcpi_ThermalZoneTemperature",
          "CurrentTemperature", "empty", flutter::EncodableValue(), "热区温度不可用"));
    }
    wmi->Release();
  } else {
    probes.push_back(ProbeEntry("cpu.temperature", "MSAcpi_ThermalZoneTemperature",
        "CurrentTemperature", "error", flutter::EncodableValue(), "root\\wmi 连接失败"));
  }

  locator->Release();
  return probes;
}


/// 打开「关机特权」：ExitWindowsEx / SetSuspendState 都要它，不去申请会直接返回
/// ERROR_PRIVILEGE_NOT_HELD。普通用户（非管理员）也能拿到，这是系统给的常规能力。
bool EnableShutdownPrivilege(std::string& error) {
  HANDLE token = nullptr;
  if (OpenProcessToken(GetCurrentProcess(),
                       TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &token) == FALSE) {
    error = "打开进程令牌失败：" + std::to_string(GetLastError());
    return false;
  }
  LUID luid{};
  if (LookupPrivilegeValueW(nullptr, SE_SHUTDOWN_NAME, &luid) == FALSE) {
    error = "查询关机特权失败：" + std::to_string(GetLastError());
    CloseHandle(token);
    return false;
  }
  TOKEN_PRIVILEGES privileges{};
  privileges.PrivilegeCount = 1;
  privileges.Privileges[0].Luid = luid;
  privileges.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;
  const BOOL adjusted = AdjustTokenPrivileges(
      token, FALSE, &privileges, sizeof(privileges), nullptr, nullptr);
  const DWORD adjust_error = GetLastError();
  CloseHandle(token);
  if (adjusted == FALSE || adjust_error == ERROR_NOT_ALL_ASSIGNED) {
    error = "申请关机特权被拒：" + std::to_string(adjust_error);
    return false;
  }
  return true;
}

/// 休眠：SetSuspendState(hibernate=FALSE, force=TRUE, disableWakeEvent=FALSE)。
bool SuspendWorkstation(std::string& error) {
  if (!EnableShutdownPrivilege(error)) return false;
  if (SetSuspendState(FALSE, TRUE, FALSE) == FALSE) {
    error = "休眠失败：" + std::to_string(GetLastError());
    return false;
  }
  return true;
}

/// 重启：强制结束卡住的进程，避免卡在「正在关闭」永远不重启。
bool RestartWorkstation(std::string& error) {
  if (!EnableShutdownPrivilege(error)) return false;
  const DWORD flags = EWX_REBOOT | EWX_FORCEIFHUNG;
  const DWORD reason =
      SHTDN_REASON_MAJOR_APPLICATION | SHTDN_REASON_FLAG_PLANNED;
  if (ExitWindowsEx(flags, reason) == FALSE) {
    error = "重启失败：" + std::to_string(GetLastError());
    return false;
  }
  return true;
}

/// 注销当前用户：跟锁屏不同，注销会结束本会话里的进程（含本应用）。
bool LogoffWorkstation(std::string& error) {
  if (!EnableShutdownPrivilege(error)) return false;
  if (ExitWindowsEx(EWX_LOGOFF, SHTDN_REASON_MAJOR_APPLICATION) == FALSE) {
    error = "注销失败：" + std::to_string(GetLastError());
    return false;
  }
  return true;
}

/// 锁屏：只锁不注销、不关机，回来后原会话还在。
bool LockWorkstationSession(std::string& error) {
  if (LockWorkStation() == FALSE) {
    error = "锁屏失败：" + std::to_string(GetLastError());
    return false;
  }
  return true;
}

/// 显示器亮 / 熄：广播 WM_SYSCOMMAND + SC_MONITORPOWER。
///
/// 这条是「关显示器」不是「关系统」——熄屏后机器照常跑，鼠标一动就回来。
/// 广播没有逐窗口回执，只确认消息投递成功。
bool SetMonitorPowerState(bool on, std::string& error) {
  const WPARAM sub_command = SC_MONITORPOWER;
  const LPARAM state = on ? -1 : 2;
  DWORD_PTR message_result = 0;
  const LRESULT sent = SendMessageTimeoutW(HWND_BROADCAST, WM_SYSCOMMAND,
                                          sub_command, state,
                                          SMTO_ABORTIFHUNG, 1500,
                                          &message_result);
  if (sent == 0) {
    error = "熄屏消息未送达：" + std::to_string(GetLastError());
    return false;
  }
  return true;
}

/// 托盘气泡通知（Windows 本机弹窗）。
///
/// 为什么不用 WinRT Toast：`Windows.UI.Notifications` 要求应用有已注册的 AUMID
/// （快捷方式 + `AppUserModelID`），Flutter 桌面 runner 默认没有，没注册时 toast
/// 会静默失败——用户什么都看不到，比不弹更糟。`Shell_NotifyIcon` 的 NIF_INFO
/// 气泡只需要一个隐藏窗口和一个图标句柄，Win7 到 Win11 都能落到通知中心。
///
/// 如实记录的限制：气泡归属「DeviceMesh」这个托盘项，不冒用被同步应用的名字。
/// 点气泡会把主窗口叫到前台（见 TrayWndProc）；右键托盘图标可显示主界面 / 退出。
std::mutex g_tray_mutex;
HWND g_tray_hwnd = nullptr;
NOTIFYICONDATAW g_tray_nid{};
bool g_tray_ready = false;

/// runner 主窗口的窗口类名（与 `win32_window.cpp` 的 `kWindowClassName` 一致）。
constexpr const wchar_t kRunnerWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// 按类名 + 进程 ID 找 runner 主窗口。
///
/// 不能按「可见」过滤：窗口被隐藏到托盘后 `IsWindowVisible` 就是 false，
/// 那样「显示主界面」永远找不到窗口——用户会以为应用已经关了。
HWND FindRunnerWindow() {
  HWND found = nullptr;
  EnumWindows(
      [](HWND hwnd, LPARAM param) -> BOOL {
        DWORD pid = 0;
        GetWindowThreadProcessId(hwnd, &pid);
        if (pid != GetCurrentProcessId()) return TRUE;
        wchar_t cls[64] = {};
        GetClassNameW(hwnd, cls, 64);
        if (lstrcmpW(cls, kRunnerWindowClass) != 0) return TRUE;
        *reinterpret_cast<HWND*>(param) = hwnd;
        return FALSE;
      },
      reinterpret_cast<LPARAM>(&found));
  return found;
}

/// 把主窗口叫到前台（隐藏状态下先显示出来）。
void ActivateOwnWindow() {
  HWND hwnd = FindRunnerWindow();
  if (hwnd == nullptr) return;
  ShowWindow(hwnd, SW_SHOW);
  ShowWindow(hwnd, SW_RESTORE);
  SetForegroundWindow(hwnd);
}

/// 托盘「退出」：关掉「关闭即隐藏」闸门后投递 WM_CLOSE，走正常退出路径。
/// 不先 ShowWindow：用户点了退出，不该再看到窗口闪一下。
void QuitOwnWindow() {
  mesh_tray::close_to_tray() = false;
  HWND hwnd = FindRunnerWindow();
  if (hwnd == nullptr) return;
  PostMessageW(hwnd, WM_CLOSE, 0, 0);
}

/// 托盘右键菜单：显示主界面 / 退出。菜单项 id 从 1 开始。
void ShowTrayMenu(HWND hwnd) {
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) return;
  AppendMenuW(menu, MF_STRING, 1, L"显示主界面");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, 2, L"退出 DeviceMesh");
  // 必须先把窗口设为前台，否则菜单在别处点击时不会消失（Windows 老问题）。
  SetForegroundWindow(hwnd);
  POINT cursor{};
  GetCursorPos(&cursor);
  const int chosen = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON, cursor.x, cursor.y, 0, hwnd,
      nullptr);
  DestroyMenu(menu);
  // 官方推荐的收尾：投一条空消息，让菜单立即消失。
  PostMessageW(hwnd, WM_NULL, 0, 0);

  if (chosen == 1) {
    ActivateOwnWindow();
  } else if (chosen == 2) {
    QuitOwnWindow();
  }
}

LRESULT CALLBACK TrayWndProc(HWND hwnd, UINT msg, WPARAM wparam,
                             LPARAM lparam) {
  // 点托盘气泡时把应用窗口叫到前台：用户看到「微信 · 小明的手机」这条提示，
  // 下一步动作必然是「打开 DeviceMesh 看哪条消息」，不该让他自己去任务栏找。
  if (msg == WM_APP + 101 && lparam == NIN_BALLOONUSERCLICK) {
    ActivateOwnWindow();
    return 0;
  }
  // 右键托盘图标出菜单：没有这个入口，窗口一旦隐藏到托盘用户就没有退出的路。
  if (msg == WM_APP + 101 && lparam == WM_RBUTTONUP) {
    ShowTrayMenu(hwnd);
    return 0;
  }
  // 双击托盘图标 = 显示主界面（Windows 用户的肌肉记忆）。
  if (msg == WM_APP + 101 && lparam == WM_LBUTTONDBLCLK) {
    ActivateOwnWindow();
    return 0;
  }
  return DefWindowProcW(hwnd, msg, wparam, lparam);
}

/// 惰性创建隐藏窗口：托盘图标必须挂在一个真实窗口句柄上。
HWND EnsureTrayWindowLocked() {
  if (g_tray_hwnd != nullptr) return g_tray_hwnd;
  static const wchar_t kClass[] = L"DeviceMeshTrayWindow";
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(WNDCLASSEXW);
  wc.lpfnWndProc = TrayWndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = kClass;
  RegisterClassExW(&wc);  // 重复注册会失败，属正常。
  g_tray_hwnd = CreateWindowExW(0, kClass, L"DeviceMesh", WS_POPUP, 0, 0, 0, 0,
                                nullptr, nullptr, wc.hInstance, nullptr);
  return g_tray_hwnd;
}

/// 确保托盘图标已加上（只加一次，之后复用同一个 NOTIFYICONDATAW）。
bool EnsureTrayIconLocked() {
  if (g_tray_ready) return true;
  HWND hwnd = EnsureTrayWindowLocked();
  if (hwnd == nullptr) return false;
  g_tray_nid = {};
  g_tray_nid.cbSize = sizeof(NOTIFYICONDATAW);
  g_tray_nid.hWnd = hwnd;
  g_tray_nid.uID = 1;
  g_tray_nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  g_tray_nid.uCallbackMessage = WM_APP + 101;
  // 用系统通用图标：安装包没自带 .ico 资源，不能凭空引用不存在的图标 ID。
  g_tray_nid.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  wcscpy_s(g_tray_nid.szTip, L"DeviceMesh");
  g_tray_ready = Shell_NotifyIconW(NIM_ADD, &g_tray_nid) != FALSE;
  // 只有图标真加上了，「关闭窗口 = 隐藏到托盘」才安全（否则窗口一关就找不回来）。
  mesh_tray::tray_available() = g_tray_ready;
  return g_tray_ready;
}

/// 弹一条托盘气泡；标题 / 正文超长按字段上限截断（API 硬限制）。
bool ShowTrayBalloon(const std::string& title, const std::string& body) {
  std::lock_guard<std::mutex> lock(g_tray_mutex);
  if (!EnsureTrayIconLocked()) return false;
  const std::wstring wide_title = Utf8ToWide(title);
  const std::wstring wide_body = Utf8ToWide(body);
  g_tray_nid.uFlags = NIF_INFO;
  g_tray_nid.dwInfoFlags = NIIF_INFO;
  g_tray_nid.uTimeout = 5000;
  wcsncpy_s(g_tray_nid.szInfoTitle, wide_title.c_str(), _TRUNCATE);
  wcsncpy_s(g_tray_nid.szInfo, wide_body.c_str(), _TRUNCATE);
  const bool shown = Shell_NotifyIconW(NIM_MODIFY, &g_tray_nid) != FALSE;
  // 复位 uFlags，避免后续 NIM_MODIFY 误带旧气泡内容。
  g_tray_nid.uFlags = NIF_ICON | NIF_TIP | NIF_MESSAGE;
  return shown;
}

/// 启动时就把托盘图标挂上：让「关闭窗口 = 收起界面继续跑」从一开始就成立，
/// 而不是等到第一条通知弹过之后行为才变。
void EnsureTrayIcon() {
  std::lock_guard<std::mutex> lock(g_tray_mutex);
  EnsureTrayIconLocked();
}

/// 退出时删掉托盘图标（重复调用安全）。
void RemoveTrayIcon() {
  std::lock_guard<std::mutex> lock(g_tray_mutex);
  if (!g_tray_ready) return;
  Shell_NotifyIconW(NIM_DELETE, &g_tray_nid);
  g_tray_ready = false;
}

/// 接收端「命令白名单」：对端只能按 id 选这里的条目，路径与参数都由本机持有。
///
/// 为什么不在原生侧读配置文件：白名单属于应用设置（Flutter 侧已落盘），
/// 原生只保存运行期副本，启动时由 Dart 下发一次——两处存储必然漂移，只留一处。
struct CommandWhitelistEntry {
  std::string id;
  std::string label;
  std::string path;
  std::vector<std::string> args;
};

std::mutex g_whitelist_mutex;
std::vector<CommandWhitelistEntry> g_command_whitelist;

/// 用双引号包参数（Windows 命令行解析规则：内部引号需用反斜杠转义）。
std::wstring QuoteArg(const std::wstring& arg) {
  if (!arg.empty() && arg.find_first_of(L" \t\"") == std::wstring::npos) {
    return arg;
  }
  std::wstring quoted = L"\"";
  size_t backslashes = 0;
  for (const wchar_t ch : arg) {
    if (ch == L'\\') {
      ++backslashes;
      continue;
    }
    if (ch == L'"') {
      quoted.append(backslashes * 2 + 1, L'\\');
      quoted.push_back(L'"');
    } else {
      quoted.append(backslashes, L'\\');
      quoted.push_back(ch);
    }
    backslashes = 0;
  }
  quoted.append(backslashes * 2, L'\\');
  quoted.push_back(L'"');
  return quoted;
}

/// 执行白名单里的一条命令；只接受 id，任何情况都不接受对端传来的路径。
bool RunWhitelistedCommand(const std::string& id, std::string& message) {
  CommandWhitelistEntry entry;
  {
    std::lock_guard<std::mutex> lock(g_whitelist_mutex);
    const auto found = std::find_if(
        g_command_whitelist.begin(), g_command_whitelist.end(),
        [&id](const CommandWhitelistEntry& item) { return item.id == id; });
    if (found == g_command_whitelist.end()) {
      message = "白名单里没有这条命令：" + id + "（请先在本机设置页添加）";
      return false;
    }
    entry = *found;
  }
  if (entry.path.empty()) {
    message = "白名单条目的可执行文件路径为空";
    return false;
  }
  const std::wstring wide_path = Utf8ToWide(entry.path);
  // 只放行 .exe：.bat / .ps1 等于把解释器交出去，等于任意命令执行。
  const auto dot = wide_path.find_last_of(L'.');
  if (dot == std::wstring::npos || wide_path.substr(dot) != L".exe") {
    message = "只允许执行 .exe，脚本类路径已拒绝";
    return false;
  }
  const DWORD attr = GetFileAttributesW(wide_path.c_str());
  if (attr == INVALID_FILE_ATTRIBUTES || (attr & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    message = "可执行文件不存在：" + entry.path;
    return false;
  }

  std::wstring command_line = QuoteArg(wide_path);
  for (const auto& arg : entry.args) {
    command_line.push_back(L' ');
    command_line += QuoteArg(Utf8ToWide(arg));
  }
  // CreateProcessW 要求可写缓冲区，用 vector 兜住生命周期。
  std::vector<wchar_t> mutable_cmd(command_line.begin(), command_line.end());
  mutable_cmd.push_back(L'\0');

  STARTUPINFOW startup{};
  startup.cb = sizeof(STARTUPINFOW);
  PROCESS_INFORMATION process{};
  const BOOL started = CreateProcessW(
      wide_path.c_str(), mutable_cmd.data(), nullptr, nullptr, FALSE,
      CREATE_NO_WINDOW, nullptr, nullptr, &startup, &process);
  if (started == FALSE) {
    message = "创建进程失败：" + std::to_string(GetLastError());
    return false;
  }
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);
  message = "已执行：" + (entry.label.empty() ? entry.id : entry.label);
  return true;
}

/// 起安装器：把这个 exe 交给系统「打开」，等于用户双击它。
/// 只关心「是否真的拉起来了」，不等安装结束——后面的事归安装器自己。
bool LaunchInstaller(const std::wstring& path) {
  const DWORD attr = GetFileAttributesW(path.c_str());
  if (attr == INVALID_FILE_ATTRIBUTES || (attr & FILE_ATTRIBUTE_DIRECTORY) != 0) {
    return false;
  }
  const HINSTANCE launched = ShellExecuteW(nullptr, L"open", path.c_str(),
                                           nullptr, nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<intptr_t>(launched) > 32;
}

/// 用系统默认关联打开任意目标（网址 / 文档 / exe / 文件夹），供快捷动作复用。
///
/// 与 LaunchInstaller 的区别：不要求目标必须是存在的文件——网址、`ms-settings:`
/// 这类 URI 在文件系统里根本不存在，交给 ShellExecute 自己判断更准。
bool OpenByShell(const std::wstring& target, std::string& error) {
  if (target.empty()) {
    error = "目标为空";
    return false;
  }
  const HINSTANCE launched = ShellExecuteW(nullptr, L"open", target.c_str(),
                                           nullptr, nullptr, SW_SHOWNORMAL);
  const intptr_t result = reinterpret_cast<intptr_t>(launched);
  if (result <= 32) {
    // ShellExecute 的错误码是 0/2/3/5/... 这类 SE_ERR_*，直接带给对端便于排查。
    error = "打开失败：" + std::to_string(result);
    return false;
  }
  return true;
}

}  // namespace

namespace {

// 端点混音格式是否为 32 位浮点。
// 直接比 wFormatTag / GUID 的 Data1（1=PCM、3=IEEE float），免引入 ksmedia。
bool MixFormatIsFloat(const WAVEFORMATEX* format) {
  if (format == nullptr) return false;
  if (format->wFormatTag == 0x0003) return true;      // WAVE_FORMAT_IEEE_FLOAT
  if (format->wFormatTag == 0xFFFE) {                 // WAVE_FORMAT_EXTENSIBLE
    const auto* ext = reinterpret_cast<const WAVEFORMATEXTENSIBLE*>(format);
    return ext->SubFormat.Data1 == 3;
  }
  return false;
}

// 一包端点原样字节 → 按目标声道数解交织后追加到转换历史。
// 具体位深解码 / 声道映射在 mesh_audio::AppendInterleaved（有 CI 算法测试）。
void AppendMixInput(const WAVEFORMATEX* format, const BYTE* data, UINT32 frames,
                    AudioConvertState& state) {
  if (format == nullptr) return;
  mesh_audio::AppendInterleaved(
      data, static_cast<size_t>(frames), static_cast<int>(format->nChannels),
      static_cast<int>(format->wBitsPerSample) / 8, MixFormatIsFloat(format),
      static_cast<size_t>(format->nBlockAlign), state);
}

// 对端 PCM16（会话协商规格）→ 解交织后追加历史。
void AppendPcm16Input(const BYTE* data, size_t total_bytes, int src_channels,
                      AudioConvertState& state) {
  mesh_audio::AppendPcm16(data, total_bytes, src_channels, state);
}

// 按 dst_rate 重采样并编码输出（float32 或 PCM16），跨包保留相位。
std::vector<BYTE> ProduceConverted(AudioConvertState& state, bool out_float) {
  return mesh_audio::Produce(state, out_float);
}

// 重置转换状态并设定输入 / 输出速率与声道数。
void ConfigureConvert(AudioConvertState& state, int src_rate, int src_channels,
                      int dst_rate, int dst_channels) {
  mesh_audio::Configure(state, src_rate, src_channels, dst_rate, dst_channels);
}

// 从参数表读整数（Dart 小整数为 int32，也有 int64 / double 两种编码）。
int ReadEncodableInt(const flutter::EncodableMap& map, const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return 0;
  if (const auto* i = std::get_if<int32_t>(&it->second)) return *i;
  if (const auto* i = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*i);
  }
  if (const auto* d = std::get_if<double>(&it->second)) {
    return static_cast<int>(*d);
  }
  return 0;
}

}  // namespace

bool MeshPlatformHandler::EnsureAudioRenderer(std::string& message) {
  std::lock_guard<std::mutex> init_lock(render_init_mutex_);
  if (audio_ready_) return true;

  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "枚举音频端点失败（COM 不可用）";
    return false;
  }

  IMMDevice* device = nullptr;
  std::string wanted;
  {
    std::lock_guard<std::mutex> lock(audio_device_mutex_);
    wanted = audio_device_id_;
  }
  if (!wanted.empty()) {
    // 用户钉了端点：按 ID 取；设备已拔掉则回落默认端点，
    // 并在 message 里写明回落原因，不让用户对着没声音乱猜。
    hr = enumerator->GetDevice(Utf8ToWide(wanted).c_str(), &device);
    if (FAILED(hr) && device != nullptr) {
      device->Release();
      device = nullptr;
    }
    if (FAILED(hr)) {
      message = "指定音频端点不可用，已回落默认端点";
    }
  }
  if (device == nullptr) {
    hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
    if (FAILED(hr)) {
      if (device != nullptr) device->Release();
      enumerator->Release();
      message = "无默认音频渲染端点";
      return false;
    }
  }

  IAudioClient* client = nullptr;
  hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&client));
  device->Release();
  if (FAILED(hr)) {
    enumerator->Release();
    message = "激活音频客户端失败";
    return false;
  }

  WAVEFORMATEX* format = nullptr;
  hr = client->GetMixFormat(&format);
  if (FAILED(hr)) {
    client->Release();
    enumerator->Release();
    message = "取音频混音格式失败";
    return false;
  }

  hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED,
                           AUDCLNT_STREAMFLAGS_CROSSPROCESS, 0, 0, format,
                           nullptr);
  if (FAILED(hr)) {
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "初始化音频客户端失败";
    return false;
  }

  IAudioRenderClient* render = nullptr;
  hr = client->GetService(__uuidof(IAudioRenderClient),
                          reinterpret_cast<void**>(&render));
  if (FAILED(hr)) {
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "取渲染客户端失败";
    return false;
  }

  // 共享模式渲染流必须显式 Start：只 GetBuffer 不 Start 会一直 AUDCLNT_E_NOT_STARTED，
  // 表现就是「会话激活了但一点声音都没有」。
  hr = client->Start();
  if (FAILED(hr)) {
    render->Release();
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "启动渲染数据流失败";
    return false;
  }

  audio_client_ = client;
  audio_render_ = render;
  audio_format_ = format;
  audio_ready_ = true;
  enumerator->Release();

  // 环形缓冲按 1 秒端点字节量分配：够吸收网络突发，又不会把延迟拖长。
  const size_t capacity =
      format->nAvgBytesPerSec > 0 ? static_cast<size_t>(format->nAvgBytesPerSec)
                                 : static_cast<size_t>(48000 * 8);
  {
    std::lock_guard<std::mutex> ring_lock(render_ring_mutex_);
    render_ring_.Reset(capacity);
  }
  render_running_ = true;
  g_render_started = true;
  render_thread_ = std::thread([this] { RenderLoop(); });
  return true;
}

void MeshPlatformHandler::RenderLoop() {
  while (render_running_) {
    UINT32 padding = 0;
    if (FAILED(audio_client_->GetCurrentPadding(&padding))) break;
    UINT32 buffer_frames = 0;
    if (FAILED(audio_client_->GetBufferSize(&buffer_frames))) break;

    const UINT32 available = buffer_frames > padding ? buffer_frames - padding : 0;
    if (available == 0) {
      // 引擎缓冲还满，稍等；4ms 足够跟上默认 10ms 周期，又不烧 CPU。
      Sleep(4);
      continue;
    }

    BYTE* buffer = nullptr;
    if (FAILED(audio_render_->GetBuffer(available, &buffer))) break;

    const size_t frame_bytes =
        audio_format_ != nullptr ? static_cast<size_t>(audio_format_->nBlockAlign) : 0;
    const size_t want = frame_bytes > 0 ? static_cast<size_t>(available) * frame_bytes : 0;
    size_t got = 0;
    if (want > 0) {
      std::lock_guard<std::mutex> ring_lock(render_ring_mutex_);
      got = render_ring_.Read(buffer, want);
      g_render_buffered = static_cast<long long>(render_ring_.Available());
      // 缺的部分补静音：宁可有极短静音，也不要让引擎欠载报错或重复旧帧。
      if (got < want) std::memset(buffer + got, 0, want - got);
    }
    audio_render_->ReleaseBuffer(available, 0);
    if (got == 0) {
      // 整段补静音：记一次欠载（网络慢 / 抖动 / 采集端卡都会走到这里）。
      ++g_render_underruns;
      Sleep(3);
    }
  }
}

bool MeshPlatformHandler::PlayAudioFrame(const flutter::EncodableValue& payload,
                                         int spec_rate, int spec_channels,
                                         std::string& message) {
  const auto* list = std::get_if<flutter::EncodableList>(&payload);
  if (list == nullptr || list->empty()) {
    message = "空音频帧";
    return false;
  }

  std::lock_guard<std::mutex> lock(audio_mutex_);
  if (!EnsureAudioRenderer(message)) return false;

  const int device_channels = static_cast<int>(audio_format_->nChannels);
  const int device_rate = static_cast<int>(audio_format_->nSamplesPerSec);
  if (device_channels <= 0 || device_rate <= 0) {
    message = "音频帧格式异常";
    return false;
  }

  // 对端送的是会话协商规格的 PCM16（常见 44.1kHz 单声道），端点要的是混音
  // 格式（常见 48kHz 32 位浮点立体声）。规格变化时重建转换状态，不能沿用
  // 旧相位，否则变调会一直持续到会话结束。
  const int src_rate = spec_rate > 0 ? spec_rate : 44100;
  const int src_channels = spec_channels > 0 ? spec_channels : 1;
  if (render_spec_rate_ != src_rate || render_spec_channels_ != src_channels ||
      render_convert_.dst_channels != device_channels ||
      render_convert_.dst_rate != static_cast<double>(device_rate)) {
    ConfigureConvert(render_convert_, src_rate, src_channels, device_rate,
                     device_channels);
    RecordConvert(false, src_rate, src_channels, device_rate, device_channels,
                  false, MixFormatIsFloat(audio_format_));
    render_spec_rate_ = src_rate;
    render_spec_channels_ = src_channels;
  }

  std::vector<BYTE> pcm;
  pcm.reserve(list->size());
  for (const auto& item : *list) {
    int byte = 0;
    if (const auto* i32 = std::get_if<int32_t>(&item)) {
      byte = *i32 & 0xFF;
    } else if (const auto* i64 = std::get_if<int64_t>(&item)) {
      byte = static_cast<int>(*i64) & 0xFF;
    } else if (const auto* dbl = std::get_if<double>(&item)) {
      byte = static_cast<int>(*dbl) & 0xFF;
    }
    pcm.push_back(static_cast<BYTE>(byte));
  }

  AppendPcm16Input(pcm.data(), pcm.size(), src_channels, render_convert_);
  // 同一份远端音频同时喂给回声消除当参考：麦克风里「扬声器漏回去」的就是它。
  AppendAecReference(pcm, src_rate, src_channels);
  const bool device_float = MixFormatIsFloat(audio_format_);
  const std::vector<BYTE> converted = ProduceConverted(render_convert_, device_float);
  const size_t frame_bytes = static_cast<size_t>(device_channels) *
                             (device_float ? 4u : 2u);
  const UINT32 frames =
      static_cast<UINT32>(converted.size() / (frame_bytes == 0 ? 1 : frame_bytes));
  if (frames == 0) {
    // 重采样后不足一整帧：本包先积累，不写缓冲也不算失败。
    return true;
  }

  // 只入队不直接写引擎：写引擎交给渲染线程按节奏抽，避免两包之间被抽干。
  {
    std::lock_guard<std::mutex> ring_lock(render_ring_mutex_);
    render_ring_.Write(converted.data(),
                       static_cast<size_t>(frames) * frame_bytes);
  }
  return true;
}

void MeshPlatformHandler::ReleaseAudioRenderer() {
  // 先停渲染线程并 join，再释放引擎对象：线程里用到 audio_client_ / audio_render_，
  // 顺序反了就是 use-after-free。线程只碰环形缓冲锁，不会与 audio_mutex_ 互锁。
  render_running_ = false;
  g_render_started = false;
  if (render_thread_.joinable()) render_thread_.join();
  g_render_buffered = 0;
  {
    std::lock_guard<std::mutex> ring_lock(render_ring_mutex_);
    render_ring_.Clear();
  }

  std::lock_guard<std::mutex> lock(audio_mutex_);
  if (audio_render_ != nullptr) {
    audio_render_->Release();
    audio_render_ = nullptr;
  }
  if (audio_client_ != nullptr) {
    audio_client_->Release();
    audio_client_ = nullptr;
  }
  if (audio_format_ != nullptr) {
    CoTaskMemFree(audio_format_);
    audio_format_ = nullptr;
  }
  audio_ready_ = false;
  // 回放轨道释放后转换状态一并作废：下次会话重新按首帧规格对齐。
  render_convert_ = AudioConvertState{};
  render_spec_rate_ = 0;
  render_spec_channels_ = 0;
  ClearConvert(false);
}

bool MeshPlatformHandler::StartAudioCapture(const std::string& source,
                                            int spec_rate, int spec_channels,
                                            std::string& message) {
  std::lock_guard<std::mutex> lock(capture_mutex_);
  if (capture_running_) return true;

  // source == "mic" 采物理麦克风（eCapture）；其余采渲染端点 loopback 系统回放声。
  const bool useMic = source == "mic";

  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr)) {
    message = "枚举音频端点失败（COM 不可用）";
    return false;
  }

  IMMDevice* device = nullptr;
  const EDataFlow flow = useMic ? eCapture : eRender;
  hr = enumerator->GetDefaultAudioEndpoint(flow, eConsole, &device);
  if (FAILED(hr)) {
    if (device != nullptr) device->Release();
    enumerator->Release();
    message = useMic ? "无默认录音麦克风端点" : "无默认音频渲染端点";
    return false;
  }

  IAudioClient* client = nullptr;
  hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&client));
  device->Release();
  if (FAILED(hr)) {
    enumerator->Release();
    message = "激活采集音频客户端失败";
    return false;
  }

  WAVEFORMATEX* format = nullptr;
  hr = client->GetMixFormat(&format);
  if (FAILED(hr)) {
    client->Release();
    enumerator->Release();
    message = "取采集音频混音格式失败";
    return false;
  }

  const DWORD streamFlags =
      useMic ? 0u : AUDCLNT_STREAMFLAGS_LOOPBACK;
  hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, streamFlags, 0, 0, format,
                          nullptr);
  if (FAILED(hr)) {
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "初始化采集音频客户端失败";
    return false;
  }

  IAudioCaptureClient* capture = nullptr;
  hr = client->GetService(__uuidof(IAudioCaptureClient),
                          reinterpret_cast<void**>(&capture));
  if (FAILED(hr)) {
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "取采集客户端失败";
    return false;
  }

  // 启动采集数据流；loopback 不 Start 则收不到数据包。
  hr = client->Start();
  if (FAILED(hr)) {
    capture->Release();
    CoTaskMemFree(format);
    client->Release();
    enumerator->Release();
    message = "启动采集数据流失败";
    return false;
  }

  // 启动成功后再登记成员；失败路径成员保持初始 null，避免悬垂指针在
  // StopAudioCapture 中被二次 Release。
  capture_client_ = client;
  audio_capture_ = capture;
  capture_format_ = format;

  // 采集侧转换：端点混音格式（常见 48kHz float32 立体声）→ 会话协商规格
  // （PCM16 / 采样率 / 声道数）。不转换就直接上行，对端会按错规格播放导致
  // 变调与噪声。
  const int target_rate = spec_rate > 0 ? spec_rate : 44100;
  const int target_channels = spec_channels > 0 ? spec_channels : 1;
  ConfigureConvert(capture_convert_, static_cast<int>(format->nSamplesPerSec),
                   static_cast<int>(format->nChannels), target_rate,
                   target_channels);
  RecordConvert(true, static_cast<int>(format->nSamplesPerSec),
                static_cast<int>(format->nChannels), target_rate,
                target_channels, MixFormatIsFloat(format), false);

  capture_running_ = true;
  capture_is_mic_ = useMic;
  enumerator->Release();

  // 「本机声音借给对端」的落地语义：loopback 采集期间静音本机输出，
  // 声音只从对端设备出来，避免两边同时出声（也避免对端听到自己）。
  // 只翻转端点静音位不动音量，StopAudioCapture 复原后音量回到推流前数值。
  // 麦克风采集（useMic）不动本机输出。
  if (!useMic) {
    std::string mute_message;
    g_self_output_muted = SetMasterMute(true, mute_message);
  }

  capture_thread_ = std::thread([this] { CaptureLoop(); });
  return true;
}

void MeshPlatformHandler::CaptureLoop() {
  while (capture_running_) {
    UINT32 packet_frames = 0;
    HRESULT hr = audio_capture_->GetNextPacketSize(&packet_frames);
    if (FAILED(hr)) break;
    if (packet_frames == 0) {
      Sleep(5);
      continue;
    }

    BYTE* buffer = nullptr;
    UINT32 frames_available = 0;
    DWORD flags = 0;
    hr = audio_capture_->GetBuffer(&buffer, &frames_available, &flags,
                                   nullptr, nullptr);
    if (FAILED(hr)) break;

    if (frames_available > 0 && buffer != nullptr) {
      // 静音包也要推进重采样相位，否则恢复出声时会有累积错位；
      // SILENT 标志下 buffer 内容未定义，按全零样点处理。
      if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0) {
        const size_t silent_bytes = static_cast<size_t>(frames_available) *
                                    static_cast<size_t>(capture_format_->nBlockAlign);
        std::vector<BYTE> zeros(silent_bytes, 0);
        AppendMixInput(capture_format_, zeros.data(), frames_available,
                       capture_convert_);
      } else {
        AppendMixInput(capture_format_, buffer, frames_available,
                       capture_convert_);
      }
      // 转成协商规格的 PCM16（单声道时已降混），再按字节列表上行。
      std::vector<BYTE> pcm = ProduceConverted(capture_convert_, false);
      if (!pcm.empty()) {
        // 麦克风采集才消回声：系统回环本来就不该减别人的声音。
        ApplyEchoCancellationIfDue(capture_is_mic_.load(), pcm);
        flutter::EncodableList chunk;
        chunk.reserve(pcm.size());
        for (const BYTE byte : pcm) {
          chunk.push_back(flutter::EncodableValue(static_cast<int32_t>(byte)));
        }
        channel_->InvokeMethod(
            "onAudioFrame",
            std::make_unique<flutter::EncodableValue>(std::move(chunk)));
      }
    }
    audio_capture_->ReleaseBuffer(frames_available);
  }
}

void MeshPlatformHandler::AppendAecReference(const std::vector<BYTE>& pcm,
                                             int src_rate, int src_channels) {
  if (pcm.size() < 2) return;
  const int rate = src_rate > 0 ? src_rate : 44100;
  const int channels = src_channels > 0 ? src_channels : 1;
  const size_t frame_bytes = static_cast<size_t>(channels) * 2u;
  if (frame_bytes == 0) return;

  std::lock_guard<std::mutex> lock(aec_mutex_);
  // 采样率变了要整段重建：拿不同采样率的参考去抵消只会越消越糟。
  if (aec_ref_rate_ != rate) {
    aec_ref_rate_ = rate;
    aec_ref_history_.assign(static_cast<size_t>(rate) / 2u, 0.0f);  // 0.5s
    aec_ref_write_ = 0;
    aec_ref_filled_ = 0;
    aec_.SetDelayMs(aec_delay_ms_, rate);
    aec_.Reset();
  }
  if (aec_ref_history_.empty()) return;
  const size_t capacity = aec_ref_history_.size();
  const size_t frames = pcm.size() / frame_bytes;
  for (size_t f = 0; f < frames; ++f) {
    float sum = 0.0f;
    for (int c = 0; c < channels; ++c) {
      const size_t off = f * frame_bytes + static_cast<size_t>(c) * 2u;
      int16_t raw = 0;
      std::memcpy(&raw, pcm.data() + off, 2);
      sum += static_cast<float>(raw) / 32768.0f;
    }
    aec_ref_history_[aec_ref_write_] = sum / static_cast<float>(channels);
    aec_ref_write_ = (aec_ref_write_ + 1) % capacity;
    if (aec_ref_filled_ < capacity) ++aec_ref_filled_;
  }
}

bool MeshPlatformHandler::ReadAecWindow(int target_rate, int n,
                                        std::vector<float>& out) {
  if (n <= 0) return false;
  const int rate = target_rate > 0 ? target_rate : 0;
  if (rate == 0) return false;
  std::lock_guard<std::mutex> lock(aec_mutex_);
  if (aec_ref_rate_ != rate || aec_ref_history_.empty()) return false;
  const size_t capacity = aec_ref_history_.size();
  const size_t delay = static_cast<size_t>(
      (static_cast<long long>(aec_delay_ms_) * rate) / 1000);
  // 需要「n 个样本 + 延迟」的历史才谈得上对齐，没攒够就先不消。
  if (aec_ref_filled_ < static_cast<size_t>(n) + delay + 1) return false;
  out.resize(static_cast<size_t>(n));
  // 当前写位置对应「最新的远端音频」；把它往回退 delay + n 个样本，
  // 取到的正是此刻出现在麦克风里的那段源头。
  const size_t start = (aec_ref_write_ + capacity - delay - static_cast<size_t>(n)) %
                       capacity;
  for (size_t i = 0; i < static_cast<size_t>(n); ++i) {
    out[i] = aec_ref_history_[(start + i) % capacity];
  }
  return true;
}

void MeshPlatformHandler::ApplyEchoCancellationIfDue(bool is_mic,
                                                     std::vector<BYTE>& pcm) {
  if (!is_mic) return;
  if (!aec_enabled_) {
    {
      std::lock_guard<std::mutex> lock(aec_mutex_);
      aec_skip_reason_ = "回声消除已在设置中关闭";
    }
    UpdateAecProbe(false, false, aec_last_erle_db_.load(), aec_delay_ms_.load(),
                   "回声消除已在设置中关闭");
    return;
  }
  const int channels = capture_convert_.dst_channels;
  const int rate = static_cast<int>(capture_convert_.dst_rate);
  if (channels != 1) {
    {
      std::lock_guard<std::mutex> lock(aec_mutex_);
      aec_skip_reason_ = "本路为双声道输出，未做回声消除（仅单声道）";
    }
    UpdateAecProbe(true, false, aec_last_erle_db_.load(), aec_delay_ms_.load(),
                   "本路为双声道输出，未做回声消除（仅单声道）");
    return;
  }
  if (pcm.size() < 2 || pcm.size() % 2 != 0) return;
  const int n = static_cast<int>(pcm.size() / 2);
  std::vector<float> ref;
  if (!ReadAecWindow(rate, n, ref)) {
    const std::string reason =
        "参考音频不足（本机此刻没有外放对端声音或采样率不一致）";
    {
      std::lock_guard<std::mutex> lock(aec_mutex_);
      aec_skip_reason_ = reason;
    }
    UpdateAecProbe(true, false, aec_last_erle_db_.load(), aec_delay_ms_.load(),
                   reason);
    return;
  }
  std::vector<float> mic(static_cast<size_t>(n));
  for (int i = 0; i < n; ++i) {
    int16_t raw = 0;
    std::memcpy(&raw, pcm.data() + static_cast<size_t>(i) * 2u, 2);
    mic[static_cast<size_t>(i)] = static_cast<float>(raw) / 32768.0f;
  }
  float erle = 0.0f;
  {
    std::lock_guard<std::mutex> lock(aec_mutex_);
    erle = aec_.Process(ref.data(), mic.data(), n);
    aec_last_erle_db_ = erle;
    aec_skip_reason_.clear();
  }
  UpdateAecProbe(true, true, erle, aec_delay_ms_.load(), std::string());
  for (int i = 0; i < n; ++i) {
    float v = mic[static_cast<size_t>(i)];
    if (v > 1.0f) v = 1.0f;
    if (v < -1.0f) v = -1.0f;
    const int16_t out = static_cast<int16_t>(v * 32767.0f);
    std::memcpy(pcm.data() + static_cast<size_t>(i) * 2u, &out, 2);
  }
}

void MeshPlatformHandler::StopAudioCapture() {
  ClearConvert(true);
  capture_is_mic_ = false;
  {
    // 采集停了，参考历史也过期了：留着会让下一段会话拿旧声音去抵消。
    std::lock_guard<std::mutex> lock(aec_mutex_);
    aec_ref_history_.clear();
    aec_ref_write_ = 0;
    aec_ref_filled_ = 0;
    aec_.Reset();
  }
  // 停止采集即还声：把推流期间静音的本机输出复原（只在我们确实静音过时动）。
  if (g_self_output_muted.exchange(false)) {
    std::string mute_message;
    SetMasterMute(false, mute_message);
  }
  capture_running_ = false;
  if (capture_thread_.joinable()) capture_thread_.join();

  std::lock_guard<std::mutex> lock(capture_mutex_);
  if (audio_capture_ != nullptr) {
    audio_capture_->Release();
    audio_capture_ = nullptr;
  }
  if (capture_client_ != nullptr) {
    capture_client_->Release();
    capture_client_ = nullptr;
  }
  if (capture_format_ != nullptr) {
    CoTaskMemFree(capture_format_);
    capture_format_ = nullptr;
  }
}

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

  // 托盘图标与「关闭即隐藏」的行为要跟应用一起就位，不能等第一条通知。
  EnsureTrayIcon();
  // 系统音量监听同理：装上就生效，用户第一次拖音量手机就该看到。
  EnsureVolumeWatch();
}

MeshPlatformHandler::~MeshPlatformHandler() {
  StopVolumeWatch();
  StopClipboardWatch();
  StopAudioCapture();
  ReleaseAudioRenderer();
  // 托盘图标是进程级资源，退出前主动删掉，别在通知区留一个死图标。
  RemoveTrayIcon();
}

bool MeshPlatformHandler::EnsureVolumeWatch() {
  if (volume_sink_ != nullptr) return true;
  // 没有音频端点的机器（无声卡 / 服务禁用）重试也拿不到，只试一次。
  if (volume_watch_attempted_.exchange(true)) return false;
  IMMDeviceEnumerator* enumerator = nullptr;
  HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                __uuidof(IMMDeviceEnumerator),
                                reinterpret_cast<void**>(&enumerator));
  if (FAILED(hr) || enumerator == nullptr) return false;
  IMMDevice* device = nullptr;
  hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  enumerator->Release();
  if (FAILED(hr) || device == nullptr) return false;
  IAudioEndpointVolume* endpoint = nullptr;
  hr = device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                        reinterpret_cast<void**>(&endpoint));
  device->Release();
  if (FAILED(hr) || endpoint == nullptr) return false;
  auto* sink =
      new VolumeCallbackSink([this](double scalar) { OnSystemVolumeChanged(scalar); });
  hr = endpoint->RegisterControlChangeNotify(sink);
  if (FAILED(hr)) {
    sink->Release();
    endpoint->Release();
    return false;
  }
  volume_endpoint_ = endpoint;
  volume_sink_ = sink;
  return true;
}

void MeshPlatformHandler::StopVolumeWatch() {
  if (volume_endpoint_ != nullptr && volume_sink_ != nullptr) {
    volume_endpoint_->UnregisterControlChangeNotify(volume_sink_);
  }
  if (volume_sink_ != nullptr) {
    volume_sink_->Release();
    volume_sink_ = nullptr;
  }
  if (volume_endpoint_ != nullptr) {
    volume_endpoint_->Release();
    volume_endpoint_ = nullptr;
  }
}

void MeshPlatformHandler::OnSystemVolumeChanged(double scalar) {
  auto channel = channel_.get();
  if (channel == nullptr) return;
  // 拖动音量条会连发几十次回调：120ms 一次足够跟手，也不至于把通道刷满。
  const long long now = std::chrono::duration_cast<std::chrono::milliseconds>(
                            std::chrono::steady_clock::now().time_since_epoch())
                            .count();
  const long long prev = volume_last_emit_ms_.load();
  if (prev != 0 && now - prev < 120) return;
  volume_last_emit_ms_.store(now);
  double pct = scalar * 100.0;
  if (pct < 0.0) pct = 0.0;
  if (pct > 100.0) pct = 100.0;
  channel->InvokeMethod(
      "onSystemVolumeChanged",
      std::make_unique<flutter::EncodableValue>(
          flutter::EncodableMap{{"volume", flutter::EncodableValue(pct)}}));
}

namespace {

/// 把 UTF-8 文本写进剪贴板（CF_UNICODETEXT）；失败返回 false 并保留原剪贴板。
bool WriteClipboardText(const std::string& utf8) {
  if (utf8.empty()) return false;
  const std::wstring wide = Utf8ToWide(utf8);
  if (wide.empty()) return false;
  // OpenClipboard 会被别的进程短暂占用，重试几次再放弃，比一次失败就丢文本好。
  bool opened = false;
  for (int attempt = 0; attempt < 5 && !opened; ++attempt) {
    opened = OpenClipboard(nullptr) != 0;
    if (!opened) Sleep(20);
  }
  if (!opened) return false;

  bool ok = false;
  if (EmptyClipboard()) {
    const size_t bytes = (wide.size() + 1) * sizeof(wchar_t);
    HGLOBAL handle = GlobalAlloc(GMEM_MOVEABLE, bytes);
    if (handle != nullptr) {
      void* locked = GlobalLock(handle);
      if (locked != nullptr) {
        memcpy(locked, wide.c_str(), bytes);
        GlobalUnlock(handle);
        if (SetClipboardData(CF_UNICODETEXT, handle) != nullptr) {
          ok = true;
          handle = nullptr;  // 所有权已交给剪贴板，不能再释放
        }
      }
      if (handle != nullptr) GlobalFree(handle);
    }
  }
  CloseClipboard();
  return ok;
}

/// 在资源管理器里打开路径：文件就选中它，目录就直接进去。
/// 返回是否真的把 explorer 拉起来了（ShellExecuteW <= 32 表示失败）。
bool OpenInExplorer(const std::wstring& path) {
  const DWORD attr = GetFileAttributesW(path.c_str());
  if (attr == INVALID_FILE_ATTRIBUTES) return false;
  const bool is_dir = (attr & FILE_ATTRIBUTE_DIRECTORY) != 0;
  std::wstring params = is_dir ? L"\"" + path + L"\""
                               : L"/select,\"" + path + L"\"";
  const HINSTANCE launched = ShellExecuteW(nullptr, L"open", L"explorer.exe",
                                           params.c_str(), nullptr, SW_SHOWNORMAL);
  return reinterpret_cast<intptr_t>(launched) > 32;
}

}  // namespace

bool MeshPlatformHandler::WriteClipboard(const std::string& utf8) {
  const bool ok = WriteClipboardText(utf8);
  if (ok) {
    // 自己写进去的内容不要再当成"用户刚复制"推回对端，否则两端来回弹。
    clipboard_seq_.store(GetClipboardSequenceNumber());
  }
  return ok;
}

void MeshPlatformHandler::StartClipboardWatch() {
  if (clipboard_running_.exchange(true)) return;
  clipboard_seq_.store(GetClipboardSequenceNumber());
  clipboard_thread_ = std::thread([this]() { ClipboardLoop(); });
}

void MeshPlatformHandler::StopClipboardWatch() {
  if (!clipboard_running_.exchange(false)) return;
  if (clipboard_thread_.joinable()) clipboard_thread_.join();
}

void MeshPlatformHandler::ClipboardLoop() {
  while (clipboard_running_.load()) {
    Sleep(400);
    if (!clipboard_running_.load()) break;
    const uint32_t seq = GetClipboardSequenceNumber();
    if (seq == 0 || seq == clipboard_seq_.load()) continue;
    auto clip = ReadClipboard();
    auto it = clip.find(flutter::EncodableValue("text"));
    if (it == clip.end()) continue;  // 图片 / 文件等非文本内容不推
    const auto* text = std::get_if<std::string>(&it->second);
    if (text == nullptr || text->empty()) continue;
    clipboard_seq_.store(seq);
    auto channel = channel_.get();
    if (channel == nullptr) continue;
    flutter::EncodableMap payload;
    payload.emplace("timestamp", clip.at(flutter::EncodableValue("timestamp")));
    payload.emplace("text", *text);
    channel->InvokeMethod("onClipboardChanged",
                          std::make_unique<flutter::EncodableValue>(payload));
  }
}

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
  if (method == "getHardwareInfo") {
    result->Success(ReadHardwareInfo());
    return;
  }
  if (method == "getDiagnosticEnv") {
    result->Success(ReadDiagnosticEnv());
    return;
  }
  if (method == "exportDiagnosticLog") {
    std::string text;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("text"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) text = *s;
      }
    }
    std::string path;
    if (ExportDiagnosticLog(text, path)) {
      result->Success(flutter::EncodableValue(path));
    } else {
      result->Success(flutter::EncodableValue());
    }
    return;
  }
  if (method == "getClipboard") {
    result->Success(ReadClipboard());
    return;
  }
  if (method == "setClipboard") {
    std::string text;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("text"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) text = *s;
      }
    }
    result->Success(WriteClipboard(text));
    return;
  }
  if (method == "openPath") {
    std::string path;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("path"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
      }
    }
    result->Success(!path.empty() && OpenInExplorer(Utf8ToWide(path)));
    return;
  }
  if (method == "launchInstaller") {
    std::string path;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("path"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) path = *s;
      }
    }
    result->Success(!path.empty() && LaunchInstaller(Utf8ToWide(path)));
    return;
  }
  if (method == "setCloseToTray") {
    // 入参 {"enabled": bool}：关掉后「关闭窗口」就是退出进程。
    bool enabled = true;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      if (auto it = args->find(flutter::EncodableValue("enabled"));
          it != args->end()) {
        if (const auto* flag = std::get_if<bool>(&it->second)) enabled = *flag;
      }
    }
    mesh_tray::close_to_tray() = enabled;
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method == "setEchoCancellation") {
    // 入参 {"enabled": bool, "delayMs": int?}：Windows 侧软件 AEC 的开关与参考延迟。
    bool enabled = true;
    int delay_ms = 0;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      if (auto it = args->find(flutter::EncodableValue("enabled"));
          it != args->end()) {
        if (const auto* flag = std::get_if<bool>(&it->second)) enabled = *flag;
      }
      if (auto it = args->find(flutter::EncodableValue("delayMs"));
          it != args->end()) {
        if (const auto* n = std::get_if<int32_t>(&it->second)) delay_ms = *n;
      }
    }
    {
      std::lock_guard<std::mutex> lock(aec_mutex_);
      aec_enabled_ = enabled;
      if (delay_ms > 0 && delay_ms <= 500) {
        aec_delay_ms_ = delay_ms;
        if (aec_ref_rate_ > 0) aec_.SetDelayMs(aec_delay_ms_, aec_ref_rate_);
      }
      if (!enabled) aec_.Reset();
      aec_skip_reason_.clear();
    }
    // 开关是运行期可见事实：关掉后诊断必须立刻写 disabled，不能还挂着 ok。
    UpdateAecProbe(enabled, false, aec_last_erle_db_.load(),
                   aec_delay_ms_.load(),
                   enabled ? std::string() : std::string("已由设置关闭"));
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method == "setCommandWhitelist") {
    // 入参 {"entries": [{id, label, path, args}]}；Dart 侧持有落盘配置，这里只留运行期副本。
    std::vector<CommandWhitelistEntry> parsed;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      if (auto it = args->find(flutter::EncodableValue("entries"));
          it != args->end()) {
        if (const auto* list = std::get_if<flutter::EncodableList>(&it->second)) {
          for (const auto& raw : *list) {
            const auto* item = std::get_if<flutter::EncodableMap>(&raw);
            if (item == nullptr) continue;
            CommandWhitelistEntry entry;
            auto str = [&](const char* key) -> std::string {
              auto found = item->find(flutter::EncodableValue(key));
              if (found == item->end()) return std::string();
              if (const auto* text = std::get_if<std::string>(&found->second)) {
                return *text;
              }
              return std::string();
            };
            entry.id = str("id");
            entry.label = str("label");
            entry.path = str("path");
            if (auto found = item->find(flutter::EncodableValue("args"));
                found != item->end()) {
              if (const auto* list_args =
                      std::get_if<flutter::EncodableList>(&found->second)) {
                for (const auto& arg : *list_args) {
                  if (const auto* text = std::get_if<std::string>(&arg)) {
                    entry.args.push_back(*text);
                  }
                }
              }
            }
            if (!entry.id.empty()) parsed.push_back(entry);
          }
        }
      }
    }
    {
      std::lock_guard<std::mutex> lock(g_whitelist_mutex);
      g_command_whitelist = std::move(parsed);
    }
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method == "showLocalNotification") {
    // 入参：{"title": "...", "body": "..."}；两端各自决定怎么「弹」。
    std::string title;
    std::string body;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      if (auto it = args->find(flutter::EncodableValue("title"));
          it != args->end()) {
        if (const auto* text = std::get_if<std::string>(&it->second)) {
          title = *text;
        }
      }
      if (auto it = args->find(flutter::EncodableValue("body"));
          it != args->end()) {
        if (const auto* text = std::get_if<std::string>(&it->second)) {
          body = *text;
        }
      }
    }
    if (title.empty() && body.empty()) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    if (title.empty()) title = "DeviceMesh";
    result->Success(flutter::EncodableValue(ShowTrayBalloon(title, body)));
    return;
  }
  if (method == "clipboardWatch") {
    bool enabled = false;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("enabled"));
      if (it != args->end()) {
        if (const auto* b = std::get_if<bool>(&it->second)) enabled = *b;
      }
    }
    if (enabled) {
      StartClipboardWatch();
    } else {
      StopClipboardWatch();
    }
    result->Success(flutter::EncodableMap{
        {"success", true},
        {"watching", ClipboardWatchRunning()},
    });
    return;
  }
  if (method == "setAutoStart") {
    bool enabled = false;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("enabled"));
      if (it != args->end()) {
        if (const auto* b = std::get_if<bool>(&it->second)) enabled = *b;
      }
    }
    std::string message;
    bool ok = SetAutoStart(enabled, message);
    result->Success(flutter::EncodableMap{
        {"success", ok},
        {"errorCode", ok ? "" : "failed"},
        {"message",
         ok ? (enabled ? "已加入开机自启动" : "已取消开机自启动") : message},
    });
    return;
  }
  if (method == "playAudioFrame") {
    // 对端 PCM16 帧经 WASAPI 默认渲染端点外放；入参 spec 声明对端规格，
    // 侧车按它转换到端点混音格式后再写，避免变调 / 噪声。
    const flutter::EncodableValue* payload = nullptr;
    int spec_rate = 0;
    int spec_channels = 0;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("payload"));
      if (it != args->end()) payload = &it->second;
      auto spec_it = args->find(flutter::EncodableValue("spec"));
      if (spec_it != args->end()) {
        if (const auto* spec = std::get_if<flutter::EncodableMap>(&spec_it->second)) {
          spec_rate = ReadEncodableInt(*spec, "sampleRate");
          spec_channels = ReadEncodableInt(*spec, "channels");
        }
      }
    }
    std::string message;
    bool ok = payload != nullptr &&
              PlayAudioFrame(*payload, spec_rate, spec_channels, message);
    result->Success(flutter::EncodableMap{
        {"success", ok},
        {"errorCode", ok ? "" : "unsupported"},
        {"message", ok ? "音频已回放" : message},
    });
    return;
  }
  if (method == "startSystemAudioCapture" || method == "stopSystemAudioCapture" ||
      method == "startMicCapture" || method == "stopMicCapture") {
    // WASAPI loopback 采集系统回放声，后台线程读包经 onAudioFrame 回传 Dart；
    // 启动失败回执 unsupported，不伪造可运行采集。
    const bool starting = method == "startSystemAudioCapture" || method == "startMicCapture";
    if (starting) {
      // source 为 "mic" 采物理麦克风；缺省 / 其余值采 loopback 系统回放声。
      // spec 为会话协商规格，采集侧按它转采样率与声道数。
      std::string source;
      int spec_rate = 0;
      int spec_channels = 0;
      if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto it = args->find(flutter::EncodableValue("source"));
        if (it != args->end()) {
          if (const auto* s = std::get_if<std::string>(&it->second)) source = *s;
        }
        auto spec_it = args->find(flutter::EncodableValue("spec"));
        if (spec_it != args->end()) {
          if (const auto* spec = std::get_if<flutter::EncodableMap>(&spec_it->second)) {
            spec_rate = ReadEncodableInt(*spec, "sampleRate");
            spec_channels = ReadEncodableInt(*spec, "channels");
          }
        }
      }
      std::string message;
      bool ok = StartAudioCapture(source, spec_rate, spec_channels, message);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"errorCode", ok ? "" : "unsupported"},
          {"message", ok ? "音频采集已启动" : message},
      });
    } else {
      StopAudioCapture();
      result->Success(flutter::EncodableMap{{"success", true}});
    }
    return;
  }
  // 渲染端点清单：给 UI 选「声音从哪个音响出来」。读不到就给空列表 + 原因。
  if (method == "listAudioOutputs") {
    std::string message;
    const auto endpoints = ListRenderEndpoints(message);
    flutter::EncodableList list;
    for (const auto& item : endpoints) {
      list.push_back(flutter::EncodableMap{
          {"id", item.id},
          {"name", item.name},
          {"default", item.is_default},
      });
    }
    result->Success(flutter::EncodableMap{
        {"success", endpoints.empty() ? false : true},
        {"message", message},
        {"outputs", list},
    });
    return;
  }

  if (method == "stopSpeakerPlayback") {
    // 释放 WASAPI 回放客户端；重复调用安全，下一会话惰性重建。
    ReleaseAudioRenderer();
    result->Success(flutter::EncodableMap{{"success", true}});
    return;
  }
  // 敏感值加密：走 Windows DPAPI（当前用户账户派生密钥），应用自己不保管密钥。
  // 失败一律回 success:false + 空串，Dart 侧据此回退明文，不丢值。
  if (method == "protectSecret" || method == "unprotectSecret") {
    std::string value;
    if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto it = args->find(flutter::EncodableValue("value"));
      if (it != args->end()) {
        if (const auto* str = std::get_if<std::string>(&it->second)) {
          value = *str;
        }
      }
    }
    if (value.empty()) {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "invalid-arg"},
          {"message", "缺少 value"},
          {"value", std::string()},
      });
      return;
    }
    std::string out;
    std::string error;
    const bool protect = method == "protectSecret";
    const bool ok = protect ? DpapiProtect(value, &out, &error)
                            : DpapiUnprotect(value, &out, &error);
    result->Success(flutter::EncodableMap{
        {"success", ok},
        {"errorCode", ok ? "" : "failed"},
        {"message", ok ? (protect ? std::string("已加密") : std::string("已解密"))
                       : error},
        {"value", ok ? out : std::string()},
    });
    return;
  }

  if (method == "stopVideoRender") {
    // 视频 sink 的帧在 Dart 侧直接 Image.memory 解码显示，原生没有渲染资源可释放；
    // 但入站 H.264 解码器（Media Foundation MFT）必须在这里放掉，否则一条会话
    // 结束后解码器会一直挂到进程退出。
    {
      std::lock_guard<std::mutex> lock(h264_decode_mutex_);
      if (h264_decoder_ != nullptr) {
        h264_decoder_->Stop();
        h264_decoder_.reset();
      }
      h264_decode_error_.clear();
    }
    result->Success(flutter::EncodableMap{
        {"success", true},
        {"message", "视频预览已停止"},
    });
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
    // 「通用视频采集」没有对端约定的语义（摄像头有独立方法），保持 unsupported。
    if (method == "startVideoCapture") {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "unsupported"},
          {"message", "通用视频采集未接入；摄像头请走 startCameraCapture"},
      });
    } else {
      result->Success(flutter::EncodableMap{{"success", true}});
    }
    return;
  }
  if (method == "setCameraControls") {
    // 摄像头硬件控制：曝光按 log2(秒) 的驱动值下发，对焦按设备量程归一。
    // 驱动不提供 IAMCameraControl 时如实回 unsupported（很多内置 / 虚拟摄像头
    // 就是不提供），不假装生效。
    mesh_camera::CameraControlOptions options;
    if (const auto* args =
            std::get_if<flutter::EncodableMap>(call.arguments())) {
      auto bool_of = [&](const char* key, bool fallback) {
        auto it = args->find(flutter::EncodableValue(key));
        if (it == args->end()) return fallback;
        if (const auto* flag = std::get_if<bool>(&it->second)) return *flag;
        return fallback;
      };
      options.auto_exposure = bool_of("autoExposure", true);
      options.auto_focus = bool_of("autoFocus", true);
      auto exposure_it = args->find(flutter::EncodableValue("exposureNs"));
      if (exposure_it != args->end()) {
        double ns = 0;
        if (const auto* i32 = std::get_if<int32_t>(&exposure_it->second)) {
          ns = static_cast<double>(*i32);
        } else if (const auto* i64 =
                       std::get_if<int64_t>(&exposure_it->second)) {
          ns = static_cast<double>(*i64);
        } else if (const auto* f =
                       std::get_if<double>(&exposure_it->second)) {
          ns = *f;
        }
        if (ns > 0) {
          long ms = static_cast<long>(ns / 1000000.0 + 0.5);
          if (ms < 1) ms = 1;
          if (ms > 200) ms = 200;
          options.exposure_ms = static_cast<int>(ms);
        }
      }
      auto focus_it = args->find(flutter::EncodableValue("focusDistance"));
      if (focus_it != args->end()) {
        if (const auto* f = std::get_if<double>(&focus_it->second)) {
          options.focus_dip = *f;
        } else if (const auto* i32 =
                       std::get_if<int32_t>(&focus_it->second)) {
          options.focus_dip = static_cast<double>(*i32);
        }
      }
    }
    std::string detail;
    const bool applied = mesh_camera::SetCameraControls(options, &detail);
    if (applied) {
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"message", detail.empty() ? std::string("摄像头控制已下发") : detail},
      });
    } else {
      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "unsupported"},
          {"message", detail.empty() ? std::string("摄像头硬件控制不可用")
                                     : detail},
      });
    }
    return;
  }
  if (method == "listCameras") {
    // 界面上的「选择摄像头」下拉：只枚举设备名，不启动采集。
    // Media Foundation 未就绪时返回空列表 + 原因，界面显示空态而不是报错。
    std::vector<std::string> names;
    bool ok = true;
    std::string detail;
    HRESULT co = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (SUCCEEDED(co) || co == RPC_E_CHANGED_MODE) {
      names = mesh_camera::ListCameraDevices();
      if (co == S_OK || co == S_FALSE) {
        CoUninitialize();
      }
    } else {
      ok = false;
      detail = "COM 初始化失败，无法枚举摄像头";
    }
    flutter::EncodableList devices;
    for (const auto& name : names) {
      devices.push_back(flutter::EncodableValue(flutter::EncodableMap{
          {"id", flutter::EncodableValue(name)},
          {"label", flutter::EncodableValue(name)},
          {"facing", flutter::EncodableValue(std::string())},
      }));
    }
    result->Success(flutter::EncodableMap{
        {"devices", flutter::EncodableValue(devices)},
        {"detail", flutter::EncodableValue(detail)},
        {"ok", flutter::EncodableValue(ok)},
    });
    return;
  }
  if (method == "startCameraCapture" || method == "stopCameraCapture") {
    // 摄像头 → Media Foundation SourceReader → WIC JPEG → `onVideoFrame`。
    if (method == "startCameraCapture") {
      mesh_camera::CameraCaptureOptions options;
      if (const auto* top = std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto spec_it = top->find(flutter::EncodableValue("spec"));
        if (spec_it != top->end()) {
          if (const auto* spec =
                  std::get_if<flutter::EncodableMap>(&spec_it->second)) {
            auto int_of = [&](const char* key) -> int {
              auto it = spec->find(flutter::EncodableValue(key));
              if (it == spec->end()) return 0;
              if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
                return static_cast<int>(*i32);
              }
              if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
                return static_cast<int>(*i64);
              }
              if (const auto* d = std::get_if<double>(&it->second)) {
                return static_cast<int>(*d);
              }
              return 0;
            };
            const int spec_long = int_of("width") > int_of("height")
                                      ? int_of("width")
                                      : int_of("height");
            if (spec_long > 0) {
              options.max_long_side = spec_long;
            }
            const int fps = int_of("fps");
            if (fps > 0) {
              int interval = 1000 / fps;
              if (interval < 66) interval = 66;
              if (interval > 1000) interval = 1000;
              options.min_interval_ms = interval;
            }
          }
        }
      }

      // 协商成 h264 才让采集层去建编码器；建不起来它自己逐帧回落 JPEG，
      // 每帧带 codec 标签上行，Dart 侧跟着改通道标签。
      options.prefer_h264 = true;
      if (const auto* top = std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto codec_it = top->find(flutter::EncodableValue("codec"));
        if (codec_it != top->end()) {
          const auto* codec = std::get_if<std::string>(&codec_it->second);
          options.prefer_h264 = (codec != nullptr && *codec == "h264");
        }
        // 选定的摄像头：Windows 按设备名匹配（名字比序号稳）。
        auto device_it = top->find(flutter::EncodableValue("deviceName"));
        if (device_it != top->end()) {
          if (const auto* name = std::get_if<std::string>(&device_it->second)) {
            options.device_name = *name;
          }
        }
        auto bitrate_it = top->find(flutter::EncodableValue("bitrate"));
        if (bitrate_it != top->end()) {
          if (const auto* i32 = std::get_if<int32_t>(&bitrate_it->second)) {
            options.h264_bitrate = *i32;
          } else if (const auto* i64 =
                         std::get_if<int64_t>(&bitrate_it->second)) {
            options.h264_bitrate = static_cast<int>(*i64);
          }
        }
      }

      auto channel = channel_.get();
      std::string error;
      const bool started = mesh_camera::StartCameraCapture(
          options,
          [channel](mesh_camera::CameraFrame frame) {
            if (channel == nullptr || frame.data.empty()) return;
            channel->InvokeMethod(
                "onVideoFrame",
                std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
                    {"data", flutter::EncodableValue(frame.data)},
                    {"codec", flutter::EncodableValue(frame.codec)},
                    {"keyframe", flutter::EncodableValue(frame.keyframe)},
                }));
          },
          &error);
      if (!started) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "unsupported"},
            {"message", error.empty() ? std::string("摄像头采集启动失败") : error},
        });
        return;
      }
      const std::string name = mesh_camera::CameraCaptureDeviceName();
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"message", name.empty() ? std::string("摄像头采集已启动")
                                   : ("摄像头采集已启动：" + name)},
      });
      return;
    }
    mesh_camera::StopCameraCapture();
    result->Success(flutter::EncodableMap{{"success", true}});
    return;
  }
  if (method == "startScreenCapture" || method == "stopScreenCapture") {
    // 副屏投屏源：DXGI Desktop Duplication 真采主屏画面，WIC 压 JPEG 后经
    // `onVideoFrame` 上行。分辨率 / 帧率取会话协商规格，长边默认压到 960。
    if (method == "startScreenCapture") {
      mesh_capture::DesktopCaptureOptions options;
      if (const auto* top = std::get_if<flutter::EncodableMap>(call.arguments())) {
        // 多屏与光标：Dart 侧按会话参数传下来，缺省抓第一块屏 + 合成光标。
        auto top_int = [&](const char* key) -> std::optional<int> {
          auto it = top->find(flutter::EncodableValue(key));
          if (it == top->end()) return std::nullopt;
          if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
            return static_cast<int>(*i32);
          }
          if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
            return static_cast<int>(*i64);
          }
          if (const auto* d = std::get_if<double>(&it->second)) {
            return static_cast<int>(*d);
          }
          return std::nullopt;
        };
        if (const auto monitor = top_int("monitorIndex")) {
          options.monitor_index = *monitor;
        }
        auto cursor_it = top->find(flutter::EncodableValue("includeCursor"));
        if (cursor_it != top->end()) {
          if (const auto* b = std::get_if<bool>(&cursor_it->second)) {
            options.include_cursor = *b;
          }
        }

        auto spec_it = top->find(flutter::EncodableValue("spec"));
        if (spec_it != top->end()) {
          if (const auto* spec =
                  std::get_if<flutter::EncodableMap>(&spec_it->second)) {
            auto int_of = [&](const char* key) -> int {
              auto it = spec->find(flutter::EncodableValue(key));
              if (it == spec->end()) return 0;
              if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
                return static_cast<int>(*i32);
              }
              if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
                return static_cast<int>(*i64);
              }
              if (const auto* d = std::get_if<double>(&it->second)) {
                return static_cast<int>(*d);
              }
              return 0;
            };
            const int spec_long = int_of("width") > int_of("height")
                                      ? int_of("width")
                                      : int_of("height");
            if (spec_long > 0) {
              options.max_long_side = spec_long;
            }
            const int fps = int_of("fps");
            if (fps > 0) {
              int interval = 1000 / fps;
              if (interval < 66) interval = 66;
              if (interval > 1000) interval = 1000;
              options.min_interval_ms = interval;
            }
          }
        }
        // 会话协商出的编码：只有对端声明能解 H.264 时 Dart 才会传 h264。
        auto codec_it = top->find(flutter::EncodableValue("codec"));
        if (codec_it != top->end()) {
          if (const auto* name = std::get_if<std::string>(&codec_it->second)) {
            options.prefer_h264 = (*name == "h264");
          }
        }
        if (const auto bitrate = top_int("bitrate")) {
          options.h264_bitrate = *bitrate;
        }
      }

      auto channel = channel_.get();
      std::string error;
      const bool started = mesh_capture::StartDesktopCapture(
          options,
          [channel](mesh_capture::DesktopFrame frame) {
            if (channel == nullptr || frame.data.empty()) return;
            if (frame.codec == "h264") {
              // H.264 必须带编码标签与关键帧标记：接收端要靠它决定走原生
              // 解码，丢包后也要知道从哪个 IDR 开始恢复。
              flutter::EncodableMap payload;
              payload[flutter::EncodableValue("codec")] =
                  flutter::EncodableValue("h264");
              payload[flutter::EncodableValue("keyframe")] =
                  flutter::EncodableValue(frame.keyframe);
              payload[flutter::EncodableValue("data")] =
                  flutter::EncodableValue(std::move(frame.data));
              channel->InvokeMethod(
                  "onVideoFrame",
                  std::make_unique<flutter::EncodableValue>(std::move(payload)));
              return;
            }
            // JPEG 走裸字节数组（StandardMessageCodec 里就是 Uint8List），
            // 比逐字节塞 int 列表省 5 倍编码开销。
            channel->InvokeMethod(
                "onVideoFrame",
                std::make_unique<flutter::EncodableValue>(
                    std::move(frame.data)));
          },
          &error);
      if (!started) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "unsupported"},
            {"message", error.empty() ? std::string("桌面采集启动失败") : error},
        });
        return;
      }
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"codec",
           std::string(mesh_capture::DesktopCaptureH264Active() ? "h264"
                                                                : "mjpeg")},
          {"message",
           std::string("屏幕采集已启动（长边 ") +
               std::to_string(options.max_long_side) + "，" +
               std::to_string(options.min_interval_ms) + "ms 一帧，" +
               (mesh_capture::DesktopCaptureH264Active() ? "H.264 编码"
                                                         : "JPEG 编码") +
               "）"},
      });
      return;
    }
    mesh_capture::StopDesktopCapture();
    result->Success(flutter::EncodableMap{{"success", true}});
    return;
  }
  if (method == "decodeH264Frame") {
    // 入站 H.264 帧：Annex-B → Media Foundation 解码 → NV12 → BGRA → JPEG。
    // 参数取自 call.arguments()（Dart 直接把帧字节扔过来）。
    std::vector<uint8_t> payload;
    if (const auto* bytes =
            std::get_if<std::vector<uint8_t>>(call.arguments())) {
      payload = *bytes;
    }
    if (payload.empty()) {
      result->Success(flutter::EncodableValue());
      return;
    }
    std::vector<uint8_t> jpeg;
    std::string error;
    bool ok = false;
    {
      std::lock_guard<std::mutex> lock(h264_decode_mutex_);
      if (h264_decoder_ == nullptr) {
        h264_decoder_ = std::make_unique<mesh_video::H264Decoder>();
      }
      const int64_t now_ms = static_cast<int64_t>(GetTickCount64());
      ok = h264_decoder_->Decode(payload.data(), payload.size(), now_ms, &jpeg,
                                 &error);
      if (!ok) {
        // 解码器进坏状态就丢掉，下一帧重新用码流里的 SPS/PPS 建。
        h264_decoder_->Stop();
        h264_decoder_.reset();
        h264_decode_error_ = error;
      } else if (!jpeg.empty()) {
        h264_decode_error_.clear();
      }
    }
    if (!ok || jpeg.empty()) {
      // 没画面（解码器攒延迟 / 失败）如实回 null，由 Dart 侧按失败计数处理。
      result->Success(flutter::EncodableValue());
      return;
    }
    result->Success(flutter::EncodableValue(jpeg));
    return;
  }
  if (method == "videoCodecSupport") {
    // 本机原生编解码探测：只有真的能编 / 能解才让 Dart 声明 h264，
    // 不挂假开关。Windows 侧编码走 Media Foundation，解码暂由 Dart 直接显示 JPEG。
    std::string detail;
    const bool encode = mesh_video::H264EncoderAvailable(&detail);
    std::string decode_detail;
    const bool decode = mesh_video::H264DecoderAvailable(&decode_detail);
    if (!decode_detail.empty()) {
      if (!detail.empty()) detail += "；";
      detail += decode_detail;
    }
    {
      std::lock_guard<std::mutex> lock(h264_decode_mutex_);
      if (!h264_decode_error_.empty()) {
        if (!detail.empty()) detail += "；";
        detail += "入站解码最近失败：" + h264_decode_error_;
      }
    }
    flutter::EncodableMap map;
    map[flutter::EncodableValue("encodeH264")] = flutter::EncodableValue(encode);
    map[flutter::EncodableValue("decodeH264")] = flutter::EncodableValue(decode);
    map[flutter::EncodableValue("detail")] = flutter::EncodableValue(detail);
    map[flutter::EncodableValue("captureH264Active")] =
        flutter::EncodableValue(mesh_capture::DesktopCaptureH264Active());
    map[flutter::EncodableValue("captureH264Status")] =
        flutter::EncodableValue(mesh_capture::DesktopCaptureH264Status());
    result->Success(map);
    return;
  }
  if (method == "audioAacSupport") {
    // 只有编码器与解码器都真的建得起来，才让 Dart 声明 aac——半条链路声明了
    // 只会变成「对端发过来的声音听不到」。
    std::string encode_detail;
    const bool encode = mesh_audio::AacEncoderAvailable(&encode_detail);
    std::string decode_detail;
    const bool decode = mesh_audio::AacDecoderAvailable(&decode_detail);
    std::string detail = encode_detail;
    if (!decode_detail.empty()) {
      if (!detail.empty()) detail += "；";
      detail += decode_detail;
    }
    {
      std::lock_guard<std::mutex> lock(aac_mutex_);
      if (!aac_encode_error_.empty()) {
        if (!detail.empty()) detail += "；";
        detail += "最近编码失败：" + aac_encode_error_;
      }
      if (!aac_decode_error_.empty()) {
        if (!detail.empty()) detail += "；";
        detail += "最近解码失败：" + aac_decode_error_;
      }
    }
    flutter::EncodableMap map;
    map[flutter::EncodableValue("encodeAac")] = flutter::EncodableValue(encode);
    map[flutter::EncodableValue("decodeAac")] = flutter::EncodableValue(decode);
    map[flutter::EncodableValue("detail")] = flutter::EncodableValue(detail);
    result->Success(map);
    return;
  }
  if (method == "audioAacEncode") {
    // 入参：{"payload": PCM16 字节, "sampleRate": 48000, "channels": 2, "bitrate": 128000}
    const flutter::EncodableMap* args = nullptr;
    if (const auto* raw = call.arguments()) {
      args = std::get_if<flutter::EncodableMap>(raw);
    }
    const std::vector<uint8_t>* pcm = nullptr;
    int sample_rate = 48000;
    int channels = 2;
    int bitrate = 0;
    if (args != nullptr) {
      if (auto it = args->find(flutter::EncodableValue("payload"));
          it != args->end()) {
        pcm = std::get_if<std::vector<uint8_t>>(&it->second);
      }
      auto read_int = [&](const char* key, int* out) {
        auto it = args->find(flutter::EncodableValue(key));
        if (it == args->end()) return;
        if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
          *out = *i32;
        } else if (const auto* i64 = std::get_if<int64_t>(&it->second)) {
          *out = static_cast<int>(*i64);
        }
      };
      read_int("sampleRate", &sample_rate);
      read_int("channels", &channels);
      read_int("bitrate", &bitrate);
    }
    if (pcm == nullptr || pcm->empty()) {
      result->Success(flutter::EncodableValue());
      return;
    }

    std::lock_guard<std::mutex> lock(aac_mutex_);
    if (aac_encoder_ == nullptr || aac_encoder_rate_ != sample_rate ||
        aac_encoder_channels_ != channels) {
      auto encoder = std::make_unique<mesh_audio::AacEncoder>();
      std::string error;
      if (!encoder->Start(sample_rate, channels, bitrate, &error)) {
        aac_encode_error_ = error;
        result->Success(flutter::EncodableValue());
        return;
      }
      aac_encoder_ = std::move(encoder);
      aac_encoder_rate_ = sample_rate;
      aac_encoder_channels_ = channels;
      aac_encode_error_.clear();
    }
    std::vector<uint8_t> adts;
    std::string error;
    if (!aac_encoder_->Encode(pcm->data(), pcm->size(), &adts, &error)) {
      aac_encode_error_ = error;
      // 编码器坏了就丢掉，下一次调用重新建；这一帧如实回空，不装作发过了。
      aac_encoder_.reset();
      aac_encoder_rate_ = 0;
      aac_encoder_channels_ = 0;
      result->Success(flutter::EncodableValue());
      return;
    }
    if (adts.empty()) {
      // 还没凑满一帧：正常情况，回空让上层继续攒。
      result->Success(flutter::EncodableValue());
      return;
    }
    aac_encode_error_.clear();
    result->Success(flutter::EncodableValue(adts));
    return;
  }
  if (method == "audioAacEncodeReset") {
    std::lock_guard<std::mutex> lock(aac_mutex_);
    aac_encoder_.reset();
    aac_encoder_rate_ = 0;
    aac_encoder_channels_ = 0;
    result->Success(flutter::EncodableValue());
    return;
  }
  if (method == "audioAacDecode") {
    const flutter::EncodableMap* args = nullptr;
    if (const auto* raw = call.arguments()) {
      args = std::get_if<flutter::EncodableMap>(raw);
    }
    const std::vector<uint8_t>* adts = nullptr;
    if (args != nullptr) {
      if (auto it = args->find(flutter::EncodableValue("payload"));
          it != args->end()) {
        adts = std::get_if<std::vector<uint8_t>>(&it->second);
      }
    }
    if (adts == nullptr || adts->empty()) {
      result->Success(flutter::EncodableValue());
      return;
    }

    std::lock_guard<std::mutex> lock(aac_mutex_);
    if (aac_decoder_ == nullptr) {
      aac_decoder_ = std::make_unique<mesh_audio::AacDecoder>();
    }
    int sample_rate = 0;
    int channels = 0;
    std::vector<uint8_t> pcm;
    std::string error;
    if (!aac_decoder_->Decode(adts->data(), adts->size(), &sample_rate, &channels,
                              &pcm, &error)) {
      aac_decode_error_ = error;
      aac_decoder_->Reset();
      result->Success(flutter::EncodableValue());
      return;
    }
    aac_decode_error_.clear();
    if (pcm.empty()) {
      // 解码器刚建起来还在攒数据：回空，上层这帧不出声但不报错。
      result->Success(flutter::EncodableValue());
      return;
    }
    flutter::EncodableMap map;
    map[flutter::EncodableValue("pcm")] = flutter::EncodableValue(pcm);
    map[flutter::EncodableValue("sampleRate")] =
        flutter::EncodableValue(sample_rate);
    map[flutter::EncodableValue("channels")] = flutter::EncodableValue(channels);
    result->Success(map);
    return;
  }
  if (method == "audioAacDecodeReset") {
    std::lock_guard<std::mutex> lock(aac_mutex_);
    if (aac_decoder_ != nullptr) aac_decoder_->Reset();
    result->Success(flutter::EncodableValue());
    return;
  }
  if (method == "requestKeyFrame") {
    result->Success(flutter::EncodableMap{
        {"success", mesh_capture::RequestDesktopCaptureKeyFrame()}});
    return;
  }
  if (method == "executeCommand") {
    // 入参：{"command": 命令名, "args": {...}}。命令名取自 Dart 侧下发的 DeviceCommand.name。
    std::string command;
    const flutter::EncodableMap* args_map = nullptr;
    const flutter::EncodableValue* arguments = call.arguments();
    if (arguments != nullptr) {
      if (const auto* top = std::get_if<flutter::EncodableMap>(arguments)) {
        if (auto it = top->find(flutter::EncodableValue("command")); it != top->end()) {
          if (const auto* name = std::get_if<std::string>(&it->second)) {
            command = *name;
          }
        }
        if (auto it = top->find(flutter::EncodableValue("args")); it != top->end()) {
          args_map = std::get_if<flutter::EncodableMap>(&it->second);
        }
      }
    }

    // 从参数表取数值；缺失返回 -1。Dart 小整数经标准编解码为 int32_t，
    // 需与 int64_t / double 一并兼容，否则音量（int）会被误判为缺参。
    // 与 numericArg 成对使用：先判断键在不在且确实是数字，避免把「缺参数」
    // 当成 0 处理（pointerMove 的绝对定位一旦把缺失的 x 当 0，指针会飞到左上角）。
    auto hasNumericArg = [&](const char* key) -> bool {
      if (args_map == nullptr) return false;
      auto it = args_map->find(flutter::EncodableValue(key));
      if (it == args_map->end()) return false;
      return std::holds_alternative<double>(it->second) ||
             std::holds_alternative<int64_t>(it->second) ||
             std::holds_alternative<int32_t>(it->second);
    };
    auto numericArg = [&](const char* key) -> double {
      if (args_map == nullptr) return -1;
      auto it = args_map->find(flutter::EncodableValue(key));
      if (it == args_map->end()) return -1;
      if (const auto* n = std::get_if<double>(&it->second)) return *n;
      if (const auto* i = std::get_if<int64_t>(&it->second)) {
        return static_cast<double>(*i);
      }
      if (const auto* i32 = std::get_if<int32_t>(&it->second)) {
        return static_cast<double>(*i32);
      }
      return -1;
    };
    auto stringArg = [&](const char* key) -> std::string {
      if (args_map == nullptr) return "";
      auto it = args_map->find(flutter::EncodableValue(key));
      if (it == args_map->end()) return "";
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
      return "";
    };
    auto boolArg = [&](const char* key, bool fallback) -> bool {
      if (args_map == nullptr) return fallback;
      auto it = args_map->find(flutter::EncodableValue(key));
      if (it == args_map->end()) return fallback;
      if (const auto* b = std::get_if<bool>(&it->second)) return *b;
      return fallback;
    };

    if (command == "volumeSet") {
      double volume_pct = numericArg("volume");
      if (volume_pct < 0) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "缺少 volume 参数"},
        });
        return;
      }
      volume_pct = volume_pct < 0 ? 0 : volume_pct > 100 ? 100 : volume_pct;
      std::string message;
      if (SetMasterVolume(volume_pct / 100.0, message)) {
        // 回执带回「设置后真实读回」的音量：发送端可立刻刷新界面，
        // 不用等下一轮遥测（那要 5 秒）。
        double applied = volume_pct;
        if (auto scalar = GetMasterVolumeScalar()) {
          applied = *scalar * 100.0;
        }
        result->Success(flutter::EncodableMap{
            {"success", true},
            {"message", "音量已调整"},
            {"data", flutter::EncodableMap{{"volume", applied}}},
        });
      } else {
        result->Success(flutter::EncodableMap{
            {"success", false}, {"errorCode", "failed"}, {"message", message}});
      }
      return;
    }

    // 外设会话起停：对端请求把本机喇叭 / 麦克风当成它的输出或输入。
    // 这里做「能力闸门 + 端点预热」——真实帧流由媒体通道承载（喇叭 sink 走
    // playAudioFrame，喇叭 / 麦克风 source 走 startSystemAudioCapture 等原生
    // 方法），但闸门必须真校验端点，否则用户点了没反应却看不到原因。
    if (command == "peripheralStart") {
      const std::string role = stringArg("peripheral");
      std::string direction = stringArg("direction");
      if (direction.empty()) direction = "sink";
      if (role != "speaker" && role != "microphone" && role != "camera" &&
          role != "radio" && role != "extendedScreen") {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "外设类型需为 speaker / microphone / camera / radio / extendedScreen"},
        });
        return;
      }
      if (direction != "source" && direction != "sink") {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "方向需为 source / sink"},
        });
        return;
      }
      // 摄像头 / 副屏（投屏）采集已落地（见 camera_capture.cpp / desktop_capture.cpp），
      // 闸门不能再回 unsupported，否则用户一按就被拦在「管线尚未接入」。
      // 收音机仍无 Windows 侧实现。
      if (role == "radio") {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "unsupported"},
            {"message", "Windows 侧收音机管线尚未接入"},
        });
        return;
      }
      if (role == "camera" || role == "extendedScreen") {
        if (direction == "sink") {
          // 下行视频由 Dart 侧直接解码显示，本机无需预热原生渲染端点。
          result->Success(flutter::EncodableMap{
              {"success", true},
              {"message", role == "camera"
                              ? "摄像头下行已就绪，等待对端推流（本机直接预览）"
                              : "副屏下行已就绪，等待对端推流（本机直接预览）"},
          });
          return;
        }
        std::string message = role == "camera"
                                  ? "摄像头上行已就绪（对端同意后由 Media Foundation 采集）"
                                  : "屏幕上行已就绪（对端同意后由桌面复制采集）";
        result->Success(flutter::EncodableMap{
            {"success", true}, {"message", message}});
        return;
      }
      std::string message;
      bool ready = false;
      if ((role == "speaker" || role == "microphone") && direction == "sink") {
        // 下行：预热 WASAPI 渲染端点，端点不可用当场报错。
        ready = EnsureAudioRenderer(message);
        if (ready) {
          message = role == "microphone"
                        ? "本机输出已就绪，对端麦克风声音将从这里播放"
                        : "本机喇叭已就绪，等待对端推流";
        }
      } else {
        // 上行：确认采集端点存在；真采集在对端同意后由 startSystemAudioCapture 启动。
        ready = HasDefaultAudioEndpoint(role == "microphone", message);
        if (ready) message = "本机采集端点已就绪，等待对端同意后开始上行";
      }
      result->Success(flutter::EncodableMap{
          {"success", ready},
          {"errorCode", ready ? "" : "failed"},
          {"message", message},
      });
      return;
    }

    if (command == "peripheralStop") {
      // 停止时把手上的音视频资源一并还回去；重复调用安全。
      StopAudioCapture();
      ReleaseAudioRenderer();
      result->Success(flutter::EncodableMap{
          {"success", true}, {"message", "外设串流已停止"}});
      return;
    }

    if (command == "displayBrightnessSet") {
      double brightness = numericArg("brightness");
      if (brightness < 0) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "缺少 brightness 参数"},
        });
        return;
      }
      brightness = brightness < 0 ? 0 : brightness > 1 ? 1 : brightness;
      int percent = static_cast<int>(brightness * 100.0 + 0.5);
      std::string message;
      if (SetScreenBrightness(percent, message)) {
        // 回执只报「实际生效」的值：伽马兜底 / 硬件换算都可能把 40% 落成 39%，
        // 报回去的数要和屏幕上真的一样。
        // 与遥测同口径：0-100 的百分比，发送端不用再换算。
        double applied = static_cast<double>(percent);
        if (auto current = GetCurrentBrightnessPercent()) {
          applied = static_cast<double>(*current);
        }
        result->Success(flutter::EncodableMap{
            {"success", true},
            {"message", "亮度已调整"},
            {"data", flutter::EncodableMap{{"brightness", applied}}},
        });
      } else {
        // 设备不暴露软件亮度接口（台式机 / 外接显示器常见），回 unsupported。
        result->Success(flutter::EncodableMap{
            {"success", false}, {"errorCode", "unsupported"}, {"message", message}});
      }
      return;
    }

    // 指针（鼠标）注入：相对位移模型，手机触摸板 → 电脑鼠标。
    if (command == "pointerMove") {
      // 两个模型共存：带 x/y（0–1 归一化）走绝对定位——手机上看电脑投屏点哪
      // 指哪；只带 dx/dy 走相对位移——触控板模式。
      if (hasNumericArg("x") && hasNumericArg("y")) {
        const bool ok =
            MovePointerToUnit(numericArg("x"), numericArg("y"));
        result->Success(flutter::EncodableMap{
            {"success", ok},
            {"errorCode", ok ? "" : "unsupported"},
            {"message", ok ? "指针已定位" : "定位指针失败"}});
        return;
      }
      int dx = static_cast<int>(numericArg("dx"));
      int dy = static_cast<int>(numericArg("dy"));
      bool ok = MovePointerBy(dx, dy);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"message", ok ? "指针已移动" : "移动指针失败"}});
      return;
    }
    if (command == "pointerTap") {
      std::string button = stringArg("button");
      bool doubleTap = boolArg("doubleTap", false);
      bool ok = ClickPointer(button, doubleTap);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"errorCode", ok ? "" : "invalid-arg"},
          {"message", ok ? "已点击" : "点击按键无效"}});
      return;
    }
    if (command == "pointerScroll") {
      int dx = static_cast<int>(numericArg("dx"));
      int dy = static_cast<int>(numericArg("dy"));
      bool ok = ScrollPointer(dx, dy);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"message", ok ? "已滚动" : "滚动失败"}});
      return;
    }
    if (command == "pointerDrag") {
      std::string button = stringArg("button");
      std::string phase = stringArg("phase");
      if (hasNumericArg("x") && hasNumericArg("y")) {
        // 绝对拖拽：先定位再按下 / 抬起，等于在远端画面上「按住拖着走」。
        MovePointerToUnit(numericArg("x"), numericArg("y"));
        bool ok = true;
        if (phase == "start") {
          ok = DragPointer(button, "start", 0, 0);
        } else if (phase == "end") {
          ok = DragPointer(button, "end", 0, 0);
        } else if (phase != "move") {
          ok = false;
        }
        result->Success(flutter::EncodableMap{
            {"success", ok},
            {"errorCode", ok ? "" : "invalid-arg"},
            {"message", ok ? "拖拽进行中" : "拖拽指令无效"}});
        return;
      }
      int dx = static_cast<int>(numericArg("dx"));
      int dy = static_cast<int>(numericArg("dy"));
      bool ok = DragPointer(button, phase, dx, dy);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"errorCode", ok ? "" : "invalid-arg"},
          {"message", ok ? "拖拽进行中" : "拖拽指令无效"}});
      return;
    }

    // 全局组合快捷键：经 SendInput 注入修饰键 + 主键（Ctrl/Alt/Shift/Win）。
    if (command == "sendShortcut") {
      std::string key;
      bool ctrl = false, alt = false, shift = false, meta = false;
      const flutter::EncodableMap* chord = nullptr;
      if (args_map != nullptr) {
        auto cit = args_map->find(flutter::EncodableValue("chord"));
        if (cit != args_map->end()) {
          chord = std::get_if<flutter::EncodableMap>(&cit->second);
        }
      }
      if (chord != nullptr) {
        auto chordStr = [&](const char* k) -> std::string {
          auto i = chord->find(flutter::EncodableValue(k));
          if (i != chord->end()) {
            if (const auto* s = std::get_if<std::string>(&i->second)) return *s;
          }
          return "";
        };
        auto chordBool = [&](const char* k) -> bool {
          auto i = chord->find(flutter::EncodableValue(k));
          if (i != chord->end()) {
            if (const auto* b = std::get_if<bool>(&i->second)) return *b;
          }
          return false;
        };
        key = chordStr("key");
        ctrl = chordBool("ctrl");
        alt = chordBool("alt");
        shift = chordBool("shift");
        meta = chordBool("meta");
      } else {
        key = stringArg("key");
      }
      std::string shortcutMessage;
      bool ok = SendShortcut(ctrl, alt, shift, meta, key, shortcutMessage);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"errorCode", ok ? "" : "invalid-arg"},
          {"message", ok ? "快捷键已发送" : shortcutMessage}});
      return;
    }

    // 快捷动作：用户在面板上自定义的一键操作，按 kind 分派。
    // 之前只有协议与 UI，两端侧车都没实现——点了必然 unsupported。
    if (command == "runQuickAction") {
      const std::string kind = stringArg("kind");
      const std::string target = stringArg("target");
      if (kind.empty() && target.empty()) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "快捷动作缺少类型与目标"},
        });
        return;
      }

      if (kind == "shortcut") {
        // 组合键复用 sendShortcut 同一条注入路径，避免两套按键实现漂移。
        std::string key;
        bool ctrl = false, alt = false, shift = false, meta = false;
        const flutter::EncodableMap* chord = nullptr;
        if (args_map != nullptr) {
          auto cit = args_map->find(flutter::EncodableValue("shortcut"));
          if (cit != args_map->end()) {
            chord = std::get_if<flutter::EncodableMap>(&cit->second);
          }
        }
        if (chord != nullptr) {
          auto chordStr = [&](const char* k) -> std::string {
            auto i = chord->find(flutter::EncodableValue(k));
            if (i != chord->end()) {
              if (const auto* v = std::get_if<std::string>(&i->second)) {
                return *v;
              }
            }
            return "";
          };
          auto chordBool = [&](const char* k) -> bool {
            auto i = chord->find(flutter::EncodableValue(k));
            if (i != chord->end()) {
              if (const auto* v = std::get_if<bool>(&i->second)) return *v;
            }
            return false;
          };
          key = chordStr("key");
          ctrl = chordBool("ctrl");
          alt = chordBool("alt");
          shift = chordBool("shift");
          meta = chordBool("meta");
        }
        std::string message;
        const bool ok = SendShortcut(ctrl, alt, shift, meta, key, message);
        result->Success(flutter::EncodableMap{
            {"success", ok},
            {"errorCode", ok ? "" : "invalid-arg"},
            {"message", ok ? "快捷动作已执行" : message},
        });
        return;
      }

      if (kind == "launchApp" || kind == "openUrl") {
        std::string error;
        const bool ok = OpenByShell(Utf8ToWide(target), error);
        result->Success(flutter::EncodableMap{
            {"success", ok},
            {"errorCode", ok ? "" : "native-failed"},
            {"message", ok ? "已交给系统打开" : error},
        });
        return;
      }

      if (kind == "runCommand") {
        // target 只当「白名单条目 id」用：路径与参数一律取本机配置，
        // 对端永远没法把任意命令塞进来。
        std::string message;
        const bool ok = RunWhitelistedCommand(target, message);
        result->Success(flutter::EncodableMap{
            {"success", ok},
            {"errorCode", ok ? "" : "native-failed"},
            {"message", message},
        });
        return;
      }

      result->Success(flutter::EncodableMap{
          {"success", false},
          {"errorCode", "invalid-arg"},
          {"message", "未知的快捷动作类型：" + kind},
      });
      return;
    }

    // 向当前前台窗口注入一段文本（IME 安全，不走按键映射）。
    // 画质热调：接收端按链路状况下发，采集循环下一帧即生效。
    // 对端来问「你有哪些音响」：回执带上端点清单（ack 的 data 字段）。
    if (command == "audioOutputList") {
      std::string message;
      const auto endpoints = ListRenderEndpoints(message);
      flutter::EncodableList list;
      for (const auto& item : endpoints) {
        list.push_back(flutter::EncodableMap{
            {"id", item.id},
            {"name", item.name},
            {"default", item.is_default},
        });
      }
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"message", endpoints.empty() ? message : std::string()},
          {"data", flutter::EncodableMap{{"outputs", list}}},
      });
      return;
    }

    // 声音落到哪个音响：写入端点 ID 并重建渲染器，下一帧就从新端点出声；
    // 空串表示跟随系统默认端点。设备不存在时回落默认端点并写明原因。
    if (command == "audioOutputSet") {
      const std::string device_id = stringArg("deviceId");
      if (args_map == nullptr ||
          args_map->find(flutter::EncodableValue("deviceId")) == args_map->end()) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "缺少 deviceId"},
        });
        return;
      }
      {
        std::lock_guard<std::mutex> lock(audio_device_mutex_);
        audio_device_id_ = device_id;
      }
      ReleaseAudioRenderer();
      if (device_id.empty()) {
        result->Success(flutter::EncodableMap{
            {"success", true}, {"message", "已改回系统默认输出"}});
        return;
      }
      std::string message;
      const auto endpoints = ListRenderEndpoints(message);
      const bool exists = std::any_of(
          endpoints.begin(), endpoints.end(),
          [&](const RenderEndpointInfo& e) { return e.id == device_id; });
      result->Success(flutter::EncodableMap{
          {"success", exists},
          {"errorCode", exists ? "" : "invalid-arg"},
          {"message", exists ? "输出已切换到指定音响" : "该端点当前不存在，已回落默认端点"},
      });
      return;
    }

    if (command == "videoQualitySet") {
      const double quality = numericArg("quality");
      const double max_fps = numericArg("maxFps");
      // 只求关键帧（接收端解不出来了）：不新建命令，靠这个参数复用同一条
      // 命令，老版本收到多余参数会忽略，不会整条拒收。
      const bool force_key_frame = boolArg("forceKeyFrame", false);
      if (!hasNumericArg("quality") && !hasNumericArg("maxFps")) {
        if (force_key_frame) {
          // 屏幕与摄像头两路各自独立：哪一路在编 H.264 就给哪一路补 IDR。
          const bool screen_ok = mesh_capture::RequestDesktopCaptureKeyFrame();
          const bool camera_ok = mesh_camera::RequestCameraKeyFrame();
          const bool ok = screen_ok || camera_ok;
          result->Success(flutter::EncodableMap{
              {"success", ok},
              {"message", ok ? std::string("已请求关键帧")
                             : std::string("当前没有在跑的 H.264 编码器")}});
          return;
        }
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "缺少 quality / maxFps"}});
        return;
      }
      int interval = 0;
      if (hasNumericArg("maxFps") && max_fps > 0) {
        interval = static_cast<int>(1000.0 / max_fps);
      }
      const int q = hasNumericArg("quality") ? static_cast<int>(quality) : 0;
      mesh_capture::SetDesktopCaptureQuality(q, interval);
      mesh_camera::SetCameraCaptureQuality(q, interval);
      if (force_key_frame) {
        mesh_capture::RequestDesktopCaptureKeyFrame();
        mesh_camera::RequestCameraKeyFrame();
      }
      result->Success(flutter::EncodableMap{
          {"success", true},
          {"quality", q},
          {"intervalMs", interval},
          {"forceKeyFrame", force_key_frame},
          {"message", "画质已更新"}});
      return;
    }

    if (command == "keyText") {
      const std::string text = stringArg("text");
      if (text.empty()) {
        result->Success(flutter::EncodableMap{
            {"success", false},
            {"errorCode", "invalid-arg"},
            {"message", "输入文本不能为空"}});
        return;
      }
      std::string textMessage;
      const bool ok = SendUnicodeText(text, textMessage);
      result->Success(flutter::EncodableMap{
          {"success", ok},
          {"errorCode", ok ? "" : "invalid-arg"},
          {"message", ok ? "文本已输入" : textMessage}});
      return;
    }

    // 会话 / 电源：这些是 Windows 侧真正能做的系统级动作，失败原因原样回给用户
    // （最常见的是策略组禁用了关机特权，或者被 UAC 拦下）。
    if (command == "systemLock" || command == "systemSleep" ||
        command == "systemRestart" || command == "systemLogoff") {
      std::string session_error;
      bool session_ok = false;
      std::string session_message;
      if (command == "systemLock") {
        session_ok = LockWorkstationSession(session_error);
        session_message = "已锁屏";
      } else if (command == "systemSleep") {
        session_ok = SuspendWorkstation(session_error);
        session_message = "已进入休眠";
      } else if (command == "systemRestart") {
        session_ok = RestartWorkstation(session_error);
        session_message = "已请求重启";
      } else {
        session_ok = LogoffWorkstation(session_error);
        session_message = "已注销当前用户";
      }
      result->Success(flutter::EncodableMap{
          {"success", session_ok},
          {"errorCode", session_ok ? "" : "native-failed"},
          {"message", session_ok ? session_message : session_error}});
      return;
    }
    if (command == "displayPower") {
      const bool always_on = boolArg("on", false);
      std::string display_error;
      const bool display_ok = SetMonitorPowerState(always_on, display_error);
      result->Success(flutter::EncodableMap{
          {"success", display_ok},
          {"errorCode", display_ok ? "" : "native-failed"},
          {"message",
           display_ok ? (always_on ? "已点亮显示器" : "已熄灭显示器")
                      : display_error}});
      return;
    }

    // 系统媒体键（播放/暂停、切歌、停止、静音切换）。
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

flutter::EncodableValue MeshPlatformHandler::ReadDiagnosticEnv() {
  flutter::EncodableMap out;
  out.emplace("platform", flutter::EncodableValue("windows"));

  // 系统版本号走 WMI Win32_OperatingSystem 补齐；此处先用 kernel32
  // 已链接的 GetSystemInfo 给出处理器架构，避免引入 ntdll 未解析符号。
  SYSTEM_INFO system_info{};
  GetSystemInfo(&system_info);
  out.emplace("processorArchitecture",
              static_cast<int64_t>(system_info.wProcessorArchitecture));

  // 诊断暗门：本机各原生接口的实测探测结果（ok / empty / error + 取值 / 备注）。
  out.emplace("probes", flutter::EncodableValue(
                            BuildDiagnosticProbes(&gpu_telemetry_,
                                                  ClipboardWatchRunning())));

  return flutter::EncodableValue(std::move(out));
}

bool MeshPlatformHandler::ExportDiagnosticLog(const std::string& text,
                                              std::string& out_path) {
  WCHAR temp_dir[MAX_PATH]{};
  if (GetTempPathW(MAX_PATH, temp_dir) == 0) return false;

  WCHAR full[MAX_PATH]{};
  swprintf_s(full, MAX_PATH, L"%sdiagnostic-%lld.txt", temp_dir,
             static_cast<long long>(GetTickCount64()));

  HANDLE file = CreateFileW(full, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                             FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;

  const DWORD size = static_cast<DWORD>(text.size());
  DWORD written = 0;
  BOOL ok = WriteFile(file, size == 0 ? "" : text.data(), size, &written,
                       nullptr);
  CloseHandle(file);
  if (!ok || written != size) return false;

  out_path = WideToUtf8(full);
  return true;
}

// 网络上下行速率（KB/s）。经 IP Helper GetIfTable 累加各物理 / 无线接口的
// IP 字节计数（排除回环），与上次采样差值除以时间间隔换算；首次无基线或
// 间隔过短不上报，计数回退（接口重置）时跳过本次，不产生负速率。
flutter::EncodableMap MeshPlatformHandler::NetworkThroughput() {
  flutter::EncodableMap result;

  IfTableSnapshot snap = CollectIfTable();
  if (snap.error != NO_ERROR) return result;

  long long in_octets = snap.inOctets;
  long long out_octets = snap.outOctets;

  const auto now = std::chrono::steady_clock::now();
  std::lock_guard<std::mutex> lock(net_mutex_);
  const bool hasBaseline =
      last_net_time_ != std::chrono::steady_clock::time_point{} &&
      last_in_octets_ > 0;
  if (hasBaseline) {
    const double secs =
        std::chrono::duration<double>(now - last_net_time_).count();
    const long long din = in_octets - last_in_octets_;
    const long long dout = out_octets - last_out_octets_;
    if (secs > 0.05 && din >= 0 && dout >= 0) {
      result.emplace("network.down", static_cast<double>(din / 1024.0 / secs));
      result.emplace("network.up", static_cast<double>(dout / 1024.0 / secs));
    }
  }
  last_in_octets_ = in_octets;
  last_out_octets_ = out_octets;
  last_net_time_ = now;
  return result;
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

  // 当前主音量（0-100）：默认渲染端点标量 ×100；端点不可用不上报该键。
  if (auto volume = GetMasterVolumeScalar()) {
    telemetry.emplace("audio.volume", static_cast<double>(*volume * 100.0));
  }

  // 当前屏幕亮度（0-100）：WMI 首条实例 CurrentBrightness；不暴露则不上报。
  if (auto brightness = GetCurrentBrightnessPercent()) {
    telemetry.emplace("display.brightness", static_cast<double>(*brightness));
  }

  // 温度 / 风扇：ACPI 热区与 Win32_Fan；标准 WMI 读不到则对应键不上报。
  for (const auto& kv : ThermalZoneTemperatures()) {
    telemetry.emplace(kv.first, kv.second);
  }
  for (const auto& kv : FanSpeeds()) {
    telemetry.emplace(kv.first, kv.second);
  }
  for (const auto& kv : CurrentCpuClock()) {
    telemetry.emplace(kv.first, kv.second);
  }
  for (const auto& kv : NetworkThroughput()) {
    telemetry.emplace(kv.first, kv.second);
  }

  // GPU：占用/显存走 PDH GPU Engine 计数器（NVIDIA/AMD/Intel 通用），
  // 温度/功耗走 NVML（仅 NVIDIA 驱动提供）。读不到就不上报对应键。
  const mesh_gpu::GpuSnapshot gpu = gpu_telemetry_.Read();
  if (gpu.usage_percent.has_value()) {
    telemetry.emplace("gpu.usage", *gpu.usage_percent);
  }
  if (gpu.memory_used_mb.has_value()) {
    telemetry.emplace("gpu.memory", *gpu.memory_used_mb);
  }
  if (gpu.temperature_c.has_value()) {
    telemetry.emplace("gpu.temperature", *gpu.temperature_c);
  }
  if (gpu.power_w.has_value()) {
    telemetry.emplace("gpu.power", *gpu.power_w);
  }

  // 开机以来运行时长（ms）：kernel32 GetTickCount64，含系统休眠后的 ticks 口径。
  telemetry.emplace("system.uptime", static_cast<int64_t>(GetTickCount64()));

  telemetry.emplace("processes", flutter::EncodableValue(std::move(ProcessList())));

  return flutter::EncodableValue(std::move(telemetry));
}

flutter::EncodableValue MeshPlatformHandler::ReadHardwareInfo() {
  flutter::EncodableMap out;

  IWbemLocator* locator = nullptr;
  HRESULT hr = CoCreateInstance(CLSID_WbemLocator, nullptr, CLSCTX_ALL,
                                IID_IWbemLocator,
                                reinterpret_cast<void**>(&locator));
  if (locator != nullptr) {
    IWbemServices* services = nullptr;
    hr = locator->ConnectServer(_bstr_t(L"root\\cimv2"), nullptr, nullptr,
                                nullptr, 0, nullptr, nullptr, &services);
    if (SUCCEEDED(hr) && services != nullptr) {
      CoSetProxyBlanket(services, RPC_C_AUTHN_WINNT, RPC_C_AUTHZ_NONE, nullptr,
                        RPC_C_AUTHN_LEVEL_CALL, RPC_C_IMP_LEVEL_IMPERSONATE,
                        nullptr, EOAC_NONE);

      // CPU：桌面通常单插槽，首条实例作为本机处理器。
      ForEachWmiInstance(services, L"SELECT * FROM Win32_Processor",
                         [&](IWbemClassObject* c) {
        flutter::EncodableMap cpu;
        cpu.emplace("modelName", WmiPropString(c, L"Name"));
        cpu.emplace("physicalCores",
                    static_cast<int64_t>(WmiPropInt(c, L"NumberOfCores")));
        cpu.emplace("logicalThreads",
                    static_cast<int64_t>(WmiPropInt(c, L"NumberOfLogicalProcessors")));
        cpu.emplace("maxClockMhz",
                    static_cast<int64_t>(WmiPropInt(c, L"MaxClockSpeed")));
        cpu.emplace("architecture", WmiPropString(c, L"Architecture"));
        out.emplace("cpu", flutter::EncodableValue(std::move(cpu)));
      });

      // 主板 / BIOS：先取 BaseBoard，再把 BIOS 版本回填到同一分组。
      flutter::EncodableMap board;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_BaseBoard",
                         [&](IWbemClassObject* b) {
        board.emplace("manufacturer", WmiPropString(b, L"Manufacturer"));
        board.emplace("product", WmiPropString(b, L"Product"));
        board.emplace("version", WmiPropString(b, L"Version"));
      });
      ForEachWmiInstance(services, L"SELECT * FROM Win32_BIOS",
                         [&](IWbemClassObject* bios) {
        board.emplace("biosVersion", WmiPropString(bios, L"SMBIOSBIOSVersion"));
      });
  if (!board.empty()) out.emplace("board", flutter::EncodableValue(std::move(board)));

      // 内存条明细。
      flutter::EncodableList modules;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_PhysicalMemory",
                         [&](IWbemClassObject* m) {
        flutter::EncodableMap mod;
        mod.emplace("capacityBytes",
                    static_cast<int64_t>(WmiPropInt(m, L"Capacity")));
        mod.emplace("speedMhz",
                    static_cast<int64_t>(WmiPropInt(m, L"Speed")));
        mod.emplace("manufacturer", WmiPropString(m, L"Manufacturer"));
        mod.emplace("partNumber", WmiPropString(m, L"PartNumber"));
        mod.emplace("slot", WmiPropString(m, L"DeviceLocator"));
        mod.emplace("memoryTypeCode",
                    static_cast<int64_t>(WmiPropInt(m, L"SMBIOSMemoryType")));
        modules.push_back(flutter::EncodableValue(std::move(mod)));
      });

      // 内存总量：优先 WMI，缺失回落 GlobalMemoryStatusEx；同时取整机型号。
      long long totalMem = 0;
      std::string machineModel;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_ComputerSystem",
                         [&](IWbemClassObject* cs) {
        totalMem = WmiPropInt(cs, L"TotalPhysicalMemory");
        machineModel = WmiPropString(cs, L"Model");
      });
      if (totalMem <= 0) {
        MEMORYSTATUSEX mem{};
        mem.dwLength = sizeof(mem);
        if (GlobalMemoryStatusEx(&mem)) {
          totalMem = static_cast<long long>(mem.ullTotalPhys);
        }
      }
      if (totalMem > 0) {
        flutter::EncodableMap mem;
        mem.emplace("totalBytes", static_cast<int64_t>(totalMem));
        mem.emplace("modules", flutter::EncodableValue(std::move(modules)));
        out.emplace("memory", flutter::EncodableValue(std::move(mem)));
      }

      // 显卡：AdapterRAM 为 32 位字段，>4GB 存在 WMI 已知溢出，按 MB 换算留空风险由真机读数核对。
      flutter::EncodableList gpus;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_VideoController",
                         [&](IWbemClassObject* g) {
        flutter::EncodableMap gpu;
        gpu.emplace("name", WmiPropString(g, L"Name"));
        const long long adapterBytes = WmiPropInt(g, L"AdapterRAM");
        gpu.emplace("adapterMemoryMb",
                    static_cast<int64_t>(adapterBytes / (1024 * 1024)));
        gpu.emplace("driverVersion", WmiPropString(g, L"DriverVersion"));
        gpu.emplace("vendor", WmiPropString(g, L"VideoProcessor"));
        gpus.push_back(flutter::EncodableValue(std::move(gpu)));
      });
      out.emplace("gpus", flutter::EncodableValue(std::move(gpus)));

      // 物理磁盘。
      flutter::EncodableList disks;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_DiskDrive",
                         [&](IWbemClassObject* d) {
        flutter::EncodableMap disk;
        disk.emplace("model", WmiPropString(d, L"Model"));
        disk.emplace("capacityBytes",
                    static_cast<int64_t>(WmiPropInt(d, L"Size")));
        disk.emplace("interfaceType", WmiPropString(d, L"InterfaceType"));
        disk.emplace("health", "");
        disks.push_back(flutter::EncodableValue(std::move(disk)));
      });
      out.emplace("disks", flutter::EncodableValue(std::move(disks)));

      // 网卡：按名称关键字粗分无线 / 有线，缺 MAC 的虚拟适配器跳过。
      flutter::EncodableList networks;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_NetworkAdapter",
                         [&](IWbemClassObject* n) {
        const std::string mac = WmiPropString(n, L"MACAddress");
        if (mac.empty()) return;
        const std::string name = WmiPropString(n, L"Name");
        const std::string adapterType = WmiPropString(n, L"AdapterType");
        std::string kind = "unknown";
        // 优先 WMI AdapterType 标准字段，名称关键字作为兜底归类。
        auto classify = [&](const std::string& text) {
          if (kind != "unknown") return;
          if (text.find("Ethernet") != std::string::npos ||
              text.find("以太网") != std::string::npos ||
              text.find("GbE") != std::string::npos ||
              text.find("Gigabit") != std::string::npos ||
              text.find("Realtek") != std::string::npos ||
              text.find("PCIe") != std::string::npos) {
            kind = "ethernet";
          } else if (text.find("Wi-Fi") != std::string::npos ||
                     text.find("WiFi") != std::string::npos ||
                     text.find("Wireless") != std::string::npos ||
                     text.find("无线") != std::string::npos ||
                     text.find("802.11") != std::string::npos) {
            kind = "wifi";
          }
        };
        classify(adapterType);
        classify(name);
        flutter::EncodableMap net;
        net.emplace("name", name);
        net.emplace("macAddress", mac);
        net.emplace("kind", kind);
        const long long speed = WmiPropInt(n, L"Speed");
        if (speed > 0) {
          net.emplace("speedBps", static_cast<int64_t>(speed));
        }
        const long long connStatus =
            WmiPropInt(n, L"NetConnectionStatus");
        if (connStatus != 0) {
          // 7 = 已连接；其余状态记为未连接。
          net.emplace("connected", connStatus == 7);
        }
        networks.push_back(flutter::EncodableValue(std::move(net)));
      });
      out.emplace("networks", flutter::EncodableValue(std::move(networks)));

      // 声卡。
      flutter::EncodableList audio;
      ForEachWmiInstance(services, L"SELECT * FROM Win32_SoundDevice",
                         [&](IWbemClassObject* a) {
        audio.push_back(flutter::EncodableValue(
            flutter::EncodableMap{{"name", WmiPropString(a, L"Name")}}));
      });
      out.emplace("audio", flutter::EncodableValue(std::move(audio)));

      // 显示器：分辨率 / 主屏用 user32 枚举活动设备；Win32_DesktopMonitor 在
      // 新系统常不回填 EDID 型号与分辨率，取不到的字段留空，不臆造数值。
      flutter::EncodableList monitors;
      std::vector<MonitorInfo> winMonitors = EnumActiveMonitors();
      for (const auto& mon : winMonitors) {
        flutter::EncodableMap entry;
        entry.emplace("name", mon.name);
        entry.emplace("modelName", "");
        entry.emplace("widthPx", mon.widthPx);
        entry.emplace("heightPx", mon.heightPx);
        entry.emplace("primary", mon.primary);
        monitors.push_back(flutter::EncodableValue(std::move(entry)));
      }
      // Win32 枚举为空时回落 WMI DesktopMonitor，保持诚实空态。
      if (monitors.empty()) {
        ForEachWmiInstance(services, L"SELECT * FROM Win32_DesktopMonitor",
                           [&](IWbemClassObject* m) {
          flutter::EncodableMap mon;
          mon.emplace("modelName", WmiPropString(m, L"MonitorManufacturer"));
          mon.emplace("name", WmiPropString(m, L"Name"));
          mon.emplace("widthPx",
                      static_cast<int64_t>(WmiPropInt(m, L"ScreenWidth")));
          mon.emplace("heightPx",
                      static_cast<int64_t>(WmiPropInt(m, L"ScreenHeight")));
          mon.emplace("primary", false);
          monitors.push_back(flutter::EncodableValue(std::move(mon)));
        });
      }
      out.emplace("monitors", flutter::EncodableValue(std::move(monitors)));

      // 操作系统。
      ForEachWmiInstance(services, L"SELECT * FROM Win32_OperatingSystem",
                         [&](IWbemClassObject* os) {
        out.emplace("osCaption", WmiPropString(os, L"Caption"));
        out.emplace("osArchitecture", WmiPropString(os, L"OSArchitecture"));
        out.emplace("kernelVersion", WmiPropString(os, L"BuildNumber"));
      });
      if (!machineModel.empty()) {
        out.emplace("machineModel", flutter::EncodableValue(machineModel));
      }

      services->Release();
    }
  }
  if (locator != nullptr) locator->Release();

  return flutter::EncodableValue(std::move(out));
}

flutter::EncodableValue MeshPlatformHandler::ReadBluetooth() {
  // Windows 蓝牙枚举需 Windows.Devices.Bluetooth 异步 API 或 WMI；
  // 未接入前返回空列表，不编造蓝牙条目。
  return flutter::EncodableValue(flutter::EncodableList{});
}

bool MeshPlatformHandler::SetAutoStart(bool enabled, std::string& message) {
  const wchar_t* kRunKey = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
  const wchar_t* kValueName = L"DeviceMesh";

  HKEY hKey = nullptr;
  LONG rc = RegOpenKeyExW(HKEY_CURRENT_USER, kRunKey, 0, KEY_SET_VALUE, &hKey);
  if (rc != ERROR_SUCCESS) {
    rc = RegCreateKeyExW(HKEY_CURRENT_USER, kRunKey, 0, nullptr, 0,
                         KEY_SET_VALUE, nullptr, &hKey, nullptr);
  }
  if (rc != ERROR_SUCCESS) {
    message = "无法打开自启动注册表项";
    return false;
  }

  if (enabled) {
    wchar_t exePath[MAX_PATH];
    DWORD n = GetModuleFileNameW(nullptr, exePath, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) {
      RegCloseKey(hKey);
      message = "无法读取当前程序路径";
      return false;
    }
    // 路径含空格时用引号包裹，避免被注册表命令行按空格拆分。
    std::wstring cmd;
    cmd.reserve(n + 2);
    cmd.push_back(L'"');
    cmd.append(exePath, n);
    cmd.push_back(L'"');
    rc = RegSetValueExW(hKey, kValueName, 0, REG_SZ,
                        reinterpret_cast<const BYTE*>(cmd.c_str()),
                        static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t)));
  } else {
    rc = RegDeleteValueW(hKey, kValueName);
    // 本就未注册视为成功，不误报失败。
    if (rc == ERROR_FILE_NOT_FOUND) rc = ERROR_SUCCESS;
  }

  RegCloseKey(hKey);
  if (rc != ERROR_SUCCESS) {
    message = enabled ? "写入自启动项失败" : "删除自启动项失败";
    return false;
  }
  return true;
}
