# 19 · 兼容性矩阵（平台 / 网络 / 显示 / 能力落地对照）

> 口径：本矩阵仅依据仓库真实材料（runner、Gradle 配置、能力目录、响应式规范、阻塞清单）整理；
> 未在真机/Windows 工具链上跑过的项一律标注「待真机确认」，不推断机型或系统版本兼容结论。
>
> 工具链基线：本地 `flutter --version` 核实为 Flutter 3.50.2 stable · Dart 3.14.2；CI 中 `analyze` 与 `build-android` 经 `flutter-action` 拉 runner stable（当前 3.50.3），`build-desktop` 手动锁定 3.50.2。两端版本差以 CI 产物为准。

## 1. 验证状态图例

| 标记 | 含义 |
|---|---|
| 已验证 | 云端已实际运行（analyze / 单测 / relay 测试 / CI 流水线）确认 |
| 静态审查 | 仅依据源码与配置静态判断，未在目标环境运行 |
| 待真机确认 | 云端 Linux 不可替代（Android 真机 / Windows 真机 / 隔离网络），需真机补测 |

## 2. 平台支持矩阵

| 平台 | runner / 工程 | 支持状态 | 系统版本基线 | 说明与限制 | 验证状态 |
|---|---|---|---|---|---|
| Android（mobile） | `apps/mobile/`（`android/` runner） | 支持 | `minSdk` / `targetSdk` 跟随 Flutter 3.50.2 默认（`flutter.minSdkVersion` / `flutter.targetSdkVersion`），具体 API 等级以 CI 产物与真机清单为准 | 落地命令目录 9 项（见 §5）；外设采集/回放真机回包待确认 | 静态审查；版本与真机读数 **待真机确认** |
| Windows（desktop） | `apps/desktop/`（仅 `windows/` runner） | 支持（已落地音量/亮度/媒体五键/指针四件/快捷键/文本输入） | 跟随 Flutter Windows 默认目标 | 已落地目录 13 项（见 §5）；其余 Win32 会话命令映射未落地，回 unsupported；读数需 Windows 真机 | 静态审查；真机读数 **待真机确认** |
| macOS | 无 `macos/` runner | 不支持 | — | 未建工程与原生集成 | 静态审查 |
| Linux | 无 `linux/` runner | 不支持 | — | 未建工程与原生集成 | 静态审查 |
| iOS | 无 `ios/` runner | 不支持 | — | 未建工程与原生集成 | 静态审查 |
| Web | 无 Web 入口 | 不支持 | — | 仓库未提供 Web 构建目标 | 静态审查 |

> 注：Flutter 默认 `minSdk` 具体数值不在本文档写死；如需固定下限，应在 `apps/mobile/android/app/build.gradle.kts` 显式声明并纳入 CI 校验。

## 3. 网络拓扑矩阵

| 拓扑场景 | 发现/链路通道 | 可达性结论 | 验证状态 |
|---|---|---|---|
| 同一 Wi-Fi 局域网 | UDP 广播发现 37021；TCP 手动直连 37022；组播兜底 `239.255.255.250` | 设计可达；跨设备自动发现与直连建立需真机实测 | 待真机确认 |
| Android 热点（常见默认 `192.168.43.x` 网段） | 同上 | 设计可达；同网段内广播发现；真机实际网段以分配为准 | 待真机确认 |
| USB 网络共享 | 同上 | 设计可达；网段随 USB 共享分配，真机为准 | 待真机确认 |
| 跨子网 / AP 隔离 | 广播/组播通常被隔离；需中继或手动直连兜底 | 入站可达性受路由器隔离策略影响，云端不可判定 | 待真机确认 |
| 中继（relay，默认 8760，`PORT` 可覆盖） | 长轮询信令；鉴权 Bearer Token | 中继转发延迟/抖动通常高于局域网直连；鉴权已做常量时间比较与 Bearer 规范化；含固定窗口限流与在线容量上限 | 已验证（relay 单测全绿，条数以 CI 为准）；公网部署白名单/多实例限流待跟进 |
| 纯移动数据 / 未连 Wi-Fi | 无可用局域网网卡 | 广播发现不可用，提示用中继或手动直连；EPERM 真机根因待查 | 待真机确认 |

### 网络相关已知阻塞（对应台账 G 组）

