# 11 · 原生侧车规格（Windows / Android 通道对接）

> 本篇固定主程序与原生侧车之间的接口契约、命令映射与验收清单。
> Dart 协议层（`ds_protocol`）、调度层（`ds_control`）已与本规格对齐；侧车可按语言（C# / Rust / Kotlin）实现，只要满足接口。

## 1. 进程模型

- 主程序（Flutter 壳）通过**本地受控通道**调用侧车：Windows 用命名管道或 `127.0.0.1` 本地回环；Android 用 `MethodChannel`。
- 侧车只暴露本机能力，不监听局域网入站端口；跨设备流量一律经主程序的 P2P / 中继通道。
- 侧车崩溃不拖垮主程序：主程序捕获通道异常，对应看板卡片降级为空态。

## 2. Windows 侧车（`dm-native.exe`）

### 2.1 采集接口（返回标准 `TelemetryMetric` / `ProcessEntry` / `BluetoothDevice`）

| 指标键 | 来源（当前落地） | 读不到处理 |
|---|---|---|
| `cpu.usage` | `GetSystemTimes` 两次采样差值 | 首次无基线不上报 |
| `cpu.frequency` | WMI `Win32_Processor.CurrentClockSpeed`（MHz） | 不显示卡片 |
| `memory.used` / `memory.available` | `GlobalMemoryStatusEx` | — |
| `storage.used` / `storage.total` | `GetDiskFreeSpaceEx` | — |
| `network.up` / `network.down` | IP Helper `GetIfTable` 两次采样累加非回环接口字节计数（KB/s） | 首次无基线不上报 |
| `system.uptime` | `GetTickCount64()`（ms，开机以来运行时长） | 映射到概览概要 `SystemSummary.uptimeMs` |
| `cpu.temperature` | WMI `MSAcpi_ThermalZoneTemperature`（ACPI 热区，不区分封装 / 核心） | 不显示卡片 |
| `fan.speed` | WMI `Win32_Fan.CurrentRPM`（回退 `DesiredSpeed`） | 不显示卡片 |
| `audio.volume` / `display.brightness` | Core Audio 标量 / WMI 亮度实例回读 | 端点 / 监视器不暴露则不上报 |
| `gpu.usage` / `gpu.memory` / `gpu.temperature` | 显卡驱动 / NVML / ADL（厂商私有层） | 不显示卡片 |
| `mainboard.temperature` / `disk.temperature` / `power.draw` | 主板 EC / 磁盘 SMART / 功耗传感器（厂商私有层） | 标注“不支持” |
| 进程列表 | 进程枚举；CPU / 内存占用待性能计数器补齐 | 受保护进程不强行读取 |
| 蓝牙外设 | 系统蓝牙设备列表 | 空列表 |

### 2.2 控制接口（先过权限位，再执行）

| 命令 | 实现要点 | 失败回执 |
|---|---|---|
| `volumeSet` | 系统音量接口，范围 0–100 | 越界 `invalid-arg` |
| `displayBrightnessSet` | 显示器亮度接口，范围 0–100 | 越界 `invalid-arg` |
| `processLaunch` / `processTerminate` | 按路径 / PID 拉起或结束 | 拒绝时返回明确原因 |
| `systemSleep` | 系统休眠 | — |
| `systemRestart` | 系统重启；重启后按用户设置决定是否自启回连 | — |
| `systemWake` | 经中继 WoL（见 `infra/wol-gateway`） | 硬件不支持 `unsupported` |
| ~~关机~~ | **架构禁用**，侧车不实现 | — |

### 2.3 自启与卸载（与 `docs/10` 对齐）

- 自启注册表项：`HKCU\Software\Microsoft\Windows\CurrentVersion\Run\DeviceMesh`，由设置开关写入/删除；默认不写。
- 卸载清理顺序：结束进程与服务 → 删除自启注册表项 → 清 `%AppData%\DeviceMesh`（config/cache/logs/pairings）→ 删程序目录与快捷方式 → 校验无残留。
- 侧车不得在其他位置写入持久化配置。

## 3. Android 通道（`MethodChannel: com.devicemesh/control`）

| 方法 | 对应命令 / 模型 | 真机验收点 |
|---|---|---|
| `getTelemetry` | 电池/内存/进程 `TelemetryMetric` | 厂商 ROM 读数差异；读不到返回 null |
| `setVolume` | `volumeSet` | 音量范围 0–100 |
| `setBrightness` | `displayBrightnessSet` | 亮度范围 0–100 |
| `setFlashlight` | `flashlightToggle` | Camera2 手电筒；需 CAMERA 权限 |
| `ringPhone` | `ringPhone` | 响铃 + 振动；后台触发受系统限制 |
| `capturePhoto` | `capturePhoto` | CameraX 拍照回传路径；需 CAMERA 权限 |
| `peripheralStart/Stop` | `peripheralStart/Stop` | 媒体采集/播放会话；角色 camera/microphone/speaker/radio |

## 4. 权限与审计闭环

- 所有控制命令在调度层（`CommandDispatcher`）先校验权限位，再交侧车执行。
- 执行结果写入审计：发起方、目标、命令、权限位、结果、错误码、通道类型。
- 侧车不保存业务数据；临时缓存随卸载清理。

## 5. 验收清单（每个原生版本发布前）

- [ ] 采集指标在目标硬件上逐项核对；读不到的指标不显示、不造假。
- [ ] 越界参数返回 `invalid-arg`，不静默忽略。
- [ ] 无远程关机命令与入口。
- [ ] 自启项仅由用户开关控制；卸载后注册表与目录无残留。
- [ ] 拍照 / 闪光灯 / 外设复用命令在被控端可感知、可撤销。
- [ ] 侧车异常不影响主程序界面与其他看板卡片。
