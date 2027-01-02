# DeviceMesh · 多设备监控与互控网格

> 把自己拥有的电脑、手机连成一张**可观测、可互控**的设备网格：在任意一台设备上看清其他设备的硬件与运行状态，并按授权粒度互相下发指令、只读互访文件。

![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Android-2ea44f)
![Framework](https://img.shields.io/badge/Framework-Flutter%20%2F%20Dart-02569B)
![Relay](https://img.shields.io/badge/Relay-Node%2022%20%2F%20zero--dep-orange)
![License](https://img.shields.io/badge/License-MIT-blue)
![CI](https://github.com/oynana8023/mesh-device-link/actions/workflows/analyze.yml/badge.svg)

- **对等模型**：手机与电脑地位对等，都是遥测来源，也都可被授权控制；不存在“电脑必须当主机”的主从绑定。
- **组网方式**：局域网 P2P 直连优先，公网云端中继兜底。
- **首发平台**：Windows + Android（iOS 受系统沙盒限制，暂不纳入）。
- **工程形态**：Flutter / Dart monorepo（Melos 管理），Android Kotlin 侧车 + Windows C++ 侧车 + Node 零依赖中继。

---

## 功能现状

## 下载安装（v0.4.1）

直接下载现成安装包，两台设备各装一个、配对一次就能互控：

| 平台 | 文件 | 说明 |
|---|---|---|
| Android | [app-arm64-v8a-release.apk](https://github.com/oynana8023/mesh-device-link/releases/download/v0.4.1/app-arm64-v8a-release.apk) | 现代手机（绝大多数机型） |
| Android | [app-armeabi-v7a-release.apk](https://github.com/oynana8023/mesh-device-link/releases/download/v0.4.1/app-armeabi-v7a-release.apk) | 老机型 / 32 位 |
| Android | [app-x86_64-release.apk](https://github.com/oynana8023/mesh-device-link/releases/download/v0.4.1/app-x86_64-release.apk) | 模拟器 / x86 平板 |
| Windows | [device-mesh-windows-0.4.1.zip](https://github.com/oynana8023/mesh-device-link/releases/download/v0.4.1/device-mesh-windows-0.4.1.zip) | 免安装绿色版，解压双击 `device_mesh.exe` |
| Windows | [device-mesh-windows-0.4.1-setup.exe](https://github.com/oynana8023/mesh-device-link/releases/download/v0.4.1/device-mesh-windows-0.4.1-setup.exe) | 下一步装完的安装器，自带开始菜单与卸载入口，装到 `%LOCALAPPDATA%\Programs\DeviceMesh`，不弹 UAC、不需要管理员；卸载不删配对记录与设置 |

全部产物见 [Releases](https://github.com/oynana8023/mesh-device-link/releases)。APK 目前用 Flutter 默认调试签名，装机时系统会提示「未知来源」，自己用忽略即可；要上架商店必须换自己的 keystore。Windows 版要求 Win10 1809+（Flutter 桌面端官方下限，Win7/8 不支持）。

**发版流程**：`git tag vX.Y.Z && git push origin vX.Y.Z` → `release` 流水线自动构建 Android（按 ABI 分包）、Windows 绿色包与安装器，并建 Release 一起挂上；手动触发该流水线只做「干跑」，构建验收完不发布。安装器脚本由 `build-desktop` 的「校验 Windows 安装器脚本」任务用假产物树每次 push 真打一遍，脚本写错不会拖到发版才发现。

---

> 口径说明：本项目在云端 Linux 环境开发，**无真机、无 Windows / Android 原生工具链**。下表区分“云端代码 + 单测 + CI 编译兜底已就位”与“必须上机联调才能验收”两类状态，未落地的功能在界面上保持禁用 / 空态，**不伪造成功回执**。

### 云端已就位（Dart / Node 代码 + 单测 + CI 门禁）

| 能力 | 说明 |
|---|---|
| 设备发现与在线状态 | 局域网广播发现、心跳、在线 / 离线状态、断线自动重连；手动直连 IP 兜底 |
| 只读遥测看板 | CPU 占用 / 频率 / 温度、内存 / 存储、电量、风扇、网络上下行、音量 / 亮度等指标与趋势，进程、蓝牙外设、显示器、媒体状态、系统概要只读展示 |
| 静态硬件快照 | CPU / 主板 / 整机型号 / 内存（含类型 DDR3/DDR4/DDR5）/ 显卡（含厂商归一）/ 磁盘 / 网卡（速率 · 在线状态）/ 声卡 / 显示器 / 系统分组结构化模型与卡片 |
| 配对与三级授权 | 配对 / 解除配对；`basic` 只读遥测、`standard` 次要控制、`full` 全部权限（除红线），授权由被控端确认 |
| 命令回执与审计 | 命令下发、回执回写、按能力 / 权限禁用按钮、操作审计记录、阈值告警回路 |
| 直连与中继通道 | P2P TCP 直连链路骨架、媒体独立 TCP 端口复用、Node 信令 / 中继服务与 HTTP 客户端 |
| 协议与抽象层 | 设备身份、遥测信封、命令枚举、权限位、文件 / 外设 / 能力声明等模型；采集器抽象与组件库 |
| 双端原生采集 / 控制骨架 | Android `MainActivity.kt`、Windows `mesh_platform_handler.cpp` 已落地采集与命令分发骨架，采集不到的字段留空 |
| 收到的文件一键打开 | 下载完成的任务卡给「打开」：Windows 用 `explorer /select` 定位并选中、目录直接进；Android 经 `FileProvider` 换 `content://` 授权后起应用选择器，文件夹无通用入口时如实提示而不是假装成功 |
| 发送整个文件夹 | 递归展开目录（不跟符号链接、数量与体积设上限并如实提示截断），串行走分片 + CRC + 续传链路；对端新版本按可选 `relPath` 字段在收件箱里还原目录层级，旧版本按拍平名落盘也不会互相覆盖 |
| 剪贴板双向同步 | 本机复制自动上行、对端内容自动写进本机剪贴板（Windows 序列号监听 400 ms / Android `PrimaryClipChangedListener`），`_lastClipboardText` 回声抑制防两端来回弹；Android 10+ 后台读剪贴板受限已如实标注 |
| 传输失败细分原因 | 写入失败按 `osError` 归类成「空间不足 / 没权限 / 未知」，双端文案各说各话（本机说磁盘、对端说「对端磁盘」），随 `fileCancel.detail` 对齐 |
| 传输失败如实上报 | 接收端写不进去（磁盘满 / 权限 / 半截文件被占）落 failed 并回发 `fileCancel(reason=writeFailed)`，发送端停手且把本机任务报成失败而不是「已取消」，异常不再冒成未处理错误 |
| 传输历史落盘 | 已结束的任务（完成 / 失败 / 取消）写入本机偏好存储，重启后照样能看到上次传了什么、传了多少；只存结束项，未完成的不假装「还在传」 |
| 传输可取消 / 可清理 | 上传在分片边界叫停（半片不切，已落盘字节保留，重发即从断点续传）；直连 TCP 上传直接断链，取消立刻生效而不是等当前帧写完；下载则回发 `fileCancel` 让对端停发，本地丢弃晚到的分片、保留 `.part`；「清理已完成」一次收掉 done / failed / canceled，正在传的不动 |
| 桌面后台常驻 | Windows 关窗口只收起界面（`WM_CLOSE` 拦截 + `SW_HIDE`），托盘图标双击唤回、右键「显示主界面 / 退出 DeviceMesh」；**只有托盘图标真加成功（`NIM_ADD` 回 true）才启用隐藏**，避免出现没图标也没界面、关不掉的幽灵进程；设置页可关掉本行为（关掉后关闭即退出进程） |
| 快捷动作可用性校验 | 命令类动作指向的白名单条目被删掉后，按钮置灰并用 Tooltip 说明原因，不再「点了没反应」 |
| 断链恢复真重连 | 对端掉线后不是只把状态改回 active，而是按原入参重发 `peripheralStart`，回执成功才恢复；退避 0.8s→1.6s→3.2s→8s 封顶，最多 4 次，到上限如实写「已重试 N 次」并落审计；掉线期间不消耗次数；卡片给「立即重试」；顺带修掉「掉线一次后心跳回来永远停在离线」的状态机死结 |
| 串流健康自检 | 会话激活但超过 3s 无首帧 / 4s 无新帧时，卡片用警示色写明「链路是通的，问题在对端采集」，秒级心跳只在有会话时跑；诊断暗门同段带 silentMs 与 fps |
| 诊断暗门·最近下发命令 | 每次下发记录命令名、结果、错误码、往返耗时与对端回读值，查「点了没生效」时能直接分清是慢、被拒、还是值不对 |
| 设置回执即时对齐 | 调完音量 / 亮度后对端在回执里回读真实落点（含离散档位），本端指标与滑块立刻更新，不必等 5s 遥测 |
| 音量变化即时同步（Windows） | 本机在混音器 / 音量键 / 其它播放器里改音量时，Core Audio `IAudioEndpointVolumeCallback` 当场回调，120ms 节流后经 `onSystemVolumeChanged` 回 Dart，并以新的 `telemetryPatch` **单键差量**推给对端（不整表替换，不会抹掉对端其它读数）；Android 无公开音量回调，仍走 5s 周期 + 命令回执回读 |
| 诊断暗门补「流媒体运行时」 | 导出的诊断日志里带每路音频的闸门等待 / 链路时延 / 迟到丢帧；没有采样写 null，不冒充读数 |
| 音频链路时延上屏 | 音频 sink 会话卡片显示「链路延迟 ~N ms」（有丢迟到帧时一并显示丢帧数）；没采样不显示，不拿 0ms 冒充实测 |
| 回放时钟对齐 `PlaybackClockAligner` | 按采集时间戳建链路偏移并丢真迟到帧，长时间当音响不会「越播越晚」；时间戳缺失时不猜 |
| 命令白名单 `setCommandWhitelist` | 设置页登记本机允许被对端按 id 触发的程序（只收 `.exe`，路径与参数只留本机，对端无法注入命令） |
| 快捷动作 `runQuickAction` | 桌面端：组合键（复用 SendInput）＋ 启动应用 / 打开网址（`ShellExecute`）＋ 运行命令（只认本机命令白名单的 id）；手机端：启动应用（`getLaunchIntentForPackage`）＋ 打开网址（只收 http(s)）；手机端 `runCommand` 如实回 unsupported |
| 跨设备通知弹窗 | 对端通知到达时弹**本机系统通知**：Windows 用托盘气泡（`Shell_NotifyIcon` `NIF_INFO`，不依赖 AUMID 注册；点气泡唤起本应用主窗口），Android 用独立渠道 `devicemesh_remote_notify`（`IMPORTANCE_HIGH`）；标题拼「应用名 · 来源设备」，受「通知同步」开关（默认关）与 5 秒同键去重收敛；Android 13+ 需 `POST_NOTIFICATIONS`（启动时一并向系统请求，未授予则如实不弹） |
| 通知使用权状态 | 设置页单独一张卡显示系统「通知使用权」是否已授予（`isNotificationAccessEnabled` 认 `bool` 与 `{enabled:bool}` 两种返回，桥异常 / 桌面端一律按无需授权处理），未授权时给「去系统设置开启」按钮，从系统设置返回按生命周期 `resumed` 自动重查；没授权时明说「开关打开也读不到任何通知」，不让人误判成连接问题 |
| 诊断日志导出 | 汇总本机 / 对端会话 / 告警 / 审计 / 传输 / 通知 / 剪贴板 / 快捷动作 / 外设会话；含原生接口探测表（ok / empty / error + 取值），中继密钥脱敏；设置页弹窗可复制文本，原生落盘钩子预留 |
| 双向音频链路 | 手机 / 电脑互为音响：Android `AudioPlaybackCapture`（MediaProjection 授权）采系统回放声、`AudioTrack` 外放；Windows WASAPI 采 `eRender` loopback 或 `eCapture` 物理麦克风、渲染端点回放；两侧按协商规格做**位深 / 声道 / 采样率转换**，接收侧有**重排闸门**（乱序归一、缺口跳过） |
| 后台音频保活 | Android 侧 `mediaPlayback` 前台服务 + 部分唤醒锁 + Wi-Fi 锁，锁屏 / 退后台后声音继续走；隐私类采集（麦克风 / 摄像头 / 副屏）退后台即停 |
| 外设角色声明 | 本机真正接通的角色才会出现在能力目录里：`microphone` / `speaker` / `camera` / `extendedScreen`（收音机未落地不声明）。概览页开关是否可用直接跟这一项走，不出现「能用但按钮灰着」 |
| AAC-LC 音频压缩 | 双端走原生编解码：Windows 用 Media Foundation AAC MFT、Android 用 MediaCodec `audio/mp4a-latm`，线上统一 ADTS 帧（头由 `audio_adts.h` / `Adts` 拼装解析）；只有「能编也能解」才进能力表，Dart 侧按帧串行编解码、会话停止即复位，避免残帧串进下一段 |
| 编码如实展示 | 外设卡片写明当前链路真正在用的编码（H.264 / 逐帧 JPEG / PCM16 裸流 / IMA-ADPCM 4:1 / AAC-LC），编码器失灵回落时字面跟着变；不给「智能选择」这种看不出真相的表述 |
| 摄像头（双向） | 电脑：Media Foundation `SourceReader` 出 ARGB32/RGB32 → 协商成 H.264 时走 `h264_encoder` 硬编上行，编不起来逐帧回落 JPEG（`camera_capture.cpp`，支持按序号选多摄、回执带设备名与编码）；手机：Camera2 协商成 H.264 时取 `YUV_420_888` 交 MediaCodec 硬编，否则 `ImageReader(JPEG)` HAL 直出，编码器中途失灵自动换 JPEG 会话重开。两侧同口径长边 ≤960 / 10fps，每帧带 `codec` 标签，Dart 侧按标签走 MJPEG 直显或原生 H.264 解码 |
| 投屏一路（双向，电脑侧可选 H.264） | 手机屏幕 / 电脑主屏都能推给对端，对端卡片内实时预览。手机：Android `MediaProjection` + `VirtualDisplay` + `ImageReader` 真采屏幕；电脑：DXGI `Desktop Duplication` + `CopyResource` 回读 + WIC JPEG（新增 `desktop_capture.cpp`）。两侧同口径：长边 ≤960 / 10fps / JPEG q60，帧在 Dart 侧 `Image.memory` 直接解码（不经原生渲染管线）。预览区宽高比跟会话规格走（1080p→16:9、竖屏→9:16，缺省 16:10），并限高 260 避免撑破卡片；会话停止（本机或对端喊停）当场清最后一帧不留残影；已 `active` 但还没首帧时显示「已连上，等待首帧画面…」而不是空白。**H.264 双向都能吃压缩**：电脑上行用 Media Foundation `CLSID_CMSH264EncoderMFT`（NV12 + CBR + 低延迟、首个 IDR 前拼 SPS/PPS），手机上行用 `MediaCodec` 硬编（RGBA→NV12 的色度取 2×2 平均，与桌面侧同一套 BT.601 系数）；入站方向手机走 `MediaCodec` 解码、电脑走 `CLSID_CMSH264DecoderMFT`（异步 MFT 解锁 + 低延迟 + 真实时间戳，NV12→BGRA→WIC JPEG），解出的画面重新压成 JPEG 交回 Dart，`Image.memory` 渲染路径零改动。能力声明拆成「能编」`supportedVideoEncodings` 与「能解」`supportedVideoDecodeEncodings` 两份，协商按方向取交集（source = 本机能编 ∩ 对端能解），没有原生编解码器的一侧如实不声明，界面上不会出现假开关。编码器建不起来 / 中途失灵就逐帧回落 JPEG 并改标签，原因写进诊断探针 `video.h264.encode` / `video.h264.decode` / `video.h264.capture`。电脑侧采集两条通道：DXGI 桌面复制优先，建不起来自动降级 GDI `BitBlt`（Win7 / 远程桌面 / 老显卡可用，CPU 拷贝更吃资源）。多屏可按 `monitorIndex` 抓指定那块（序号按虚拟屏从左到右；DXGI 走 `EnumOutputs(i)`、GDI 走 `EnumDisplayMonitors` 的屏矩形），缺省抓第一块；系统鼠标指针会在编码前合成进画面（DXGI 复制与 BitBlt 本身都不含光标），`includeCursor:false` 可关。**这两个参数现在有界面了**：概览页外设分区里，对端是电脑时出现「投屏画面：#N 型号 宽×高 · 主屏」按钮（选项 = 自动 + 对端上报的每块屏，序号超出清单会如实标「不在当前清单」）+「合成鼠标指针」开关，改完下一次开流生效并写审计 |
| 手势控制（Android 无障碍） | 手机开「无障碍」里的 DeviceMesh 手势控制后，配对电脑看手机屏幕时可以直接点按 / 拖动 / 滚动（`dispatchGesture` 注入 tap / swipe）。Android 没有系统光标，`pointerMove` 只记录落点、`tap` / `scroll` / `drag` 真正注入；服务没开或系统低于 7.0 时命令如实回 `denied` / `unsupported`，不报假成功。设置页有直达系统无障碍设置的入口 |；对端预览区上的**双击**按双击下发（一次 `pointerMove` 落点 + 带 `doubleTap:true` 的 `pointerTap`，Android 侧第二下 80ms 后异步补发、Windows 侧两次 `SendInput` 间隔 60ms），不再退化成两次独立单击
| 音频重排自适应 | 接收侧抖动缓冲的缺口等待不再写死 240ms：按「缺口超时率」自适应 60–600ms（弱网加长防破音、局域网收紧降延迟），乱序与超时计数驱动，连续干净窗口才降档 |
| 麦克风双向 | 上行：手机 / 电脑麦克风采到对端；下行：对端麦克风的声音从本机输出放出来（电脑侧预热 WASAPI 渲染端点，手机侧走 `AudioTrack`），共用 `playAudioFrame` 与同一套停止释放。手机可以当无线麦，电脑没麦克风也能用 |
| 借声不出声 | 推流期间静音采集端本机输出（Windows `IAudioEndpointVolume::SetMute`、Android `STREAM_MUSIC` 置 0 并记忆原值），停止推流自动复原——「手机当电脑音响」时电脑不再自己响，反之手机也不再自己响 |
| 音频低延迟 | 采集 / 回放块按协商规格的声道与位深算到 20ms（此前约 50ms），缓冲留两块吸收线程唤醒抖动；Windows 回放改为**恒定速率渲染线程 + 1 秒环形缓冲**（写满丢最旧、抽空补静音），不再一包一写 |

### 骨架就位、待真机 / 原生侧车验收

- **诊断回传**：`getDiagnosticEnv` 机型 / 厂商 / 系统版本 / 架构、版本名与 CPU 厂商派生标签、原生探测表真机核对；`exportDiagnosticLog` 真机落盘路径与文件可读性，导出样本回传后回填读数维度。

- **摄像头按设备选择（双端）**：设置页「摄像头 → 选择摄像头」会调原生 `listCameras` 列出真实设备（Windows 设备名 / Android `cameraId`，含外接 USB 与多镜头），按稳定标识保存；采集启动时按 id 精确找那颗，**找不到就如实失败并提示重选**，不悄悄换成默认摄像头。诊断日志新增 `video.camera.devices` 探针（枚举到几颗、分别叫什么）。
- **端到端加密（控制面）**：配对上线后两端各生成临时 P-256 密钥，ECDH + HKDF-SHA256 派生 AES-256-GCM 会话密钥（曲线与 HKDF 全用 pointycastle 纯 Dart，Android / Windows / 测试环境同一套代码）；握手 offer / reply / confirm 三帧走既有控制通道，reply 带对端指纹、confirm 用会话密钥加封，两条交叉校验任一不过即判「可能中间人」并失败；设置页可开关与「重新协商」，显示 16 位等宽指纹与失败原文；媒体面（音视频 / 文件分片）仍是裸流，未套会话密钥。
- **摄像头曝光 / 对焦（Android 采集端）**：设置页可切「曝光自动 / 手动」「对焦自动 / 手动」，手动时出滑杆（曝光 1–200ms、焦距 0–10 dip），改完立刻对现役预览会话生效（换重复请求、不重建会话）；手动曝光会同时关掉 AE 模式，API 28 以下焦距只能锁焦并在回执里写清。Windows 端走 DirectShow 的 IAMCameraControl（Media Foundation 采集源通常也实现它）：曝光按驱动要求的 log2(秒) 下发并按量程夹住，对焦按设备量程归一并写明「未做米制标定」；内置 / 虚拟摄像头不提供该接口时回执如实写 `unsupported` + 原因，诊断 `video.camera.controls` 分开标注「摄像头未提供 / 未启动采集」。
- **摄像头前后置**：手机当电脑摄像头时可切前置 / 后置（`facing` 顶层参数交给 Android 侧车，H.264 失灵回落 JPEG 重开时仍用同一颗镜头），概览页外设分区给「摄像头：前置 / 后置」两个 chip。Windows 按设备枚举摄像头、没有前后之分，不显示该开关。
- **外设串流**：摄像头 / 收音机 / 副屏扩展的真实采集、编码与渲染（音频两个方向已从「骨架」推进到「代码闭合、待听感验收」）。副屏预览的触摸回传已落地：在投屏画面上点按 / 拖动 / 滚轮会换算成归一化坐标下发 `pointerMove(x,y)` / `pointerTap` / `pointerDrag` / `pointerScroll`，电脑按虚拟屏尺寸换算成像素注入（Win 30ms 节流，start/end 不节流避免松手丢失）；本机推屏给别人时自动不挂手势。外设会话起停 `peripheralStart` / `peripheralStop` 已双端落地（喇叭 sink 预热渲染端点、喇叭 / 麦克风 source 校验采集端点，摄像头 / 收音机 / 副屏仍如实回 unsupported）。
- **音频真机验收**：真实出声 / 出麦、恒定速率渲染线程（避免缓冲欠载导致的轻微断续）、Opus / AAC 压缩编码、时间戳参与回放时钟对齐、各厂商 ROM 的省电白名单表现。
- **Windows 被控命令**：真实 Win32 执行（音量 / 亮度 / 进程 / 休眠 / 重启 / 锁屏 / 亮熄屏等）、Windows 蓝牙枚举（WinRT / WMI）。
- **亮度三条路**：内置面板 WMI → 外接屏 DDC/CI → 显卡伽马表。前两条是真实背光，很多台式机和转接屏都不应答；第三条把伽马表按系数缩放，能立刻看出效果、也能读回自己设过的值（前两条恢复可用时自动把伽马表写回原值，不会叠加变暗）。
- **真机闭环**：视频解码渲染、弱网自适应与续流、E2EE 握手。
- **电池白名单**：设置页可查「是否不受电池优化限制」并拉起系统授权页，诊断日志含 `keepalive.batteryExempt`。
- **后台加固**：Android `SessionKeepAliveService`（`dataSync` 前台服务 + `START_STICKY` + 高性能 Wi-Fi 锁）托住通道，回前台自动补齐发现/直连/心跳；设置里可关。
- **传输体验**：文件页直接显示接收目录，设置页可把它改到自己认得的文件夹（系统目录选择器，改完立刻生效，可一键恢复默认）；上传失败的任务卡带「重发」，点开自动填好原路径。
- **文件真的能传了**：文件页「Transfers」右侧可发本机文件，分片经 `fileChunk` 信令通道（8 KiB/片，自带偏移、总长、CRC32），接收端先写 `.part` 收齐再改名，文件名清洗防目录穿越，进度与失败原因都进任务卡。
- **选文件不用背路径**：文件页「发送本机文件」直接调系统文件选择器（`file_selector`，Android/Windows 各自原生对话框），支持一次多选、按顺序逐个发；平台没有实现端时自动退化成手填路径，不会点了没反应；部分文件读不到会如实报失败个数。
- **断点续传真的接得上**：发送前先发 `fileProbe` 问对端「你收到哪了」，对端按 `.part` 长度回 `fileProgress`，发送端从中断偏移起发，前面字节不重传；对端已收满则直接收尾，400 ms 内不回话就按从头发兜底。
- **文件传输走独立 TCP 直连**：探测到对端文件端口（37024）就连一条独立链路，64 KiB 一片直发（`file_tcp_link.dart`，4 字节长度前缀定界，半包/粘包都有处理），不再挤信令通道；连不上自动回落 base64 分片。收齐由对端回执确认，超时如实报「未确认」而不是假装成功；任务卡上直接标出这次是「直连 TCP」还是「信令分片」，并给出平均速率。
- **Wake-on-LAN 唤醒 + 中继代发**：设备页对已配对电脑显示网卡 MAC 与「唤醒」，发 102 字节魔术包到全局广播 + 按对端地址推出来的 /24 定向广播，同一地址连发 3 次；目标不在同网段时，可点「通过 <在线节点> 唤醒」请局域网里还活着的节点代发（`DeviceCommand.systemWake`，`Permission.powerWake` 完整档才放行）。目标机需在 BIOS 与网卡驱动里开启 WoL（关闭「快速启动」）。
- **系统控制面板**：概览页一键「熄屏 / 亮屏」——只在对端声明 `displayPower` 时可用，点一下切换文案与图标并回传 `{on: bool}`。它与休眠不同：只关显示器，系统与下载照常跑。
- **亮屏 / 熄屏**：Windows 端广播 `WM_SYSCOMMAND` + `SC_MONITORPOWER`（熄屏 2 / 亮屏 -1），只关显示器、系统与下载照常跑；手机端因需设备管理员授权暂不提供。锁屏 / 休眠 / 重启 / 注销四个原生接口已实现（`LockWorkStation` / `SetSuspendState` / `ExitWindowsEx`），按高危档规则待在真机验收后开放面板入口。
- **自动更新**：设置页「检查更新」→ 比对 GitHub Releases 的 tag → 下载（Windows 取 `*-setup.exe`，安卓取 arm64 APK）→ 先验大小与 SHA-256，不符不落盘 → 交给系统安装器。SHA-256 是自带的纯 Dart 实现，不引第三方包；版本号用测试和 pubspec 对齐，防止「装了新版还提示更新」。
- **同名文件不互相覆盖**：收文件落盘前先避让（撞名变 `报告 (1).pdf`，按最后一个点拆主干/后缀，Windows/Android 不区分大小写），已有同名 `.part` 则沿用原名续传，收尾再确认一次防并发顶掉。
- **安卓自定义接收目录（SAF）**：设置里挑一个系统文件夹（`ACTION_OPEN_DOCUMENT_TREE` + 持久化授权），收完自动导一份进去，文件页也能手动「存到文件夹」；文件系统自己加序号，天然不覆盖。
- **文件传输引擎**：分片自带偏移/总长/CRC32，断点续传与坏片重传走状态机（`file_chunk_codec.dart`、`file_transfer_engine.dart`，33 条用例）；通道与文件读写全部注入，二进制直连与信令通道复用同一套逻辑。
- **尺寸跟着内容走**：指标区用 `AdaptiveGrid`（Wrap + 宽度算列 + 高度取内容）替代固定宽高比网格；动作抽屉、声音端点弹窗、占位条一律「上限约束」而非固定宽高，不再出现大盒子装两行字。
- **电脑 GPU 指标**：占用/显存走系统 PDH `GPU Engine` 计数器（NVIDIA/AMD/Intel 通用、免 SDK），温度/功耗走动态加载的 `nvml.dll`；诊断日志含 `gpu.engine`、`gpu.nvml`、`gpu.source` 三项通路自检。
- **声音落到哪台音响**：对端可列输出端点（`audioOutputList`）并指定端点（`audioOutputSet`），回执带 `data` 回传清单；Windows 走 IMMDeviceEnumerator，Android 走 AudioTrack.setPreferredDevice。
- **授权弹窗**：对端要征用本机摄像头 / 麦克风 / 喇叭时本地弹窗征询，拒绝即回落 `peripheralStop`，同一会话不重复打扰。
- **回声消除（双端）**：Android 麦克风采集自动挂 `AcousticEchoCanceler` + `NoiseSuppressor`，按设备实际 `enabled` 状态回执，诊断日志含 `audio.aec` 自检；Windows 没有系统级 AEC，改用自研软件 AEC（`aec_core.h`，512 阶 NLMS + 双讲保护，参考信号按渲染延迟从历史取窗对齐，本地实测纯回声 ERLE 19.9dB、双讲时语音保留 0.87），设置页「回声消除」开关双端生效、关掉时回执如实写「已被设置关闭」。
- **音频已压缩**：IMA-ADPCM 4:1（Dart 侧纯算术、双端同构）把 PCM16 约 1.4Mbps 压到约 350kbps；再往上是 AAC-LC（Windows MF MFT / Android MediaCodec），48kHz 立体声 128kbps，「能编能解」才声明。Opus 仍缺原生编码器。
- **画质自适应已闭环**：接收端按实测帧率 / 缺帧率自动给采集端下发 `videoQualitySet`（JPEG 质量 + 帧率上限），Windows / Android 双端热调不重启采集，卡片上直接显示当前档位。
- **敏感值加密已落地**：设备 ID 与中继令牌经原生后端加密落盘——Windows 走 DPAPI（当前用户作用域），Android 走 Keystore AES-256-GCM（密钥在 TEE / StrongBox）；原生不可用时回退明文且不丢值，诊断日志含 `secret.dpapi` 自检。
- **真机读数核对**：通知 / 剪贴板 / 媒体真机对齐、硬件明细受限项、UDP 发现真机根因。

> 真机勾验清单见 [`docs/20`–`26`](docs/26-real-device-landing-playbook.md)；逐项缺口拆解见 [`docs/18`](docs/18-unfinished-tasks-breakdown.md)。安装与联调步骤见 [USAGE.md](USAGE.md)。

---

## 架构分层

```
┌───────────────────────────────────────────────────────────────┐
│ 应用层  Flutter App（apps/mobile · apps/desktop）               │
│  设备列表 · 遥测面板 · 控制面板 · 文件浏览器 · 配对 / 授权管理    │
├───────────────────────────────────────────────────────────────┤
│ 协议层  packages/ds_protocol                                    │
│  设备身份 · 遥测 / 硬件模型 · 命令枚举 · 权限位 · 文件元数据     │
├───────────────────────────────────────────────────────────────┤
│ 通道层  packages/ds_control · apps/relay                        │
│  设备发现 / 心跳 · P2P TCP 直连 · 中继回连 · 媒体流通道 · 加密  │
├───────────────────────────────────────────────────────────────┤
│ 采集层  packages/ds_sensor · 端侧原生通道（Kotlin / C++ 侧车）  │
│  Windows: CPU 占用/频率/温度 · 内存/存储 · 风扇 · 网络上下行 · 音量/亮度 · 进程 │
│  Android: 电池/温度/电压电流功耗 · CPU/内存/存储 · 网络上下行 · 音量/亮度      │
└───────────────────────────────────────────────────────────────┘
```

对等节点之间经局域网直连通信；中继只做发现、心跳与端点交换，P2P 打不通时兜底转发业务数据。

---

## 仓库结构

```
device-mesh/
├── apps/
│   ├── mobile/            # Flutter Android 客户端（main.dart + android_sensor_collector）
│   │   └── android/app/src/main/kotlin/com/devicemesh/mobile/
│   │       └── MainActivity.kt        # Android 原生侧车：采集 / 命令分发骨架
│   ├── desktop/           # Flutter Windows 客户端（main.dart + desktop_sensor_collector）
│   │   └── windows/runner/
│   │       └── mesh_platform_handler.{h,cpp}  # Windows 原生侧车：WMI / Win32 骨架
│   └── relay/             # Node 22 零依赖信令 / 中继服务（node:test）
│
├── packages/
│   ├── ds_protocol/       # 共享协议：设备模型、遥测 / 硬件信封、命令枚举与权限位
│   ├── ds_sensor/         # 采集抽象：端侧平台实现接口，输出标准遥测
│   ├── ds_control/        # 控制通道抽象：会话状态、命令下发、回执、链路与加密
│   ├── ds_ui/             # 共享 UI：主题、液态玻璃面板、开关与看板组件
│   └── ds_app/            # 应用层状态仓与双端复用页面、视图模型、l10n 字典
│
├── infra/
│   └── wol-gateway/       # WoL 网络唤醒中继说明与脚本占位
├── docs/                  # 立项方案 / 架构 / 选型 / 路线 / 台账 / 真机清单（01–26）
├── .github/workflows/     # analyze · build-android · build-desktop 三条 CI 流水线
├── melos.yaml             # Melos 工作区：统一管理 apps/* 与 packages/*
├── USAGE.md               # 下载产物 → 安装 → 双端配对联调使用教程
└── LICENSE                # MIT
```

### 包职责一览

| 包 | 职责 | 关键内容 |
|---|---|---|
| `ds_protocol` | 消息协议与领域模型 | 设备身份、遥测、硬件快照、命令 / 权限枚举、文件与外设声明、脏 JSON 兜底解码 |
| `ds_sensor` | 采集抽象 | 端侧平台采集接口、指标键元数据、短时历史缓冲 |
| `ds_control` | 通道与控制 | 会话状态机、P2P / 中继通道、命令分发与回执、音频 / 视频 codec、抖动缓冲、E2EE |
| `ds_ui` | 共享界面 | 主题 Token、玻璃面板、指标卡片、开关、显示器 / 文件 / 媒体等通用组件 |
| `ds_app` | 应用层 | 状态仓、收件箱分派、本机身份与能力、页面视图模型、中英文字典 |

---

## 技术栈

| 组件 | 版本 / 路径 | 说明 |
|---|---|---|
| Flutter | 3.50.2 · `$HOME/flutter` | stable 渠道 |
| Dart | 3.14.2 | 跟随 Flutter |
| JDK | 17 · `$HOME/jdk17` | Android 构建要求 17+ |
| Android SDK | `$HOME/android-sdk` | platform-tools、build-tools 与 platforms 33–36 |
| Node | 22 · `apps/relay` | 零依赖信令 / 中继，内置 `node:test` |
| 原生侧车 | Kotlin（Android）/ C++（Windows） | 经 MethodChannel 与 Dart 层通信 |

---

## 快速开始

### 1. 引导工作区并拉取依赖

```bash
dart pub global activate melos
melos bootstrap        # 等价于 melos pubget，解析所有包依赖
```

### 2. 静态分析

```bash
melos analyze
# 或逐包：cd packages/<pkg> && flutter analyze
```

### 3. 运行测试

```bash
# 五个共享包纯 Dart 单测
flutter test packages/ds_protocol packages/ds_sensor packages/ds_control \
  packages/ds_ui packages/ds_app

# 双端壳
cd apps/mobile  && flutter test
cd apps/desktop && flutter test

# 中继服务端（Node 内置 test runner，零依赖）
cd apps/relay && node --test --test-force-exit test/index.test.js
```

### 4. 构建产物

```bash
# Android Release APK（当前环境可出包）
cd apps/mobile && flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk

# Windows 安装包
# ⚠️ 桌面端必须在 Windows 工具链构建；Linux 无法交叉编译，
#    需在 Windows 机器或 Windows Runner 上执行：
cd apps/desktop && flutter build windows --release
```

> CI 三条流水线：`analyze`（格式检查 + 静态分析 + 单测门禁，无产物）、`build-android`、`build-desktop`。产物下载见 [USAGE.md](USAGE.md)。

---

## 组网与默认端口

| 端口 | 协议 | 用途 |
|---|---|---|
| 37021 | UDP | 局域网广播发现 |
| 37022 | TCP | 设备间 P2P 直连控制 / 信令帧 |
| 37023 | TCP | 外设媒体流独立端口（server 常驻复用） |
| 37024 | TCP | 文件传输直连端口（64 KiB 分片，起不来时回落信令分片） |
| 8760 | HTTP | 跨网中继 / 信令服务（`PORT` 环境变量可覆盖） |

> 同网段直连需要放行 37021–37024；模拟器默认 NAT 模式入站可能受限，建议桥接 / 直连同网段；跨网不通时填中继地址兜底。

---

## 文档导航

| 文档 | 内容 |
|---|---|
| [01 · PRD](docs/01-prd.md) | 定位、痛点、用户故事、范围与目标 |
| [02 · 竞品对标](docs/02-competitive-analysis.md) | 监控 / 远程控 / 生态协同产品对比与差异化 |
| [03 · 系统架构](docs/03-architecture.md) | 分层架构、组网拓扑、数据流、协议骨架 |
| [04 · 技术选型](docs/04-tech-stack.md) | Flutter、端侧通道、通信栈与依赖原则 |
| [05 · 功能清单](docs/05-feature-list.md) | P0 / P1 / P2 分级功能与约束 |
| [06 · 路线图](docs/06-roadmap.md) | M0 → V3 分期里程碑与验收标准 |
| [07 · 风险与约束](docs/07-risk-and-constraints.md) | 平台硬约束、风险登记与合规底线 |
| [08 · 安全权限模型](docs/08-security-permission-model.md) | 权限位、授权矩阵、审计与文件只读规则 |
| [09 · 云端开发与 CI](docs/09-cloud-dev-and-ci.md) | Codespaces 环境、Actions 工作流与质量门禁 |
| [10 · 桌面集成](docs/10-desktop-integration.md) | 自启开关、内置卸载清理、零配置交付形态 |
| [11 · 原生侧车](docs/11-native-sidecar.md) | 采集 / 控制通道接口、命令映射与验收清单 |
| [12 · 用户诉求与功能延伸](docs/12-user-needs-and-extension.md) | 远控 / 监控 / 协同调研、能力边界与 P0 / P1 / P2 延伸 |
| [13 · 双端横竖屏响应式](docs/13-responsive-ui.md) | 平台 × 方向 × 宽度断点矩阵、导航与看板布局规则 |
| [14 · 真实数据源接入](docs/14-real-data-integration.md) | 假数据清理、本机采集与中继接入、后端待补清单与真实性缺口 |
| [15 · 外设串流落地计划](docs/15-peripheral-rollout-plan.md) | 音视频外设端到端阶段分解、环境约束与里程碑顺序 |
| [16 · 全面体检报告](docs/16-health-checkup.md) | 静态审查 + 已运行验证的健康度诊断 |
| [17 · 优化路线实施流程](docs/17-optimization-workflow.md) | 开发 / 测试执行清单与迭代口径 |
| [18 · 未落地任务台账](docs/18-unfinished-tasks-breakdown.md) | 缺口逐条拆解、子步骤、阻塞标注与迭代记录 |
| [19 · 兼容性矩阵](docs/19-compatibility-matrix.md) | 平台 / 网络 / 显示 / 能力落地对照 |
| [20 · M-A 控制链路真机清单](docs/20-m-a-real-device-checklist.md) | 控制链路上机勾选表与回传材料口径 |
| [21 · M-B 音频真机清单](docs/21-m-b-audio-real-device-checklist.md) | 音频双向联调上机勾选表 |
| [22 · 阻塞项联网调研参考](docs/22-blocked-references.md) | 官方 API / 开源项目对照、采集渲染与加密选型路线 |
| [23 · M-C 视频 / 副屏真机清单](docs/23-m-c-video-real-device-checklist.md) | 采集、解码渲染与副屏触摸回传上机勾选表 |
| [24 · M-D 编解码 / 安全真机清单](docs/24-m-d-codec-security-real-device-checklist.md) | 编码协商、自适应、续流、E2EE、加密存储上机勾选表 |
| [25 · M-E 工程化收尾真机清单](docs/25-m-e-engineering-real-device-checklist.md) | 蓝牙、读数、自启、文件互访、分包与兼容矩阵上机勾选表 |
| [26 · 真机落地总手册](docs/26-real-device-landing-playbook.md) | 上机导航 + 分步勾验总册 |

---

## 设计红线（架构层强制）

- **不提供远程关机入口**：只允许休眠 / 重启，避免关机后失联。
- **文件互访只读**：可浏览、可复制；禁止删除 / 移动 / 重命名 / 覆盖。
- **默认最小权限**：新配对仅可查看遥测，控制权限逐项显式授予。
- **自启由用户决定**：是否随系统启动由设置开关控制，默认不自启；内置一键卸载，注册表 / 配置 / 缓存清理无残留。
- **不做隐蔽监控**：不绕过系统权限，不采集功能无关的敏感数据。

## License

[MIT](LICENSE)