- **G-02** 拓扑（同 WiFi / 热点 / 跨子网 / AP 隔离）决定广播发现与 TCP 直连可达性，需两端 IP 网段与隔离设置。
- **G-03** Android UDP 37021 `EPERM (errno=1)` 真机根因（权限被拒 / 纯移动数据 / ROM 后台限制）云端不可复现。
- **G-06** NAT / AP 隔离网络下的入站可达性，模拟器与隔离网络常拦截入站。

## 4. 显示方向与宽度矩阵

> 依据 `docs/13-responsive-ui.md` 与 `ds_ui/lib/responsive.dart`；`ResponsiveInfo` 已统一封装宽度档位、导航形态、看板列数、双栏、紧高度与卡片内边距推导，并已有单测覆盖各档位边界。

| 场景 | 平台 | 方向 | 宽度档（逻辑像素） | 导航形态 | 看板网格列数 | 验证状态 |
|---|---|---|---|---|---|---|
| 手机竖屏 | mobile | portrait | compact（< 600） | 底部 NavigationBar | 2 | 静态审查 |
| 手机横屏 | mobile | landscape | medium（600–839） | 紧凑左侧 Rail | 3 | 静态审查 |
| 桌面窄窗 | desktop | landscape | expanded（840–1199） | 左侧 Rail | 3 | 静态审查 |
| 桌面宽窗 | desktop | landscape | wide（≥ 1200） | 左侧 Rail 展开 | 4 | 静态审查 |
| 触摸板模式 | mobile | landscape | medium | 隐藏全局导航，全屏工具布局 | —（左触控区 + 右控制列） | 静态审查 |

- 宽度落在 compact 的小屏横屏：网格回退 2 列、导航保留底部栏（档位优先、方向修正）。
- 分辨率/折叠屏/平板等真机适配读数未测；异常溢出、遮挡、错位需真机走查。

## 5. 能力落地对照（来自 `ds_protocol/platform_capability.dart`）

| 命令类别 | Android（mobile） | Windows（desktop） |
|---|---|---|
| 音量调节 `volumeSet` | 已落地目录 | 已落地（Core Audio 端点主音量） |
| 屏幕亮度 `displayBrightnessSet` | 已落地目录 | 已落地（三级路径：WMI 内置面板 → DDC/CI 外接屏 → 显卡伽马表软件压暗；前两条恢复可用时自动把伽马表写回原值，避免叠加变暗） |
| 跨设备通知弹本机 `showLocalNotification` | 已落地（通知栏 + 独立渠道 `devicemesh_remote_notify`；Android 13+ 需 `POST_NOTIFICATIONS` 运行时权限，未授予如实不弹） | 已落地（托盘气泡 `Shell_NotifyIcon` `NIF_INFO`，Win7 起可用；点气泡按进程 ID 唤起本应用主窗口） |
| 亮屏 / 熄屏 `displayPower` | 未落地（需 DevicePolicyManager，普通应用无权限） | 已落地（广播 `WM_SYSCOMMAND` + `SC_MONITORPOWER`：熄屏 2 / 亮屏 -1，只关显示器系统照常跑） |
| 手电筒 `flashlightToggle` | 已落地目录 | 未落地（PC 无闪光灯） |
| 响铃 `ringPhone` | 已落地目录 | 未落地 |
| 媒体上一曲 `mediaPrevious` | 已落地目录 | 已落地（WM_APPCOMMAND 广播前台媒体会话） |
| 媒体下一曲 `mediaNext` | 已落地目录 | 已落地（WM_APPCOMMAND） |
| 媒体播放/暂停 `mediaPlayPause` | 已落地目录 | 已落地（WM_APPCOMMAND） |
| 媒体停止 `mediaStop` | 已落地目录 | 已落地（WM_APPCOMMAND） |
| 静音切换 `mediaMuteToggle` | 已落地目录 | 已落地（WM_APPCOMMAND） |
| 投屏多屏选择 | 未落地 | 已落地（`monitorIndex`：DXGI `EnumOutputs(i)` / GDI `EnumDisplayMonitors` 屏矩形；缺省第一块） |
| 投屏光标合成 | 未落地 | 已落地（`includeCursor` 默认开：DIB 合成面 + `DrawIconEx` 按热点偏移画进像素） |
| 指针移动 `pointerMove` | 已落地（无障碍 `dispatchGesture`；服务未开启回 denied） | 已落地（SendInput / SetCursorPos；`dx/dy` 相对位移 + `x/y` 归一化绝对定位两种模型） |
| 指针点击 `pointerTap` | 已落地（无障碍 `dispatchGesture`；服务未开启回 denied） | 已落地（SendInput 鼠标注入） |
| 指针滚动 `pointerScroll` | 已落地（无障碍 `dispatchGesture`；服务未开启回 denied） | 已落地（SendInput 滚轮注入） |
| 指针拖拽 `pointerDrag` | 已落地（无障碍 `dispatchGesture`；服务未开启回 denied） | 已落地（SendInput 按键按住 / 释放） |
| 组合快捷键 `sendShortcut` | 未落地 | 已落地（SendInput 注入修饰键 + 主键） |
| 快捷动作 `runQuickAction` | 已落地「启动应用」（`getLaunchIntentForPackage`，manifest 用 `<queries>` 放开 LAUNCHER 可见性）与「打开网址」（`ACTION_VIEW`，只收 http(s)）；组合键 / 命令回 `unsupported` | 已落地「组合键」（复用 SendInput 注入）、「启动应用 / 打开网址」（`ShellExecuteW`）与「运行命令」——`runCommand` 只认本机白名单条目的 `id`，路径与参数一律取本机配置，只允许 `.exe`，`CreateProcessW` 带 `CREATE_NO_WINDOW` |
| 文本输入 `keyText` | 未落地 | 已落地（SendInput UNICODE 注入，不走按键映射） |
| 外设串流起 `peripheralStart` | 已落地目录（喇叭上行 / 下行、麦克风上行；摄像头 / 收音机 / 副屏回 unsupported） | 已落地（喇叭 sink 预热 WASAPI 渲染端点；喇叭 / 麦克风 source 校验采集端点存在） |
| 视频画质自适应 `videoQualitySet` | 已落地（改 MediaProjection 压缩质量与最小帧间隔，下一帧生效） | 已落地（改 Desktop Duplication / MF 的 JPEG 质量与帧间隔，热调不重启会话） |
| 输出端点清单 `audioOutputList` | 已落地（AudioManager.getDevices 列输出端点，随 ack 的 data 回传；API 23 以下回空表） | 已落地（IMMDeviceEnumerator 枚举 eRender + PKEY_Device_FriendlyName） |
| 指定输出端点 `audioOutputSet` | 已落地（AudioTrack.setPreferredDevice，原地切不动就重建轨道） | 已落地（GetDevice + 重建 WASAPI 渲染客户端，端点不存在回 invalid-arg 并回落默认） |
| 外设串流停 `peripheralStop` | 已落地目录（释放麦克风 / 系统声 / 播放三路） | 已落地（停止采集线程 + 释放渲染客户端） |
| 锁屏 / 休眠 / 重启 / 注销 `systemLock` `systemSleep` `systemRestart` `systemLogoff` | 未落地（锁屏需设备管理员授权，其余系统拒绝第三方应用执行） | 原生已实现（`LockWorkStation` / `SetSuspendState` / `ExitWindowsEx`，含 `SE_SHUTDOWN_NAME` 特权申请）；**属高危档，按 §19 规则未进对端默认面板**，需专项审批 + 真机验收后才提档 |
| 桌面其余 Win32 会话命令（启动应用 / 脚本） | — | 未落地，回 unsupported |

### 5.1 Windows 跨版本 / 跨硬件厂商兼容分层

> 目标：同一套安装包在不同 Windows 版本（7/8/8.1/10/11）、不同 CPU 厂商（Intel/AMD/高通）、不同主板/品牌机上行为可预期。下表按「接口依赖范围」分层，读不到的能力回空态 / `unsupported`，不伪造读数。

| 分层 | 能力 / 接口 | 依赖范围 | 兼容口径 | 验证状态 |
|---|---|---|---|---|
| A. 通用（Win7 及以上，Intel/AMD 均可） | 鼠标移动/点击/滚动/拖拽、键盘快捷键/文本注入（`SendInput` / `SetCursorPos`） | Win XP+ 系统 API，不挑 CPU 厂商 | 标准用户会话内可用；UAC 提权窗口的输入注入受桌面隔离限制 | 静态审查；真机待确认 |
| A. 通用 | 媒体五键（`WM_APPCOMMAND` 广播前台会话） | Win7+ | 不挑厂商；前台无媒体会话时按键无响应属正常 | 静态审查；真机待确认 |
| A. 通用 | 主音量（Core Audio `IMMDeviceEnumerator`） | Vista+ | 不挑厂商；无默认渲染端点时音量读数留空 | 静态审查；真机待确认 |
| A. 通用 | CPU 占用（`GetSystemTimes`）、内存总量/可用（`GlobalMemoryStatusEx`）、磁盘容量（`GetDiskFreeSpaceEx`）、进程列表、剪贴板 | 系统 API / WMI 通用类 | Intel/AMD 均可读；WMI 整机规格（CPU/主板/BIOS/显卡/内存/磁盘/网卡/声卡/显示器）枚举走 `root\cimv2` | 静态审查；真机待确认 |
| A. 通用 | 整机型号（`Win32_ComputerSystem.Model`）、内存类型（`Win32_PhysicalMemory.SMBIOSMemoryType`） | WMI 通用类；组装机 Model 可能为通用字符串 | 类型编码映射 DDR/DDR4/DDR5 等常见代际，字段为 0/未知时隐藏类型行，不臆测代际 | 静态审查；真机待确认 |
| B. 版本 / 设备依赖 | 屏幕亮度（`WmiMonitorBrightnessInstances` + DDC/CI 兜底） | 接口随显示器/BIOS 暴露；老主机或部分外接屏不提供 | 探测不到则亮度读数留空、调节回 `unsupported`，不强制走厂商私有驱动 | 静态审查；真机待确认 |
| B. 版本 / 设备依赖 | ACPI 热区温度（`MSAcpi_ThermalZoneTemperature`） | 随主板/BIOS 暴露，多为综合温度而非 CPU 核心 | 不可用时温度键不出现，不估算填充 | 静态审查；真机待确认 |
| C. 厂商私有（标准接口读不到） | CPU/GPU 封装功耗、逐核心温度、风扇占空比、各路电压电流、主板/内存/SSD 温度 | 需 NVML（英伟达）/ ADL（AMD）/ 主板 EC 驱动等第三方库 | 注册表预留键，未引入对应依赖前不上报；接入后按厂商分支补采集 | 待引入依赖 + 真机 |
| C-1. GPU 占用 / 显存（跨厂商） | `gpu.usage`、`gpu.memory` | WDDM 2.0+ 的 PDH GPU Engine 计数器，NVIDIA/AMD/Intel 通用，免 SDK 免管理员 | 占用取最忙引擎、显存按适配器求和；Win7/8 无计数器则留空 | 已落地（待真机回传 `gpu.engine` 探针） |
| C-2. GPU 温度 / 功耗（英伟达） | `gpu.temperature`、`gpu.power` | `nvml.dll` 动态加载（GetProcAddress），编译期零依赖 | 加载失败即跳过；AMD 无免 SDK 接口，这两键如实为空 | 已落地（NVML 通路）/ AMD 待 ADL |
| C. 厂商私有 | 品牌机/笔记本 EC 风扇转速、电池健康循环次数、机身侧键 | 各厂商 EC 接口私有 | 标准 WMI `Win32_Fan` 多数消费机不暴露，读不到记 `empty` | 待真机探测 + 厂商库 |

**版本识别口径**：Win8.1 起 `GetVersionEx` 在未加应用清单时会回退成 6.2，因此营销版本名以 WMI `Win32_OperatingSystem.BuildNumber` 为准分界（7600/7601=Win7，9200=Win8，9600=Win8.1，10240–21999=Win10，≥22000=Win11）；解析纯函数见 `os_compat.dart`，诊断快照额外回填 `osMarketingName` / `cpuVendor` 标签。

**跨环境兜底原则**：任一原生接口连接失败、抛异常或返回空，诊断探测表记 `error` / `empty` 并带 message；对应指标在概览不显示占位假值，控制命令回 `unsupported`。新环境是否可读，以诊断日志导出回传的探测结果为准，再补专属采集分支。

**编码兜底目录**：音频 `pcm16`；视频 `mjpeg`（已在「手机屏幕 / 摄像头 → 对端预览」一路实链路验证）+ `rawYuv`。H.264/H.265 与 Opus/AAC 未落地。

**红线/高危**：远程关机不提供；重启/睡眠/唤醒/锁屏/注销/进程拉起/进程终止/拍照等高危命令默认禁止进入落地目录。

## 6. 待真机确认清单（云端不可闭环）

| 编号 | 待确认项 | 阻塞原因 | 所需材料 |
|---|---|---|---|
| G-01 | 双端安装包是否为最新 main | 旧包可能含已修复问题，结论失真 | 真机安装包版本截图 |
| G-02 | 网络拓扑（同 WiFi / 热点 / 跨子网 / AP 隔离） | 决定广播发现与 TCP 直连可达性 | 两端 IP 网段与路由器隔离设置 |
| G-03 | EPERM 真机根因（权限 / 移动数据 / ROM 限制） | 云端不可复现 UDP 行为 | 真机权限状态 + 操作记录 |
| G-04 | 原生采集真机回包是否非空 | 取决于桥接是否生效，云端无法交叉编译运行 | 双端概览指标 / 进程截图 |
| G-05 | Windows 工具链真机读数 | Linux 不能编译 Windows exe | Windows 真机运行读数 |
| G-06 | NAT / AP 隔离下入站可达性 | 模拟器/隔离网络常拦入站 | 真机网络实测 |
| G-07 | 双向同时出声时的回声消除听感（Windows 软件 AEC / Android 系统 AEC） | 云端 Linux 跑不了 Windows 音频栈，ERLE 只能本地纯算术验证（19.9dB） | 「电脑外放 + 手机当麦」实录或主观听感描述 |
| G-08 | 摄像头手动曝光 / 对焦实际效果（Android 采集端 + Windows IAMCameraControl） | 云端无摄像头硬件，只能编译与单测；API 28 以下焦距只能锁焦；Windows 侧曝光依赖驱动支持 log2 档位、对焦按量程归一未做米制标定 | 真机逆光 / 拍纸面 / 夜间拍屏幕三场景各录一段；Windows 端额外记录诊断 `video.camera.controls` 的 ok/empty 取值 |
| G-09 | E2EE 会话指纹两端是否一致（控制面握手） | 云端只跑双仓库回环（同一套 Dart 代码），真机跨 Android / Windows 的指纹比对未做 | 两端设置页「端到端加密」指纹截图，两串需逐字符相同 |
| G-10 | 预览区双击在真机上是否被识别为双击（Android 无障碍两次 tap 注入 / Windows 两次 SendInput 间隔 60ms） | 云端只能断言命令载荷带 `doubleTap:true`，无法验证注入端语义 | Android 端双击一段文本应选中单词、Windows 端双击文件应打开；若被识别成两次单击，记录回执文案与目标行为 |
| G-11 | Windows 系统音量被本机直接改动时手机是否即时跟随（Core Audio `IAudioEndpointVolumeCallback`） | 云端无音频端点可注册，只能编译与单测；回调线程经 MethodChannel 回 Dart 的线程安全性只能在真机看 | Windows 混音器 / 键盘音量键各拖一次，手机概览页音量应在 ~120ms 内跟随；Android 侧仍为 5s 周期（无公开回调），记录实际延迟 |

> 真机复测勾选表：控制链路 [20](20-m-a-real-device-checklist.md)、音频双向 [21](21-m-b-audio-real-device-checklist.md)、视频/副屏 [23](23-m-c-video-real-device-checklist.md)、编解码/安全 [24](24-m-d-codec-security-real-device-checklist.md)、工程化收尾 [25](25-m-e-engineering-real-device-checklist.md)。

## 7. 本矩阵未覆盖 / 需补充的信息

- Android 各厂商 ROM（后台限制、通知权限、附近设备权限）的实测差异：**材料不足，需真机补测**。
- 低分辨率 / 大屏平板 / 折叠屏展开态的布局表现：**未验证**。
- 弱网、高丢包、长稳在线下的 UI 与链路行为：**未验证**，纳入性能基线（F-01.3）后再测。
- 真机权限授予状态与系统设置引导：Android 通知/剪贴板/媒体读数待授权后核对。
