# 18 · 未落地任务细分台账（结合优化流程）

> 承接 `docs/16` 体检报告、`docs/17` 优化流程、`docs/15` 外设落地计划。本文把**尚未落地的任务**逐条拆成可执行 ticket：现状缺口、子步骤、前置依赖、执行环境、验收标准、回归点、阻塞标注。
> 口径：只记录真实代码现状；Dart 骨架已落地但原生未接通的，明确区分「骨架在」与「原生空」。云端 Linux 无法真机/编译 Windows 项，标注「阻塞/待验证」。
> 基线（已运行）：ds_protocol 96、ds_sensor 11、ds_control 152、ds_ui 30、ds_app 179、relay 30；analyze 0 issue。

## 1. 未落地任务总览

| 编号 | 任务 | 当前现状 | 执行环境 | 对应阶段 | 阻塞/待验证 | 优先级 |
|---|---|---|---|---|---|---|
| A-01 | 控制链路真机闭环（发现/直连/配对/采集/命令回执） | Dart 链路与会话层完整；真机网络与回包待验证 | Android 真机 + Windows PC | 阶段0/阶段1 | 部分阻塞 | P1 |
| A-02 | 局域网发现 EPERM 根因闭环 | 诊断已可读化；真机根因未确认 | Android 真机 | 阶段1 | 阻塞 | P1 |
| B-01 | Android 音频采集→编码→通道→回放全链路 | AudioRecord/AudioTrack 骨架 + 规格透传落地；编码/抖动缓冲/真机联调未通 | Android 真机 | 阶段5 M-B | 部分阻塞 | P1 |
| B-02 | Windows WASAPI 系统声采集与渲染回放 | loopback 采集 + 渲染回放 + 物理麦 eCapture 采集已落地；Dart 侧端点选择透传与真机音质/资源释放待验 | Windows 编译环境 | 阶段5 M-B | 部分阻塞 | P1 |
| C-01 | Android Camera2 摄像头预览帧循环 | Camera2 已升级为 JPEG 直出：HandlerThread + ImageReader(长边≤960,ImageFormat.JPEG) + openCamera + CaptureSession + 重复请求 + JPEG_QUALITY=60，帧经 onVideoFrame 上行 MJPEG（节流 10fps），CI build-android 通过；真机画面/前后摄切换/规格协商待验收（见 58 段） | Android 真机 | 阶段5 M-C | 部分阻塞 | P2 |
| C-02 | Android MediaProjection 副屏帧循环 | 桥接占位；落地规格已回填 docs/22（前台服务组件/授权回调/WindowMetrics 尺寸/Callback 释放/令牌约束）；VirtualDisplay 帧循环与服务组件待真机落地 | Android 真机 | 阶段5 M-C | 阻塞 | P2 |
| C-03 | Windows Desktop Duplication 屏幕采集 | 占位；桌面复制会话未实现 | Windows 编译环境 | 阶段5 M-C | 阻塞 | P2 |
| C-04 | 双端视频解码渲染 + 副屏触摸回传 | 渲染桥接入骨；纹理/Surface 显示与坐标回传未打通 | 双端联调 | 阶段5 M-C | 阻塞 | P2 |
| D-01 | 真实音视频编解码器接入（Opus/AAC、H.264/H.265） | 仅 PCM16/rawYuv 裸帧；协商骨架在 | 侧车 + 双端 | 阶段5 M-D | 阻塞 | P2 |
| D-02 | 自适应码率/分辨率/帧率 + 抖动缓冲 | 丢包/乱序统计在；Dart 抖动缓冲排序器（乱序重排/缺口超时/溢出丢旧）+ 自适应单步建议模型已落地（单测覆盖）；原生缓冲与真机码率生效待侧车 | 侧车 + 双端 | 阶段5 M-D | 部分阻塞 | P2 |
| D-03 | 串流断线重连与通道重建续流 | 状态机守卫在；重建后续流待联调 | 双端联调 | 阶段5 M-D | 阻塞 | P2 |
| D-04 | 真实端到端加密（密钥交换 + 对称加密） | 控制面握手真实落地：ECDH P-256（pointycastle 纯 Dart）+ HKDF-SHA256 + AES-256-GCM，握手 offer/reply/confirm 走通道，双端指纹交叉校验，设置页可开关与重新协商；媒体面仍走各自裸流通道（未套会话密钥），真机跨端指纹一致性待验（G-09） | 双端 | 阶段4 | 控制面已落地，媒体面待接 | P1 |
| E-01 | Windows 蓝牙枚举 | 返回空列表；WinRT/WMI 未接入 | Windows 编译环境 | 阶段5/近期 | 阻塞 | P2 |
| E-02 | Windows 受控命令真实 Win32 执行 | 已落地 13 项：媒体五键 / 主音量 / 亮度（WMI+DDC）/ 指针四件 / 组合快捷键 / 文本输入 keyText（SendInput UNICODE，待真机验收前台窗口输入）；进程/会话/启动应用/脚本等其余命令仍回 unsupported | Windows 编译环境 | 阶段5/近期 | 部分阻塞 | P2 |
| E-03 | Android 通知/剪贴板/媒体真机读数核对 | Dart 出口在；授权后真机条目待核对 | Android 真机 | 阶段3 | 待验证 | P2 |
| E-04 | 辅助功能/设备管理员类输入命令 | 命令枚举在；特殊权限与真实执行未验收 | Android 真机 | 阶段5 | 阻塞 | P3 |
| E-05 | 原生加密存储后端（Keystore/DPAPI） | `EncryptedSecretStore` AES-GCM 包装已落地（写入加密 base64 落盘、读出解密，单测覆盖）；密钥由外部注入，Keystore/DPAPI 密钥托管后端待原生 | 双端 | 阶段4 | 部分阻塞 | P1 |
| F-01 | 崩溃/性能监控接入 | 全局错误捕获、可插拔上报通道抽象、性能基线模型已落地；fps/内存真机读数与后端上报待阶段6 | 双端 + 服务端 | 阶段1/阶段6 | 部分落地 | P2 |
| F-02 | 兼容性矩阵（版本/机型/网络拓扑） | 已成册 `docs/19`（平台/显示/能力对照）；机型/ROM/真机可达性待补 | 测试 | 阶段6 | 部分落地 | P3 |
| F-03 | 国际化文案抽离 | ds_ui/ds_app 视图与组件标签、枚举标签、模板、仓库文案已字典化；delegates 与语言切换随动已落地；英文为最小可切换集，真机双语言表现待核对 | 双端 | 阶段6 | 部分落地 | P3 |
| F-04 | 分架构包体积裁剪 | ✅ CI 已验证分包：arm64-v8a 18.71MB / armeabi-v7a 16.43MB / x86_64 19.95MB（原 fat 52.3MB）；真机装机兼容待核 | 双端/CI | 阶段6 | 部分落地 | P3 |
| F-05 | 能力面一致性自动校验 | 目录+校验+单测已落地；新增命令需真机验收后入目录 | CI/单测 | 阶段1 | 云端已落地 | P1 |
| F-06 | 中继鉴权加固（阶段1 止血） | 时序安全比较+Bearer 规范化+未配令牌告警+宽松模式来源限制已落地；公网强制鉴权/限流待部署侧收口 | 服务端 | 阶段1 | 云端部分落地 | P1 |
| F-07 | 开机自启动设置项 | 原生接线已落地：Android `BootReceiver`（BOOT_COMPLETED/QUICKBOOT_POWERON，读原生 prefs 开关拉起主界面）+ Windows HKCU `Run` 注册表项写/删；UI 开关启用、设置变更经 `setAutoStart` 下发两端侧车。真机后台拉起受厂商省电/后台启动策略限制、注册表项随安装器生效，待目标机型/PC 验收 | Android 真机 + Windows | 阶段5/阶段6 | 部分落地 | P3 |
| F-08 | 文件互访 / 目录浏览通道 | 协议新增 `fileList`/`fileTransfer` kind，仓库入站分发骨架已接（fileRead/fileCopy 校验后入库；空任务 ID 脏任务丢弃不入队；未授权记 denied 审计；脏条目过滤）；传输任务方向/字节量/失败原因已上屏；原生目录遍历/分片收发/断点续传/文件选择发起动作待侧车 | 双端 + 协议 | 阶段5/待定 | 部分阻塞 | P3 |
| F-09 | 诊断日志导出 | Dart 快照聚合 + 可读文本 + 设置页可复制兜底已落地；原生 `getDiagnosticEnv`/`exportDiagnosticLog` 钩子已接，Android 机型/厂商/版本、Windows OS 版本号与真机落盘路径待联调核对 | 双端 | 阶段5/阶段6 | 部分落地 | P3 |

> 优先级：P1 主流程/安全/高频；P2 一致性/体验/覆盖；P3 打磨项。阻塞项必须在对应原生/真机环境完成验收后核销。

## 2. A 组 · 控制链路真机闭环（无需新原生开发）

### A-01 控制链路真机闭环

**目标**：先确认「发现—直连—配对—遥测—命令」控制网在真机真通，排除后续串流被基础链路问题干扰。

> 上机逐项勾选表与回传材料口径见 [20 · M-A 控制链路真机复测清单](20-m-a-real-device-checklist.md)。

**现状缺口**：Dart 链路装配、会话、权限、回执、超时兜底已落地；真机 Socket 生命周期、双向读数、命令回执未在真机验证。

| 子步骤 | 动作 | 前置依赖 | 环境 | 验收标准 |
|---|---|---|---|---|
| A-01.1 | 双端同网段启动，确认自动发现；失败时手动直连 `IP:37022` 兜底并完成配对授权 | 阶段0 基线 | Android + Windows | 设备页出现对端；概览通道标识为局域网直连/中继；无 EPERM/通道错误 |
| A-01.2 | 核对遥测/进程/蓝牙双向出数：选中对端看指标，对端也看本机读数 | A-01.1 | 双端联调 | 双向可见；空态能区分「未收到帧」与「对端无读数」 |
| A-01.3 | 逐条核对 Android 9 项被控命令回执（音量/亮度/闪光灯/响铃/媒体 Next/Previous/PlayPause/Stop/MuteToggle） | A-01.1 | Android 真机 | 回执 success，不回 unsupported |
| A-01.4 | 记录诊断日志基线：LAN 错误、链路状态、在途命令留档，作为后续对照 | A-01.1 | 双端联调 | 诊断面板可追溯本轮状态 |
| A-01.5 | 已知问题登记 `docs/14` 遗留表；未通过项标注阻塞 | A-01.2–4 | 文档 | 遗留项可追踪 |

**回归点**：本机采集入库、无通道失败、桥接未接回 unsupported、审计渠道标签、配对邀请可见性、选中不抢占。

**风险**：旧包可能含已修复问题；必须先用最新 main 复测排除（见 G-01）。

**本轮云端收口（commit `6fe5d6f`，纯代码，已单测回归）**：
- 出站命令审计渠道标签由写死 `channel` 改为跟随会话 `_channelLabelOf(peerId)`，与入站审计口径一致，真机排查可区分直连/中继。
- 周期本机上报（遥测/进程/蓝牙/能力）只投递在线对端，离线会话不再积压消息。
- 诊断出口已核对齐备：`diagnosticsFor`（peerSeen/online/channel/hasControlChannel/lastError/issues）、`linkStatus`、`hasInFlight`、`lastReceiptOf`、`lanStatus`/`lanBroadcastError`/`lanMulticastError`，设备页与设置页均已呈现。
- **仍待真机验证（云端不可替代）**：A-01.1 发现/直连/配对、A-01.2 双向读数、A-01.3 九项命令回执；A-01.4 诊断基线需在真机留档后回填。

### A-02 局域网发现 EPERM 根因闭环

**目标**：定位 `SocketException EPERM errno=1, 0.0.0.0:37021` 真机根因，给出可执行规避。

**现状缺口**：错误已映射为可读诊断；真机根因（权限被拒 / 仅移动数据 / ROM 后台 UDP 限制）未闭环。云端不可复现。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| A-02.1 | 真机系统设置核对附近设备/本地网络权限是否授予；被拒则二次引导授权 | Android 真机 | 权限状态可查；未授予有引导文案 |
| A-02.2 | 确认手机是否连 WiFi（非纯移动数据）；记录当前网络接口与地址 | Android 真机 | 无网卡时诊断提示手动直连 |
| A-02.3 | 若为 ROM 后台 UDP 限制，记录限制表现与规避（前台使用/加白名单） | Android 真机 | 限制有结论与规避路径 |
| A-02.4 | 手动 TCP 直连 `IP:37022` 作为绕过 UDP 发现的兜底验证 | 双端联调 | 直连可建链 |

**阻塞标注**：根因需真机确认；云端无法判定是权限、网络还是 ROM 策略。

## 3. B 组 · 音频双向（M-B，价值最高、链路最短）

### B-01 Android 音频采集与回放链路

**Dart 层现状（已静态审查 + 单测覆盖，云端可验证）**：`AudioFrame`/`encodeAudioFrame`/`AudioFrameDecoder`（魔数校验、半包粘包、脏帧/超长丢弃、序号大端）闭环；`BinaryStreamChannel` 按 audio/video 分信封封拆帧；仓库 `handleNativeAudioFrame`（source 采集帧 → 通道 send）与 `_wireSinkBridge`（sink 入站帧 → `playAudioFrame` 桥接）接线；会话挂载/重挂/解绑释放、通道关闭、质量统计（丢包/乱序）、断线重连恢复、规格协商（`AudioStreamSpec` 落参）均有单测。媒体 TCP 监听套接字（37023）服务端常驻复用：麦/喇叭等多角色会话共用同一监听，统一 accept 后按等待队列分派入站连接，不再为每条会话重复 bind 触发同端口冲突；无匹配会话时连接直接关闭。

**原生侧未通（阻塞待真机）**：`AudioRecord` 真实采集循环、`AudioTrack` 真实回放未接通；编码器当前仅 PCM16，Opus/AAC 编码未落地；抖动缓冲与乱序重排由原生回放轨道负责；重复启停/解绑/退出的原生资源（麦克风、回放轨道）释放待真机核对。

| 子步骤 | 动作 | 前置依赖 | 环境 | 验收标准 |
|---|---|---|---|---|
| B-01.1 | 采集：`AudioRecord` 块 → 编码器 → 流通道；对齐采样率/声道/位宽 | A-01 控制链路 | Android 真机 | 麦克风帧稳定上行；规格双端一致 |
| B-01.2 | 回放：通道帧 → 解码器 → `AudioTrack`；接抖动缓冲与对齐 | B-01.1 | Android 真机 | 手机外放下行可出声，无明显爆音 |
| B-01.3 | 重复启停/解绑/退出资源释放核对：麦克风、回放轨道无泄漏 | B-01.1 | Android 真机 | 停止/解绑/dispose 后原生资源释放干净 |
| B-01.4 | 音频双端联调：延迟、断续、单声道/立体声、断线恢复后出声 | B-01.2 | 双端联调 | 通话级可用；断网恢复自动重连出声 |

**回归点（Dart 层已覆盖）**：音频帧信封/拆帧器、`BinaryStreamChannel` 双信封、source 帧只投 source 会话、sink 回放仅触发一次且 source 不挂回放、通道先挂载会话后激活重挂桥接、会话移除后通道与质量统计归零。

### B-02 Windows WASAPI 采集与回放

**现状**：loopback 系统声采集与渲染回放均已落地（见 13.ag）；麦克风物理端点（eCapture）采集在 `StartAudioCapture` 按 `source` 参数化（见 13.ai T3），Dart 侧 `_nativeStartSource` 对麦克风角色透传 `source='mic'`，端点选择链路已闭合；Dart 仓库映射已把 speaker 作为 source 的会话接到 `startSystemAudioCapture`/`stopSystemAudioCapture`（缺省采 loopback，不传 `source='mic'`），与 microphone 物理麦克风轨道互斥；真机音质、抖动与资源释放待验收。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| B-02.1 | WASAPI loopback 采集系统回放声，替换 `startSystemAudioCapture` 占位 ✅ 已落地 | Windows 编译环境 | 电脑系统声可采集上行 |
| B-02.2 | WASAPI 渲染回放替换 `playAudioFrame` 占位 ✅ 已落地 | Windows 编译环境 | 电脑可外放对端音频 |
| B-02.3 | 停止即释放 COM/设备资源，无句柄残留 ✅ 已落地 | Windows 编译环境 | 采集线程 join 后释放 capture/client/format；回放资源随析构释放 |

**阻塞标注**：云端 Linux 无法编译 Windows exe，必须在 Windows 工具链验收。

## 4. C 组 · 视频采集与副屏（M-C）

> 上机逐项勾选表与回传材料口径见 [23 · M-C 视频 / 副屏真机复测清单](23-m-c-video-real-device-checklist.md)；官方 API 与开源对照见 [22 · 阻塞项联网调研参考](22-blocked-references.md) 第 3 节。

### C-01 Android Camera2 摄像头预览帧循环

**Dart 层现状（已静态审查 + 单测覆盖，云端可验证）**：`VideoFrame`/`encodeVideoFrame`/`VideoFrameDecoder`（魔数校验、半包粘包、脏帧/超长丢弃、关键帧 flags、seq/ts 大端、未知编码回落 h264）闭环；`BinaryStreamChannel` 按角色分 video 信封、`keyFrame` 回调、入站 `VideoFrameDecoder` 拆帧并透传 seq；仓库 `handleNativeVideoFrame`（source 视频分流）与 `_wireSinkBridge`（camera/extendedScreen → `renderVideoFrame` 渲染桥接、`videoSpec` 透传）接线；触摸回传 `sendPointerInput` 白名单（pointerMove/Tap/Scroll/Drag + keyText），非输入类命令回 `invalidArg`；质量模型 `StreamQualityStats` 含 fps/bytesPerSec(码率)/jitterMs/packetLoss，仓库采样器真实计算 fps/码率/抖动。

**Dart 层待补缺口（静态审查，待决策落地）**：
- **C-gap-1（释放，P2，Dart 侧已预留 / 原生轨道待落地）**：视频 sink（camera/extendedScreen）会话停止/解绑/dispose 时，Dart `_sinkStopNativeMethod` 已对称预留 `stopVideoRender`（与 `renderVideoFrame` 对称），停止路径经记录桩断言会调用该方法；原生两侧（Android `MainActivity.kt`、Windows `mesh_platform_handler.cpp`）尚未实现视频渲染停止轨道，未实现时返回 notImplemented 被 catchError 静默吞掉，不伪造释放成功。剩余待原生：补 `stopVideoRender` 方法分支，释放对应渲染轨道后回执。
- **C-gap-2（元数据贯通，P2，✅ 已落地）**：`StreamFramePacket` 扩展 `videoCodec`/`keyFrame`/`timestampMs`，视频通道入站映射透传，仓库 `renderVideoFrame` 随参数带上 codec/keyFrame/timestampMs；已补通道层与仓库桥接断言。音频帧与桩通道保持 null，回放侧按 null 回落。
- **C-gap-3（入参校验，P3，✅ 已落地）**：参数类型/枚举校验已在 dispatcher `_validateArgs` 覆盖（button ∈ left/right/middle、phase ∈ start/move/end、dx/dy 数值、keyText 非空）；协议口径已定为 relative 增量模型——dx/dy 为相对像素增量（非归一化绝对坐标），注释写入 `command.dart`。校验路径由分类完整性测试间接覆盖。
- **C-gap-4（测试）**：C-gap-2 对应通道/桥接断言已补；C-gap-1 视频 sink 停止释放路径已补 Dart 桩断言（停止时调用预留的 `stopVideoRender`）；原生渲染轨道释放回执待原生落地后补真机断言。
- **C-gap-5（编辑器表单联动，P3 · 已修复）**：`QuickActionEditorDialog` 三个 `TextEditingController` 已在 `initState` 接 `addListener` → `setState`（`mounted` 守卫），`dispose` 前移除监听并释放控制器；输入后父级实时重建，保存按钮启用/禁用态随表单有效性刷新。已补"填写名称+主键 → 按钮启用 → 点击落库到仓库"的 widget 交互断言。
- **C-gap-6（日志级别按关键字分流，P3，✅ 部分缓解）**：错误判定已抽为 `isDiscoveryErrorLog` 纯函数（`page_common.dart`），中英双语、大小写无关命中（中文 失败/异常/错误/拒绝/超时/不可达；英文 fail/error/exception/refused/denied/unreachable/timeout/not permitted/eperm/unavailable），英文异常原文（如 `Operation not permitted`）不再漏判；补了命中与不误判单测。**后续项**：发现日志尚未改成结构化状态码/级别字段，待结构化后再替换关键字匹配；当前不影响链路功能，仅审计分级口径。
- **C-gap-7（control 层错误细节文案未本地化，P3）**：回执 toast 的**固定前缀**已上移到 ds_app 字典（`receiptToast` 按错误码映射 cmdTimeout/cmdDenied/cmdUnsupported/cmdInvalidArg/cmdFail，中英字典齐全），app 层四处调用点（概览/设备/触摸板两处）不再引用 control 的 `receiptMessage`。残留：① control `command_dispatcher` 的参数校验拒绝串（`_validateArgs` 返回的"音量需在 0–100 之间"等）与 denied 串仍为中文，经 `receipt.message` / 审计 `summary` 透传到 toast 细节后缀与审计条目；② control `receiptMessage` 函数（五码中文前缀）已无 app 调用，仅 control 测试引用，保留作向后兼容。彻底收口需把校验/拒绝原因也改为错误码枚举、文案全部上移 app 字典（架构级错误码与文案分离改造），云端不影响链路功能。`adaptive_quality`/codec/channel 等内部诊断 reason、ArgumentError、异常 message 仅入日志/调试，不上屏，暂不本地化。
- **C-gap-8（静态硬件信息采集与展示，P2，骨架已落 / 真机验收）**：参照图吧工具箱 / AIDA64 维度，`ds_protocol` 已落地结构化 `HardwareInfo` 模型（CPU/主板/内存/显卡/磁盘/网卡/声卡/显示器/系统分组，脏 JSON 兜底解码），`PeerDevice.hardware` 快照透出；`hardware` 信令帧已贯穿仓库入站回填、增量帧保留既有快照、周期上报；概览硬件分组卡片与中英文字典在库（显示器型号/分辨率/主屏、磁盘健康、内核版本标签各自独立，不再借用厂商/驱动位；主板版本、内存模块厂商/料号/插槽亦已在卡片渲染，空值跳过）。双端原生骨架已落：Android `MainActivity.hardwareInfo()`（Build / ActivityManager / StatFs / NetworkInterface / DisplayMetrics）与 Windows `MeshPlatformHandler::ReadHardwareInfo()`（WMI root\cimv2 各类 + GlobalMemoryStatusEx 回落，显示器走 Win32_DesktopMonitor），Dart 启动时 `bootstrapLocalHardware()` 经 `getHardwareInfo` 拉取。剩余真机待办：① 原生侧车在 MSVC / Android SDK 工具链下编译通过（CI `build-android` / `build-desktop` 兜底）；② 真机读数核对——Android GL 型号 / 内存条明细 / 声卡枚举受限项、Windows 显卡显存 32 位溢出、网卡链路类型关键字归类、磁盘 SMART 健康状态、DesktopMonitor EDID 回填。采集不到的字段保持 null / 空串，禁止估算占位。

**原生侧未通（阻塞待真机/Windows）**：MediaProjection/Desktop Duplication 真实采集帧循环、双端解码渲染到 Surface/纹理、视频编码（H.264/H.265）、原生渲染轨道释放；Camera2 采集骨架已接通（裸帧上行，画面/布局/编码待真机验收）。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| C-01.1 | Camera2 + `ImageReader` 预览帧循环 → 编码 → 通道；授权缺失/相机占用给明确回执（骨架已落地：裸帧上行，编码待 M-D） | Android 真机 | 摄像头帧可上行；启停释放相机 |
| C-01.2 | 重复启停相机资源核对，无预览残留 | Android 真机 | 相机会话释放干净 |

### C-02 Android MediaProjection 副屏帧循环

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| C-02.1 | MediaProjection + `VirtualDisplay` 屏幕帧循环（副屏源），授权流程完整 | Android 真机 | 本机屏幕画面可上行 |
| C-02.2 | 前台服务类型与权限对齐 `FOREGROUND_SERVICE_MEDIA_PROJECTION` | Android 真机 | 投影前台服务合规 |

### C-03 Windows Desktop Duplication 屏幕采集

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| C-03.1 | Desktop Duplication 屏幕采集（可选摄像头采集）替换占位 | Windows 编译环境 | 桌面画面可上行；停止释放桌面复制会话 |

### C-04 双端解码渲染与副屏触摸回传

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| C-04.1 | 双端视频解码渲染到纹理/Surface；入站帧按视频角色分流 | 双端联调 | 对端看到画面，音视频不串流 |
| C-04.2 | 副屏触摸回传：指针移动/点击/滚轮/拖拽/文本，坐标映射正确，非输入类命令拒绝 | 双端联调 | 回传被放行且不越权；非法命令回 invalidArg |
| C-04.3 | 视频质量条出 fps/码率/抖动 | 双端联调 | 质量分级与现有 `StreamQualityStats` 对齐 |

**Dart 已覆盖（单测在库）**：视频角色分流、camera/副屏 sink 渲染桥接与 `videoSpec`/帧元数据透传、触摸白名单放行/非输入类拒绝、质量采样 fps/码率/抖动/丢包计算。**待双端联调**：真实解码渲染出声画、坐标映射、弱网降级；C-gap-1/3 见 C-01 待补缺口。

**阻塞标注**：Android 真机帧、Windows 桌面采集、双端渲染联调均需对应环境。

## 5. D 组 · 编码与链路加固（M-D）

### D-01 真实编解码器接入

**Dart 层现状（已静态审查 + 单测覆盖，云端可验证）**：音视频编码交集按偏好优先级挑选（音频 opus→aac→pcm16，视频 h264→h265→rawYuv），无交集回落基线兜底（pcm16/h264）；规格协商取保守下限（采样率/声道/位宽/分辨率/fps/码率 min，缓冲 max）；编码集合缺省回落旧行为、单边 null 保留；状态机 `reconnect`/`restore` 有终态守卫；重连翻转时丢弃会话采样窗口，旧字节/帧不串入新会话。

**Dart 已落地缺口**：
- **D-gap-1（测试，P3，✅ 已补）**：视频 `commonVideoEncoding` 无交集回落 h264 分支补直接断言（音频对称分支此前已覆盖）。
- **D-gap-2（采样串会话，P2，✅ 已落地）**：`_syncPeripheralLinkState` 离线/恢复翻转时移除该会话 `_streamSamples`，重连后采样从零开始；补重连采样清理断言。

**Dart 待决策 / 原生阻塞**：
- **D-gap-3（回落标注，P3，✅ 模型层 + 视图接线已落地）**：`AudioStreamSpec`/`VideoStreamSpec` 增加 `isFallback` 标志，协商函数在编码集合无交集回落基线时置 true、交集命中 false；序列化往返与降级断言已补。会话 `spec`/`videoSpec` 的标志已传入外设卡片，降级会话展示"已降级"提示；字典 `statusFallback`（zh/en）与 widget 断言已补。
- **D-01 真实编解码器**：Opus/AAC、H.264/H.265 硬编解码本体在原生侧车，云端不可落地。
- **D-02 自适应码率/抖动缓冲**：按链路质量调码率/分辨率/帧率、抖动缓冲策略在原生 + 双端。
- **D-03 续流真机联调**：杀网/切网自动恢复、通道重建续流需真机/双端验证。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| D-01.1 | 音频：Opus 优先、AAC 兼容；双端解码配套，替换裸帧兜底 | 侧车 + 双端 | 编码枚举落到真实编解码器；裸帧仅留调试档 |
| D-01.2 | 视频：H.264 优先硬编，H.265 评估（需解码端支持，不默认开启） | 侧车 + 双端 | 视频编码可切换；注意 APK 体积与许可 |
| D-01.3 | 编码集合协商交集与回落路径回归 | 双端 | 协商失败回退裸帧，规格双端一致 |

### D-02 自适应码率与抖动缓冲

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| D-02.1 | 码率/分辨率/帧率按链路质量自适应 | 侧车 + 双端 | 弱网下降码率不降连 |
| D-02.2 | 抖动缓冲、丢帧统计与质量分级对齐现有模型 | 侧车 + 双端 | 缓冲策略与丢包/乱序统计一致 |

### D-03 串流断线重连与续流

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| D-03.1 | 会话状态机重连路径在串流场景复核；通道重建后自动续流 | 双端联调 | 杀网/切网后自动恢复，不残留旧控制器 |
| D-03.2 | 重连后采样窗口清理，不残留上一段会话字节/帧数 | 双端联调 | 质量采样不串会话 |

### D-04 真实端到端加密（阶段4 安全）

**现状**：`SecureCipher` 默认 `PlainCipher` 透传；已落地 AES-256-GCM 会话后端 `AesGcmSessionCipher`（nonce‖cipherText‖mac 序列化，单测覆盖往返 / 随机 nonce / 篡改 MAC 拒绝 / 参数校验）与 ECDH 握手 offer/reply 信令骨架（base64 公钥 / salt JSON 往返，非法编码回空）。**未通**：ECDH P-256 在纯 Dart 兜底后端未实现，需平台密码学后端（Android Keystore / Windows DPAPI / 系统 Crypto）承接密钥协商；链路默认仍透传，真机握手与 `isEncrypted=true` 待验。

| 子步骤 | 动作 | 前置依赖 | 环境 | 验收标准 |
|---|---|---|---|---|
| D-04.1 | 定义配对阶段密钥交换/公钥校验流程；明确密钥保管与轮换 | 阶段2 抽象稳定 | 双端 | 密钥模型设计落地 |
| D-04.2 | 接入 AES-GCM 或 ChaCha20-Poly1305，替换 `PlainCipher` | D-04.1 | 双端 | 链路 `isEncrypted=true` |
| D-04.3 | 伪造 deviceId/中间人消息拒绝；密文不进审计/日志 | D-04.2 | 双端 | 越权与窃听用例通过 |
| D-04.4 | 对端不支持加密的降级策略明确，UI 标注 | D-04.2 | 双端 | 降级路径可见、不静默 |

**纪律**：安全改动必须在通道/会话抽象稳定后进行（阶段2 完成后）。

## 6. E 组 · 系统能力缺口

**Dart 层现状（已静态审查 + 单测覆盖，云端可验证）**：31 条命令枚举全量映射权限位；`CommandDispatcher` 统一走 权限校验 → 参数校验 → 执行 → 审计；入站命令未授权 / 参数非法不落外设会话；能力模型 `DeviceCapability` 序列化往返与脏数据过滤；回执口径区分 unsupported / denied / timeout / invalidArg / failed，不返回假成功；dispatcher 测试覆盖权限拒绝零调用、各类参数非法、异常兜底与审计分类。

**Dart 待确认缺口（P3）**：
- **E-gap-1（无参命令校验分支显式化，✅ 已落地）**：dispatcher 定义显式 `noParamCommands` 集合（systemSleep/Restart/Wake、ringPhone、capturePhoto、flashlightToggle、媒体五连、systemLock/Logoff），无参/开关型命令放行；default 分支对未定义规则的命令返回校验错误，不再静默放行。分类完整性测试遍历全部命令，断言有参命令均显式校验、无参命令均在集合内。
- **E-gap-2（特殊权限梳理）**：输入注入 / 设备管理员类命令的特殊权限要求清单待真机梳理（E-04），Dart 侧权限映射当前按既有 `Permission` 位落位。

### E-01 Windows 蓝牙枚举

**现状**：`ReadBluetooth()` 返回空列表；WinRT 异步 API / WMI 未接入。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| E-01.1 | 接入 Windows.Devices.Bluetooth 或 WMI 枚举已连接设备 | Windows 编译环境 | 蓝牙条目真实非空 |
| E-01.2 | 异常/无蓝牙场景回落空列表，不编造条目 | Windows 编译环境 | 空态合规 |

### E-02 Windows 受控命令真实执行

**现状**：桌面侧车已落地 13 项命令并真实执行回 success——媒体五键（播放/暂停、切歌、停止、静音切换，WM_APPCOMMAND 广播前台会话）、主音量（Core Audio 端点音量）、屏幕亮度（WMI 内置面板 + DDC/CI 外接屏兜底）、指针四件（pointerMove/Tap/Scroll/Drag，SendInput / SetCursorPos 相对位移模型）、组合快捷键（sendShortcut，SendInput 注入修饰键+主键）、文本输入（keyText，SendInput UNICODE 注入前台窗口）；`desktopImplementedCommands` 目录与 cpp 分发一致。其余涉 COM/WMI 的进程管理、会话控制等命令仍回 `unsupported`，不返回假成功。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| E-02.1 | 按命令名映射真实 Win32 API（进程/会话/显示/文本输入等剩余命令） | Windows 编译环境 | 新增命令真实执行并回 success，目录同步登记 |
| E-02.2 | 未落地命令保持 unsupported，不返回假成功 | Windows 编译环境 | 回执口径与 Android 一致 |
| E-02.3 | 能力声明按已落地命令下发，未落地不进对端面板 | 双端 | 能力面一致性对齐（F-05） |

### E-02b 命令落地对照地图（31 条全枚举，云端静态核对）

> 口径：✅ = 已在对应侧车真实落地并登记进 `mobileImplementedCommands` / `desktopImplementedCommands`；— = 目录未声明，下发后侧车回 `unsupported`。权限列为所需权限位；⚠️高危 = 未审批不得进入任一落地目录。核对基线：ds_protocol 目录校验 `validatePlatformCatalog()` 无错误。

| 命令 | Android | Windows | 权限 / 风险 |
|---|---|---|---|
| volumeSet | ✅ | ✅ | controlVolume |
| displayBrightnessSet | ✅ | ✅ | controlDisplay |
| displaySaturationSet | — | — | controlDisplay |
| displayPower | — | — | controlDisplay |
| processLaunch | — | — | ⚠️高危 controlProcess |
| processTerminate | — | — | ⚠️高危 controlProcess |
| systemSleep | — | — | ⚠️高危 powerSleep |
| systemRestart | — | — | ⚠️高危 powerRestart |
| systemWake | — | — | ⚠️高危 powerWake |
| flashlightToggle | ✅ | — | controlPhoneFlash |
| ringPhone | ✅ | — | controlPhoneLocator |
| capturePhoto | — | — | ⚠️高危 controlPhoneCamera |
| peripheralStart | — | — | controlPeripheral |
| peripheralStop | — | — | controlPeripheral |
| mediaPlayPause | ✅ | ✅ | controlMedia |
| mediaNext | ✅ | ✅ | controlMedia |
| mediaPrevious | ✅ | ✅ | controlMedia |
| mediaStop | ✅ | ✅ | controlMedia |
| mediaMuteToggle | ✅ | ✅ | controlMedia |
| systemLock | — | — | ⚠️高危 controlSession |
| systemLogoff | — | — | ⚠️高危 controlSession |
| sendShortcut | — | ✅ | controlInput |
| runQuickAction | — | — | controlInput |
| scheduleAction | — | — | controlInput |
| clipboardPush | — | — | clipboardSync |
| displaySwitch | — | — | controlDisplaySwitch |
| pointerMove | — | ✅ | controlInput |
| pointerTap | — | ✅ | controlInput |
| pointerScroll | — | ✅ | controlInput |
| pointerDrag | — | ✅ | controlInput |
| keyText | — | ✅ | controlInput |

**统计**：双侧落地 7 条；仅 Android 2 条（flashlightToggle / ringPhone）；仅 Windows 6 条（sendShortcut、pointerMove/Tap/Scroll/Drag、keyText）；双侧未落地 16 条。

**双侧未落地 16 条分组（所需原生 API / 权限为借鉴方向，真机验收前不写入落地目录）**：

| 类别 | 命令 | 借鉴的原生方向 | 侧车落点 | 阻塞 / 约束 |
|---|---|---|---|---|
| 显示调节 | displaySaturationSet | Windows 无全局软件饱和度接口（GPU 颜色管理 / 显示器 OSD/ICC）；Android 不暴露全局饱和度设置 | 两侧车分发分支 | 系统 API 不开放，回落 unsupported；勿伪落地调节 |
| 显示调节 | displayPower | Android 普通应用不可强制熄屏（`DevicePolicyManager.lockNow` 需设备管理员，关屏需 admin/root）；Windows 可走显示器息屏消息 | 两侧车分发分支 | 特殊权限 / 系统约束 |
| 多屏切换 | displaySwitch | Windows `QueryDisplayConfig`/`EnumDisplayDevices` 枚举、`SetDisplayConfig` 切主屏；Android 副屏走 VirtualDisplay | 两侧车分发分支 | Android 副屏管线未落地（C-02/C-04） |
| 进程控制 | processLaunch | Android `Intent.setPackage` 启动 Activity（组件可见性）；Windows `ShellExecute`/`CreateProcess` | 两侧车分发分支 | ⚠️高危；需应用白名单与可见性核对 |
| 进程控制 | processTerminate | Android `killProcess`/UsageStats 受限，多需 root；Windows `OpenProcess`+`TerminateProcess` | 两侧车分发分支 | ⚠️高危；非普通应用可越权结束 |
| 电源 | systemSleep | Windows `SetSuspendState`；Android 无标准休眠 API | 两侧车分发分支 | ⚠️高危；需电源权限与二次确认 |
| 电源 | systemRestart | Windows `InitiateSystemShutdownEx`（`SE_SHUTDOWN_NAME`）；Android 需 root/系统签名 | 两侧车分发分支 | ⚠️高危；重启后自启回连待 F-07 |
| 电源 | systemWake | 本机被 WoL 唤醒，非被控端执行命令；中继网关 `infra/wol-gateway` 承接 | 中继 / 网关侧 | 命令语义与被控端执行不同，勿在侧车实现 |
| 会话 | systemLock | Windows `LockWorkStation`；Android `DevicePolicyManager.lockNow`（设备管理员） | 两侧车分发分支 | ⚠️高危；Android 需特殊授权 |
| 会话 | systemLogoff | Windows `ExitWindowsEx(EWX_LOGOFF)`；Android 无对应用户注销 | Windows 侧车分支 | ⚠️高危；Android 无落点 |
| 拍照回传 | capturePhoto | 相机会话 `takePicture` + 图片回传通道（归 M-C） | 两侧车分发分支 | ⚠️高危；采集与回传通道未落地 |
| 外设信令 | peripheralStart / peripheralStop | 会话层登记待接纳 / 停止；原生采集 / 回放由接纳后的 `_nativeStartSource` 承接 | 仓库会话层（已在） | 原生音频 / 视频管线归 M-B / M-C |
| 输入 / 快捷动作 | runQuickAction | Android `Intent`（应用 / 网址）；Windows `ShellExecute`（脚本须明确白名单） | 两侧车分发分支 | 命令参数安全与白名单待设计 |
| 输入 / 快捷动作 | scheduleAction | 端侧定时器 + 调度器，到期触发；受后台任务 / 省电策略约束 | 侧车 + 调度层 | 后台保活与任务约束待真机 |
| 剪贴板（命令预留） | clipboardPush | 实际剪贴板同步走 `MeshMessageKind.clipboard` 消息通道（见 E-03），命令通道无下发调用点 | 暂不入目录 | 预留枚举；若后续命令化再补权限验收与目录登记 |

**仅单侧落地的说明**：
- Android 独有 flashlightToggle / ringPhone：Windows 无对应手电 / 响铃语义，目录不登记。
- Windows 独有 sendShortcut / pointer 四件 / keyText：Android 跨应用注入需无障碍服务（AccessibilityService）与设备管理员授权，属 E-04 真机权限阻塞，未在 Kotlin 侧伪落地。

### E-03 Android 通知/剪贴板/媒体真机读数核对

**现状**：Dart 读取出口与桥接在；通知使用权、前台读取后真机条目待核对。收件子域已做同源去重：剪贴板按 设备+时间戳+类型+内容标识、通知按 设备+时间戳+应用+标题+正文 判重，重传 / 重连回放不重复入仓；不同时间戳的同文本视为新一次复制保留。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| E-03.1 | 授予通知使用权后核对通知条目真实入仓 | Android 真机 | 通知条目非空且来源正确 |
| E-03.2 | 核对剪贴板/媒体会话在真机的条目与状态 | Android 真机 | 空态与有数据态区分正确 |

**标注**：待验证，非阻塞；需真机授权后观察。

### E-04 辅助功能/设备管理员类命令

**现状**：命令枚举含输入注入类；需辅助功能/设备管理员等特殊权限，真机未验收。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| E-04.1 | 梳理需特殊权限的命令清单与授权流程 | Android 真机 | 权限要求明确 |
| E-04.2 | 真机逐项验收输入注入回执；未授权回 denied | Android 真机 | 越权命令被拒并落审计 |

### E-05 原生加密存储后端（阶段4）

**现状**：`SecretStore` 明文兜底；已落地 `EncryptedSecretStore`（AES-GCM 包装：写入加密 base64 落盘、读出解密，解密失败回 null 不抛异常，内存 fake 单测覆盖往返与非法值）。**未通**：密钥由外部注入，Android Keystore/EncryptedSharedPreferences、Windows DPAPI 密钥托管后端待原生；当前明文兜底仅作降级。

| 子步骤 | 动作 | 前置依赖 | 环境 | 验收标准 |
|---|---|---|---|---|
| E-05.1 | Android Keystore/EncryptedSharedPreferences 实现 `SecretStore` | — | Android | 加密后端可注入 |
| E-05.2 | Windows DPAPI 后端实现 | E-05.1 | Windows | 双端加密存储可用 |
| E-05.3 | 应用构造注入加密实现，明文兜底仅作降级 | E-05.1/2 | 双端 | 令牌不落入普通设置 JSON |
| E-05.4 | 旧明文存储读取迁移：读得到、写回加密，升级不丢令牌 | E-05.3 | 双端 | 升级后令牌保留 |

## 7. F 组 · 工程化与体验

### F-01 崩溃/性能监控接入（阶段1/阶段6）

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-01.1 | 注册 `FlutterError.onError` + `PlatformDispatcher.onError`，错误落审计面板（对接阶段1 错误可见性） | 未捕获异常可见，不再无声白屏 |
| F-01.2 | 选定上报通道（自建/第三方），崩溃与卡顿可回溯 | 崩溃有记录、可定位 |
| F-01.3 | 性能指标（启动/帧率/内存）接入监控基线 | 指标可对比回归 |

**本轮落地（commit `e784cf4`，F-01.1 纯代码，已单测回归）**：
- 新增 `ds_app/error_reporting.dart`：`installGlobalErrorHandlers` 统一挂载框架错误与平台分派错误，归一化为可读摘要 + 堆栈 + 来源（flutter/platform），返回卸载函数恢复原处理器。
- 仓库 `installGlobalErrorReporting()` 接入，`recordUncaughtError` 写本机审计（action=`uncaught.error`、区分来源、带堆栈）；`dispose` 恢复原处理器，双端 initState 已挂载。
- 单测 4 条：框架/平台错误归一化与来源、卸载恢复原处理器、审计落本机带堆栈、dispose 恢复。
- **F-01.2（错误上报通道抽象，本轮落地）**：新增 `error_reporting/error_reporter.dart`，定义 `ErrorReport` 归一化记录、`ErrorReporter` 通道接口、`CompositeErrorReporter`（多通道聚合/追加）、`NoopErrorReporter` 空兜底、`AuditErrorReporter`（经 sink 回写审计，不反向依赖仓库）。仓库构造期可注入叠加通道，审计面板通道常驻；`recordUncaughtError` 不再直接组装审计条目，改走可插拔通道。不接第三方、不伪造上报成功；后端/文件上报为后续接入点。补 5 条单测（Composite 转发与追加、审计条目来源/摘要、Noop 不抛、仓库自定义通道叠加审计通道），ds_app 测试 130 → 135。
- **仍待跟进（阶段6）**：F-01.3 启动/帧率/内存性能基线；启动期（runApp 前）错误暂未覆盖；后端/文件上报通道实现待监控后端确定后接入。
- **F-01.3（性能基线监控模型，本轮落地）**：新增 `performance/performance_monitor.dart`：`PerformanceSample`（启动耗时/fps/内存 Mb，未采集维度为 null，不估算填充）、`PerformanceSampler` 采样器接口与 `NullPerformanceSampler` 空兜底、`PerformanceMonitor` 容量 60 环形缓冲 + 启动计时表。fps/内存需帧回调与 VM service/原生桥接，云端拿不到真机读数，留空实现待真机接入；样本仅存内存、不上报云端。补 5 条单测（容量淘汰、只读视图、空采样全 null、clear、启动表走表），ds_app 测试 135 → 140。

### F-02 兼容性矩阵（阶段6）

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-02.1 | Android 版本/机型、Windows 版本、网络环境（同 WiFi/热点/NAT/隔离）权限差异成册 | 矩阵成册，已知限制标注 |
| F-02.2 | 记录各环境下发现/直连可达性结论 | 网络可达性有结论 |

**进展（F-02.1 已成册，`docs/19-compatibility-matrix.md`）**：基于真实 runner、Gradle 配置、能力目录与响应式规范，整理平台支持矩阵、网络拓扑矩阵、显示方向/宽度矩阵、能力落地对照与待真机清单；严格区分「已验证 / 静态审查 / 待真机确认」，未写死未核实的 Android API 等级与机型结论。
**仍待跟进（F-02.2 真机结论）**：各拓扑下发现/直连可达性、厂商 ROM 差异、低分辨率/折叠屏/弱网长稳表现，均需真机实测回填，对应阻塞 G-02/G-03/G-06。

### F-03 国际化（阶段6）

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-03.1 | 文案抽离语言包，组件不硬编码中文 | 文案集中管理 |
| F-03.2 | 逐屏迁移，双主题/空态/错误态文案一致 | 各语言可切换 |

### F-04 分架构包体积裁剪（阶段6）

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-04.1 | 按 ABI 拆分 APK 或出 App Bundle；裁剪未用资源/字体 | 分包体积下降，功能完整 |
| F-04.2 | Windows 包体积复核与资源裁剪 | 桌面包体积可控 |

### F-05 能力面一致性自动校验（阶段1）

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-05.1 | 能力声明与原生已落地项做一致性校验（静态断言/启动校验/单测） | 未落地命令不进入对端面板 |
| F-05.2 | 高危命令（重启/休眠/唤醒等）路径核对，无真实执行入口不暴露 | 高危项不显示为可点 |

**本轮落地（commit `fbb81a7`，纯代码，已单测回归）**：
- 新增 `ds_protocol/platform_capability.dart`：按平台登记落地命令目录（mobile 9 项 / desktop 空）、高危命令集合、裸帧兜底编码；`validatePlatformCatalog()` 校验命令有权限映射、高危未混入、枚举合法。
- 双端 `main.dart` 改为从目录取 `supportedCommands`/编码声明，不超不漏；控制端 `commandAvailable` 已按对端能力声明过滤，未落地命令不进面板。
- 单测 6 条：目录校验无错、高危未混入、mobile 9 项快照、desktop 为空、兜底编码仅裸帧、高危集合合法。
- **仍待跟进**：目录与原生侧车实现需在真机验收后同步追加；新增落地命令必须先入目录并通过校验，再出现在能力声明。

### F-06 中继鉴权加固（阶段1 止血）

**现状**：relay 配 `RELAY_TOKEN` 后除 `/health` 外需 Bearer 令牌；未配令牌为宽松模式，仅放行可信本地/内网来源，公网远端 401。

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-06.1 | 令牌比较改 `crypto.timingSafeEqual`（先比长度），消除时序侧信道 | 错令牌 401；等长/异长令牌均常量时间比对 |
| F-06.2 | 规范化解析 Authorization：`Bearer` 前缀大小写不敏感、允许多余空白；非 Bearer 方案拒绝 | 小写/多空格放行；`Basic` 等 401 |
| F-06.3 | 未配令牌启动时输出告警，提示仅限内网、公网暴露前必须设令牌 | 启动日志可见宽松模式风险提示 |
| F-06.4 | 未配令牌宽松模式限制来源：仅可信本地/内网放行，公网远端写接口 401 | 公网地址判定不通过并返回 401；内网/回环放行 |

**本轮落地（commit `292603f`，纯代码，已单测回归）**：
- `isAuthorized` 用 `safeEqual` 做常量时间比较；正则 `^Bearer\s+(.+)$` 解析令牌，`Basic` 等非 Bearer 方案直接 401。
- 模块直接运行且未配 `RELAY_TOKEN` 时 `console.warn` 提示宽松模式与公网暴露风险。
- relay 单测 13 → 15：新增 Bearer 大小写/空格兼容 + 非 Bearer 拒绝、未配令牌宽松放行两条用例。

**SEC-01（宽松模式来源限制，本轮收口）**：新增 `isTrustedLocalAddress`（回环/RFC1918/链路本地/IPv6 ULA）；未配令牌时仅可信本地/内网来源放行，公网远端 401；启动日志区分「鉴权已启用」与「宽松本地模式」。补地址判定纯函数单测与公网 401/内网放行 HTTP 用例，relay 单测 15 → 17。
- **仍待跟进（部署侧，非云端代码可闭环）**：公网部署应强制令牌（启动期未配则拒绝监听）；可选按设备/来源做限流与连接数上限；鉴权失败日志不记录令牌本身。

### F-09 诊断日志导出（真机参数回传）

**现状**：云端 Linux 无真机、无 Windows 工具链，无法直接采集机型/传感器/原生错误；改为在真机软件内预留「采集暗门」——运行后汇总已采集参数，可导出为文本日志回传开发者分析。

| 子步骤 | 动作 | 环境 | 验收标准 |
|---|---|---|---|
| F-09.1 | Dart 侧结构化诊断快照聚合：本机身份/链路/局域网/能力/硬件、对端会话、待配对、告警、审计、传输、通知、剪贴板、快捷动作、外设会话、设置（中继密钥脱敏，仅标记是否配置） | Dart 纯层 | 各子域入仓内容完整进快照；密钥明文不落日志 |
| F-09.2 | 快照可读文本格式化；设置页「维护」区提供导出入口，弹窗内文本可长按选择/一键复制 | Dart UI | 无原生桥时仍可复制文本兜底 |
| F-09.3 | 原生侧车预留 `getDiagnosticEnv` 与 `exportDiagnosticLog`（日志落盘回路径）；失败回 error，Dart 接住走复制兜底。Android 回机型/厂商/系统版本/SDK；Windows 回平台 + 处理器架构，OS 版本号待 WMI `Win32_OperatingSystem` 补齐 | Android / Windows | 真机落盘文件可读；未落地不伪造保存成功 |
| F-09.4 | 真机导出样本回传后，回填传感器/机型/拓扑缺口到 `docs/20–25` 勾选表 | 真机 | 回传样本可对照清单补齐读数维度 |

**本轮落地（纯 Dart + 原生钩子骨架，已单测/ analyze 回归，CI 三流水线全绿）**：
- `ds_protocol`：`DiagnosticSnapshot` 模型 + `diagnosticSnapshotToText` 纯函数，JSON 往返与脏数据兜底有测试。
- `ds_app`：`DiagnosticCollector` 从仓库各 getter 读取内存快照，不发起新采集；中继令牌脱敏；`MeshRepository` 预留 `readDiagnosticEnv` / `exportDiagnosticLog` 桥方法，MissingPlugin 与异常均空兜底。
- 设置页维护区新增「导出诊断日志」面板：收集后弹窗展示可复制文本，优先尝试原生落盘，失败提示手动复制；中英字典齐全。
- 原生侧车：Android `MainActivity.kt` 回 `Build` 机型/厂商/系统版本/SDK；Windows `mesh_platform_handler.cpp` 回平台 + `GetSystemInfo` 处理器架构，日志写临时目录回路径。**真机落盘路径、Android 机型字段、Windows OS 版本号需在真机联调核对**（云端无对应工具链，未伪造读数；Windows 版本号因 `GetVersionExW` 弃用、`RtlGetVersion` 链接符号未解析，暂留待 WMI 补齐）。

### F-03 国际化文案抽离（阶段6）

**现状**：用户可见文案分散在 ds_ui 组件与 ds_app 视图；已先在 ds_ui 建立集中文案层，后续接 ARB 只改本层。

| 子步骤 | 动作 | 验收标准 |
|---|---|---|
| F-03.1 | ds_ui 权限面板 / 外设卡片 / 显示器 / 趋势曲线文案收敛到 `l10n/app_strings.dart`，补标签完整性单测 | 枚举标签非空不重复；模板拼接正确；组件无散落硬编码 |
| F-03.2 | 迁移其余 ds_ui 标签映射（告警级别、审计动作、媒体控制、快捷动作预设、链路徽标、文件/剪贴板空态） | 标签文案单一出口；既有 widget 测试不外露内部 ID |
| F-03.3 | 迁移 ds_app 视图层枚举映射与空态/对话框/表单文案（蓝牙类型、设备类型、传输状态、权限名、快捷动作类型、配对状态、链路状态、空态提示） | 视图层无裸中文文案；文案走集中层 |
| F-03.4 | 接入 `flutter_localizations` / ARB 或自实现多语言字典，MaterialApp 挂 delegates；校验语言切换后文案随动 | 可切语言；无文案漏抽；协议层错误码与日志文案另列 |

**落地记录**：

- **F-03.1（commit `14e9715`）**：新增 `ds_ui/lib/l10n/app_strings.dart`，`AppStrings` 通用/外设/显示器/趋势常量与模板函数，`permissionLabel`、`peripheralRoleLabel` 集中于此；`ds_ui.dart` 统一导出；权限面板、外设卡片、显示器、趋势曲线四组件改引集中层。
- **F-03.2（commit `d346517`）**：告警级别、审计动作/结果/通道、链路徽标、媒体控制、快捷动作预设、文件/剪贴板/外设空态全部迁入集中层；`auditActionLabel`、`alertLevelLabel`、`auditResultLabel`、`channelBadgeLabel` 落于文案层。`app_strings_test.dart` 扩充至 9 条，ds_ui 测试 10 → 18。
- **F-03.3（commit `980389d`）**：新增 `ds_app/lib/l10n/app_strings.dart`，集中视图层导航/配对邀请/卸载/中继/对话框/手动直连/快捷动作/空态/设置分组/链路状态文案与模板函数，枚举映射 `bluetoothKindLabel`/`deviceTypeLabel`/`transferStatusLabel`/`featureLabel`/`quickActionKindLabel`/`pairingStatusLabel`；`mesh_pages`/`mesh_home`/`touchpad_screen` 改引集中层，`ds_app.dart` 导出 l10n。补 `app_strings_test.dart` 5 条（枚举非空不重复、模板拼接、关键常量非空），ds_app 测试 102 → 107。
- **F-03.3b（commit `de10efb`）**：`mesh_repository.dart` 内静态、无参数的上屏文案迁入集中层——本机回落、链路断开、配对锁定、权限未授予、命令回执兜底（通道不可用/未注册/执行失败/未实现/超时/非输入类）、卸载回执（未落地/已调起/通道不可用/触发失败）、外设与对端可达性提示、5 条告警阈值、5 条链路诊断。补 `app_strings_test.dart` 一组兜底/告警/诊断非空断言，ds_app 测试 107 → 108。
- **F-03.3b-2（模板类，本轮收口）**：`mesh_repository.dart` 内带参数的审计摘要/回执/状态模板迁入集中层模板函数——监听启动失败、手动直连、接受/拒绝配对、无通道邀请、发起邀请、本机采集失败、中继链路异常（失败次数+异常）、发现运行中（端口）、发现启动失败、未知信令来源、权限拒收（权限+类型）、命令不可达/通道未连接/执行异常、权限未授予详情常量。补模板拼接与非空断言单测，ds_app 测试 108 → 109。
- **保留不迁（内部/协议层）**：会话停止 `stop(reason)` 为内部日志原因不上屏；`contains('失败'/'异常'/'错误')` 为错误态判定关键字；协议错误码 `code`/`errorCode`/`channel` 标识属协议值，均不属展示文案。
- **RES-01（流桥接订阅释放兜底，本轮收口）**：`dispose` 显式遍历取消并清空全部 `_sinkBridgeSubs`，与通道表解耦兜底；重构 `_detachStreamChannel` 先同步取出订阅与通道再 await，避免 dispose 同步清空表后异步解绑拿不到通道导致残留/漏关。补 dispose 释放后订阅归零、通道关闭回归用例，ds_app 测试 109 → 110。
- **ARC-01a（审计子域抽离，样板第一批）**：把审计列表从 `MeshRepository` 抽到独立 `audit/audit_log.dart` 的 `AuditLog`（追加/只读/按对端取最近失败/容量上限 500 淘汰最旧），仓库门面转发；补 4 条单测（最新在前、对端隔离、容量裁剪、清空），ds_app 测试 110 → 114。后续按同模式逐步抽告警、传输/目录、外设会话等子域。
- **ARC-01b（设备状态快照子域抽离，第二批）**：把按对端聚合的外设显示/媒体/系统摘要/往返延迟快照从 `MeshRepository` 抽到独立 `device_state/device_state_store.dart` 的 `DeviceStateStore`（整体替换式快照，无追加裁剪，对端清理集中处理），仓库门面转发；补 3 条单测（按对端隔离读取、整体覆盖、removePeer 清空），ds_app 测试 114 → 117。CI 首轮 android 因 Maven Central 429 限流下载 Kotlin 插件元数据失败（非代码问题），rerun 后三流水线 success。
- **ARC-01c（收件子域抽离，第三批）**：把对端剪贴板条目与系统通知从 `MeshRepository` 抽到独立 `inbox/inbox_log.dart` 的 `InboxLog`（追加最新在前、容量 200、按对端清理，两类隔离），仓库门面转发；补 3 条单测（最新在前与两类隔离、容量淘汰、removePeer 清理），ds_app 测试 117 → 120。
- **ARC-01d（文件管理子域抽离，第四批）**：把传输任务队列与目录浏览清单从 `MeshRepository` 抽到独立 `file_transfer/file_transfer_store.dart` 的 `FileTransferStore`（任务按 ID upsert、目录按对端替换/清理，任务不随对端移除），仓库门面转发；补 3 条单测（upsert 新增与替换、目录读取与空态、removePeer 清目录留任务），ds_app 测试 120 → 123。
- **ARC-01e（遥测采集子域抽离，第五批）**：把遥测指标、已见标记、进程列表、蓝牙设备、短时历史缓冲从 `MeshRepository` 抽到独立 `telemetry/telemetry_store.dart` 的 `TelemetryStore`（按对端聚合，pushTelemetry 写指标/标记/历史，进程与蓝牙整体替换，对端清理集中处理），仓库门面转发；补 3 条单测（push 写入与历史、进程蓝牙替换与空态、removePeer 清空），ds_app 测试 123 → 126。
- **ARC-01f（告警子域抽离，第六批）**：把告警事件列表与冷却去重表从 `MeshRepository` 抽到独立 `alert/alert_store.dart` 的 `AlertStore`（追加最新在前、容量 200、按对端清理、冷却标记；阈值规则判定仍留仓库）；顺带删除已无调用方的 `_capList`/`_maxInboxEntries`。补 4 条单测（最新在前与容量淘汰、冷却读写、removePeer 清告警与冷却、clearCooldown 只清冷却），ds_app 测试 126 → 130。
- **ARC-01 剩余高耦合域（后续迭代，本阶段不强抽）**：以下集合与建链/发送/原生桥接流程交织，纯代码无真机验证下抽离风险高，列为后续按"流程方法随存储一起下沉"的迭代项：
  1. **会话/配对**（`_peers`/`_pendingPairings`/`_outgoingPairings`）：与建链、配对 TTL、邀请接纳状态机耦合；
  2. **命令在途**（`_inFlight`/`_inFlightByPeer`/`_lastReceipt`）：嵌入 sendCommand 去重、完成清理与回执记录流程；
  3. **外设桥接**（`_peripheralControllers`/`_streamChannels`/`_sinkBridgeSubs`/`_streamSamples`）：与会话生命周期、流帧采样与订阅释放（RES-01）耦合；
  4. **快捷动作**（`_quickActions`）：与 SettingsStore 持久化双向耦合（启动加载、变更保存）。
  抽离前置：先稳定通道/会话抽象，并在真机核对会话增删、命令在途、外设串流释放行为后再下沉。
- **ARC-02（mesh_pages.dart 组件分批拆分，进行中）**：现状 `mesh_pages.dart` 1970 行、27 个 widget、13 个文件级辅助函数，五个页面（Overview/Devices/Files/Alerts/Settings）+ 三个对话框（PairingDialog/QuickActionEditorDialog/RelayUrlField）+ 私有小组件同文件，页面间经共享小组件与函数耦合。分批目标：
  1. **归集层**：共享辅助函数（指标图标/配色/取值格式化、遥测映射、运行时长、设备类型/特性/快捷动作标签、外设分区与方向、空态提示）移入 `pages/page_common.dart`；跨页面复用小组件（空态 `_EmptyHint`、链路横幅 `_LinkBanner`、设备切换条 `_DeviceSwitchBar`、蓝牙行 `_BluetoothRow`）移入 `pages/shared_widgets.dart`。
  2. **逐页抽离**：按依赖从简到繁——FilesPage（无对话框）→ AlertsPage → DevicesPage → OverviewPage（含外设分区/触摸板/快捷动作）→ SettingsPage；对话框各自独立成文件。页面文件只 import 归集层，避免反向循环引用。
  3. **验收**：每批 `flutter analyze` 0 issue、`flutter test` 全绿；拆分不改变任何可见文案与交互；跨页面复用件归属以引用次数为准，不臆测。
  - **前置/风险**：当前无真机与构建产物兜底，高耦合页（Overview/Settings）抽离须在归集层稳定、且 widget 测试覆盖页面空态/选中态后再下沉；若发现页面状态与仓库订阅强交织，先补状态边界再拆组件，不强拆。
- **ARC-02 第一批（归集层，本轮落地）**：新增 `pages/page_common.dart`，移入指标图标/配色/数值格式化/运行时长/设备类型图标等纯本地实现（`metricIcon`/`metricAccent`/`formatValue`/`formatUptime`/`typeIcon`）；删除 5 个仅转调顶层函数的冗余 label 包装（蓝牙类型/设备类型/传输状态/特性/快捷动作类型），调用点改调顶层 `bluetoothKindLabel`/`deviceTypeLabel`/`transferStatusLabel`/`featureLabel`/`quickActionKindLabel`。`mesh_pages.dart` 1970 → 1918 行；analyze 0 issue、ds_app 145 全绿、relay 17。仓库依赖函数（审计展示名/遥测映射/外设分区/空态提示）与跨页面小组件留待后续批次随所属页面归位。
- **ARC-02 第二批（FilesPage 抽离，本轮落地）**：共享空态组件 `EmptyHint` 归入 `pages/shared_widgets.dart`；`FilesPage` 抽到 `pages/files_page.dart`（目录/传输任务/剪贴板收件三段，只读互访）。`mesh_home.dart` 与 `ds_app.dart` 同步接入导出；`mesh_pages.dart` 1918 → 1821 行；analyze 0 issue、ds_app 145 全绿、relay 17。下一批按依赖从简到繁：AlertsPage → DevicesPage → OverviewPage → SettingsPage。
- **ARC-02 第三批（AlertsPage 抽离，本轮落地）**：`AlertsPage` 与其专属居中空态 `_CenterEmpty` 抽到 `pages/alerts_page.dart`（通知流转 + 告警事件，双空居中提示）。`mesh_home.dart`/`ds_app.dart` 接入导出；`mesh_pages.dart` 1821 → 1747 行；analyze 0 issue、ds_app 145 全绿、relay 17。下一批 DevicesPage（本机/对端卡片、待配对、能力标签、诊断摘要）。
- **ARC-02 第四批（RelayUrlField 抽离，本轮落地）**：中继 / 信令服务配置区 `RelayUrlField`（地址 + 可选 Token）抽到 `pages/relay_url_field.dart`，无仓库依赖；`mesh_pages.dart` 1747 → 1671 行；analyze 0 issue、ds_app 145 全绿、relay 17。后续先抽剩余对话框（PairingDialog/QuickActionEditorDialog），再抽 DevicesPage/OverviewPage/SettingsPage，避免页面反向依赖 mesh_pages。
- **ARC-02 第五批（PairingDialog 抽离，本轮落地）**：配对对话框 `PairingDialog`（在线设备邀请 + 手动直连兜底 + 局域网状态/权限提示）抽到 `pages/pairing_dialog.dart`；`mesh_pages.dart` 1671 → 1449 行；analyze 0 issue、ds_app 145 全绿、relay 17。剩余对话框 `QuickActionEditorDialog` + `_ModifierCheck`，随后 DevicesPage/OverviewPage/SettingsPage。
- **ARC-02 第六批（QuickActionEditorDialog 抽离，本轮落地）**：快捷动作管理对话框 `QuickActionEditorDialog`（列出现有动作可删除 + 新增表单：动作类型/快捷键修饰键或目标应用·URL·命令）与其私有修饰键勾选行 `_ModifierCheck` 抽到 `pages/quick_action_dialog.dart`；类型 `QuickAction/QuickActionKind/ShortcutChord` 来自 ds_protocol；`ds_app.dart` 接入导出；`mesh_pages.dart` 1449 → 1197 行；analyze 0 issue、ds_app 145 全绿、relay 17、format 0 changed。对话框类全部抽离完毕，剩余 DevicesPage（本机/对端卡片/待配对/能力标签/诊断摘要/回执行）、OverviewPage（趋势/摘要/外设分区/遥测空态）、SettingsPage（蓝牙行/设备开关条/链路横幅）。
- **ARC-02 第七批（DevicesPage 抽离，本轮落地）**：`DevicesPage` 与其私有组件 `_LocalDeviceCard`/`_LocalMetricChip`/`_PeerDeviceCard`/`_PendingPairingCard`/`_CapabilityChips`/`_DiagnosticSummary`/`_PeerReceiptLine` 抽到 `pages/devices_page.dart`（本机置顶 + 在线对端 + 待配对邀请 + 能力标签/诊断/回执/权限面板；移除对端二次确认对话框随走）；`mesh_home.dart` 直接导入、`ds_app.dart` 接入导出；`mesh_pages.dart` 清理已无引用的 `pairing_dialog` 导入；1197 → 752 行；analyze 0 issue、ds_app 145 全绿、relay 17、format 0 changed。剩余 OverviewPage（`_TrendSection`/`_SummaryChip`/`_peripheralSection`/`_telemetryEmptyHint`）、SettingsPage（`_BluetoothRow`/`_DeviceSwitchBar`/`_LinkBanner`）。
- **ARC-02 第八批（OverviewPage 抽离，本轮落地）**：`OverviewPage` 与其私有/辅助件 `_toMetricData`/`_peripheralSection`/`_peripheralDirection`/`_TrendSection`/`_SummaryChip`/`_BluetoothRow`/`_DeviceSwitchBar`/`_LinkBanner`/`_telemetryEmptyHint` 抽到 `pages/overview_page.dart`（概览跟随选中设备：指标网格/趋势/媒体控制/外设分区/进程/蓝牙/显示/快捷动作/触控板入口；链路横幅与设备切换条随 Overview 走，原归类 Settings 实为 Overview 子件）；`mesh_home.dart` 直接导入、`ds_app.dart` 接入导出；`mesh_pages.dart` 清理未使用的 ds_control/ds_protocol/page_common/quick_action_dialog/touchpad_screen 导入；752 → 155 行；analyze 0 issue、ds_app 145 全绿、relay 17、format 0 changed。剩余 SettingsPage 本体 + 审计展示名辅助 `_auditDeviceLabel`，随第九批抽离后 `mesh_pages.dart` 清空。
- **ARC-02 第九批（SettingsPage 抽离，收口，本轮落地）**：`SettingsPage` 与审计展示名辅助 `_auditDeviceLabel` 抽到 `pages/settings_page.dart`（通用开关 / 中继服务配置 / 卸载回执提示 / 审计记录）；`mesh_home.dart` 与 `ds_app.dart` 由 `mesh_pages.dart` 改指 `settings_page.dart`，**`mesh_pages.dart` 整体删除**。analyze 0 issue、ds_app 145 全绿、relay 17、format 0 changed。**ARC-02 收口**：原 1970 行 God 文件拆为 `pages/` 下 10 个职责文件（files/alerts/devices/overview/settings 五个页面 + pairing/quick_action 两个对话框 + relay_url_field 配置区 + page_common 归集层 + shared_widgets 共享空态），页面间仅经仓库门面与共享组件耦合。
  - **遗留/待跟进**：`page_common.dart` 内 `typeIcon/metricIcon/metricAccent/formatValue/formatUptime` 仍为纯本地函数；跨页面共享件（如未来复用的卡片）可再上提共享层；本次为结构抽离，未改变任何视图行为与交互，真机双端页面呈现待 G 组核对。
- **F-03.4（多语言 delegates 骨架，本轮落地）**：新增 `l10n/app_localizations.dart`：`AppLocale`（zh/en，`resolve` 未识别回落中文）、`AppStringsDictionary`（中文委托既有静态 `AppStrings`，英文仅覆盖导航/按钮/连接态/通用分组等确定可译项，未覆盖回落中文，不填占位）、`AppLocalizations.of/maybeOf`、自实现 `AppLocalizationsDelegate`；聚合常量 `appLocalizationDelegates` 复用 material_ui 的 `GlobalMaterialLocalizations.delegates`（Cupertino/Material/Widgets）。双端 `MaterialApp` 挂 `appLocalizationDelegates` + `supportedLocales`。补 5 条单测（resolve 映射、delegate 支持域、字典取值、语言切换文案随动 widget 测试），ds_app 140 → 145。
- **F-03.5（语言偏好持久化地基，本轮落地）**：`AppSettings` 增加 `language` 字段（`''` 跟随系统 / `zh` / `en`），copyWith/toJson/fromJson 补齐；`app_localizations.dart` 新增 `AppLocaleX.fromStorage`（空值/未知值 → null 跟随系统）与 `localeFromStorage`（跟随系统返回 null）；双端 `MaterialApp.locale` 按保存语言固定。补单测：language 往返一致、未记录默认空串、fromStorage/localeFromStorage 解析。ds_protocol 58 → 59、ds_app 145 → 147；五包 analyze 0 issue、relay 17、format 0 changed。
- **F-03.6（顶层 locale 状态与设置页语言切换，本轮落地）**：repo 装配由 `HomePage.initState` 上移到 `main()`；`DeviceMeshApp` 改为 `StatefulWidget`，用 `ListenableBuilder(listenable: repo)` 监听仓库，`MaterialApp.locale` 派生自 `repo.settings.language`，`updateSettings` 经 `_notify()` 触发顶层重建，设置页切换语言即时刷新、不必重启或切页；`HomePage` 改为接收已构造 repo，`repo.dispose()` 由 `DeviceMeshAppState.dispose` 统一调用。`SettingsPage` 新增语言 `DropdownButtonFormField`（跟随系统 `''` / 简体中文 `zh` / English `en`），`onChanged` 写回 `updateSettings(copyWith(language:))`；`app_strings.dart` 增 `sectionLanguage/langSystem/langZh/langEn`，`app_localizations.dart` 补英文覆盖。双端 `widget_test.dart` 改按新签名 `DeviceMeshApp(repo:)` 构造最小 repo 注入；为避免冒烟用例绑定真实 `ServerSocket`/Timer，`HomePage` 增 `startServices`（默认 true，测试 false 跳过后台服务启动）。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 18、ds_app 147 全绿；relay 17；双端 widget 用例通过；format 重排 2 文件后复检 0 issue。
  - **未落地/待跟进**：① 既有视图仍调静态 `AppStrings.xxx`，尚未逐屏迁到 `AppLocalizations.of(context).strings.xxx`——本轮仅打通 locale 状态源与切换入口，页面内文案随语言刷新需逐屏迁移后生效（仓库层 46 处无 context 调用点保留静态）；② 英文为最小可切换集，其余文案待补全；Global 组件文案真机双语言表现待 G 组核对；③ 真机双语言即时切换表现未在云端复现（云端无真机/模拟器），需 G 组真机回归确认。
- **F-03.7（视图文案逐屏迁移 context 本地化 · 全量迁移完成）**：视图层静态 `AppStrings.xxx` 全部改为 `AppLocalizations.of(context).strings.xxx`。第一批 8 处：骨架 `mesh_home.dart`（导航五项 + 配对横幅模板）、`settings_page.dart`（开关/中继/卸载/审计回落）、`alerts_page.dart`（通知/告警/空态）、`files_page.dart`（目录/传输/剪贴板）、`relay_url_field.dart`（中继配置标签）、`touchpad_screen.dart`（触摸板模式/触控区/竖屏提示）、`pairing_dialog.dart`（配对标题/提示/邀请/手动直连/地址与受限模板）、`quick_action_dialog.dart`（快捷动作表单/类型/目标）；第二批 2 屏：`devices_page.dart`（设备/对端/邀请卡片、回执与解除配对确认）、`overview_page.dart`（分区标题、进程/蓝牙/显示器/趋势/外设空态、快捷动作与外设提示、链路五态横幅、遥测空态）。`app_localizations.dart` 字典按上述补齐英文 getter 与带参模板方法；无 context 的顶层辅助函数（如概览遥测空态判定）改为接收 `AppStringsDictionary strings` 由调用方传入。语言无关项保留静态：示例地址 `manualConnectHint/relayUrlHint`、ID 截断 `idEllipsis`、运行时长 `runtimeMinutes/runtimeHours`、枚举/类型/状态标签顶层函数（`pairingStatusLabel/deviceTypeLabel/quickActionKindLabel/transferStatusLabel/featureLabel/bluetoothKindLabel`）。测试宿主 `mesh_home_test.dart` 抽 `buildTestApp`，统一挂 `appLocalizationDelegates` + `supportedLocales` + 固定 `locale: zh`，避免默认 locale 回落英文导致中文断言失效；含 `strings` 的 `const` 组件/`InputDecoration` 去掉 const。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 18、ds_app 147 全绿；relay 17；format 重排后复检 0 issue。
  - **未落地/待跟进（F-03.7 剩余边界）**：① 纯枚举/类型/状态标签顶层函数（`pairingStatusLabel/deviceTypeLabel/quickActionKindLabel/transferStatusLabel/featureLabel/bluetoothKindLabel`）与语言无关示例地址、ID 截断、时长模板仍保留静态，不迁；② 英文覆盖已随 F-03.8 补到视图 + 仓库层键，Global 组件文案与真机双语言即时切换表现待 G 组真机回归核对。

- **F-03.8（仓库层文案接入字典 · 英文覆盖补齐）**：`mesh_repository.dart` 内 46 处静态 `AppStrings.xxx` 改走实例字典 `_dict`（`AppStringsDictionary`，按 `_settings.language` 取 zh/en；跟随系统 `''` 在仓库侧固定中文，避免无 locale 测试环境回落不确定语言），仓库层不再依赖 BuildContext。字典补齐仓库层 27 个常量（链路断开/配对锁定/权限、告警阈值、链路诊断、命令回执兜底、卸载/外设）与 16 个带参模板（监听启动失败、手动直连、接受/拒绝邀请、无通道邀请、本机采集失败、中继链路异常、发现运行/启动失败、权限说明、未知信令、权限拒绝、命令不可达/通道未连/执行异常）英文翻译。告警规则由静态字段改为实例方法 `_defaultAlertRules()`，以在实例方法体内访问 `_dict`（静态初始化器与字段初始化器均不可访问实例成员）；对应 `const DiagnosticIssue` 包裹去掉 const。新增 `repository_l10n_test.dart`：同一路径离线对端，默认 zh 断言中文诊断文案、`language: 'en'` 断言英文文案，验证仓库层文案随语言真实切换、无残留静态中文。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 18、ds_app 148 全绿；relay 17；format 重排后复检 0 issue。
  - **未落地/待跟进（F-03.8 剩余）**：① 字典英文为人工确定翻译，未覆盖项回落中文，后续随文案新增同步补全；② 真机双语言文案即时切换、Global 组件双语言表现云端无法复现，待 G 组真机回归。

- **F-03.9（枚举/类型/状态标签函数字典化）**：6 个标签映射迁入 `AppStringsDictionary`：`deviceTypeLabel`（设备类型）、`bluetoothKindLabel`（蓝牙类型）、`transferStatusLabel`（传输状态）、`quickActionKindLabel`（快捷动作类型）、`pairingStatusLabel`（配对状态）、`featureLabel`（特性标识，未覆盖原样返回）。视图调用点全部由顶层函数改为 `strings.<label>`：概览蓝牙行、设备页本机/对端/能力标签、配对对话框状态与类型、文件页传输状态、快捷动作框类型；对应移除 4 个视图文件未再使用的 `app_strings` import。字典方法内按 `_isEn` 直接给中英双份标签，不再委托同名顶层函数（避免递归）；`app_strings.dart` 顶层函数与 `app_strings_test.dart` 中文断言保留，作为静态中文兜底。`repository_l10n_test.dart` 新增字典标签映射用例，断言 zh/en 各标签与 `featureLabel` 未覆盖标识原样回落。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 18、ds_app 149 全绿；relay 17；format 0 changed。
  - **未落地/待跟进（F-03.9 剩余）**：ds_ui 层标签函数字典化转入 F-03.10；真机双语言标签表现待 G 组回归核对。
- **F-03.10（ds_ui 标签函数字典化）**：基础组件包独立建轻量字典 `UiStringsDictionary(UiLocale.zh/en)` + `UiLocalizations` 包装 + `UiLocalizationsDelegate`（与 ds_app 字典同构但独立成包，避免基础包反向依赖应用层）。6 个顶层标签函数迁入字典：`peripheralRoleLabel`（外设角色）、`alertLevelLabel`（告警级别）、`auditResultLabel`（审计结果）、`auditActionLabel`（审计动作，未覆盖原样返回）、`permissionLabel`（权限位）、`channelBadgeLabel`（链路徽标，离线优先）。6 个组件（peripheral_card/alert_tile/audit_tile/permission_panel/status_badge）经 `UiLocalizations.maybeOf(context)` 解析、缺失回落中文；不再使用的 `app_strings` import 同步清理。ds_app `appLocalizationDelegates` 追加 `UiLocalizationsDelegate()`，`ds_ui.dart` 出口补导出。新增 `test/ui_localizations_test.dart` 5 条映射用例，断言 zh 回落中文、en 给出英文、未知动作/标识原样回落。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 23（原 18 + 新增 5）、ds_app 149 全绿；relay 17 pass / 0 fail；format 重排 3 文件后复检 0 issue。
  - **未落地/待跟进（F-03.10 剩余）**：ds_ui 静态常数字典化转入 F-03.11；真机切英文后 Global/基础组件全链路表现云端无法复现，待 G 组核对。
- **F-03.11（ds_ui 静态常数字典化）**：把 ds_ui 可在 build 期解析的 `AppStrings` 静态常量/模板迁入 `UiStringsDictionary`——通用按钮（取消/同意/拒绝/确认授权）、权限风险三档文案、外设会话八态、显示器三标签（未知分辨率/显示器/主屏）、趋势空态、媒体控制条 7 项、文件/剪贴板/其他、6 个预设快捷键、通道与错误前缀。11 个组件经 `UiLocalizations.maybeOf(context)` 取字典；实例方法 `_status`/`_qualityLine` 与确认对话框 `_confirm` 透传字典；预设快捷键由顶层 const 列表改为工厂函数 `presetShortcuts(strings)`，build 期生成；未再使用的 `app_strings` import 清理。`ui_localizations_test.dart` 补两组用例：40 项常量 zh 非空、en 给出英文且区别于中文；4 个模板按参数拼接（zh/en）。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 25（原 18 + 新增 7）、ds_app 149 全绿；relay 17 pass / 0 fail；format 重排 4 文件后复检 0 issue。
  - **未落地/待跟进（F-03.11 剩余）**：`BluetoothData.kind` 模型默认值重构转入 F-03.12；英文为人工确定翻译，后续新增文案需同步补字典；真机切英文后基础组件全链路表现云端无法复现，待 G 组核对。
- **F-03.12（BluetoothData.kind 默认值重构）**：`BluetoothData.kind` 由 `String` + 静态中文 const 默认值改为可空 `String?`、默认 null，模型层不再依赖 `app_strings`；类型标签兜底上移到上层——概览页展示 `device.kind ?? strings.kindOther`，ds_app 字典补 `kindOther` getter（en `Other` / zh `其他`，与蓝牙 other 文案一致）。`repository_l10n_test.dart` 补 `kindOther` zh/en 断言。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 25、ds_app 149 全绿；relay 17 pass / 0 fail；format 0 changed。
  - **未落地/待跟进（F-03.12 剩余）**：① 英文为人工确定翻译，后续新增文案需同步补字典；② 真机切英文后基础组件全链路表现云端无法复现，待 G 组核对。
- **M-B 音频 Dart 层盘点收口（纯代码复核，无新增改动）**：核对 `audio_stream_codec.dart`（封帧/拆帧/脏帧/半包粘包/超长丢弃）、`binary_stream_channel.dart`（audio/video 双信封、`inboundPackets` 序号）、仓库 `handleNativeAudioFrame`（source 上行）/`_wireSinkBridge`（sink 回放桥接）/`_sinkBridgeSubs` 释放路径，并对照 `audio_stream_codec_test.dart` 与 `mesh_repository_test.dart` 现有断言。结论：**Dart 层音频链路闭环，测试覆盖完整**——source 帧只投 source 会话、sink 回放仅触发一次、通道先挂载后激活可重挂桥接、解绑后通道与质量统计归零、规格协商落参。B 组剩余未通项全部落在原生侧车（Android `AudioRecord`/`AudioTrack` 真实采集回放、Opus/AAC 编码、抖动缓冲/乱序重排、原生资源释放；Windows WASAPI 采集/渲染），云端 Linux 不可落地，维持阻塞待真机/Windows 工具链。验证基线：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 25、ds_app 149 全绿；relay 17 pass / 0 fail。
  - **需人工确认（Dart 层未覆盖）**：① 乱序帧在 Dart 层不做重排，回放顺序依赖原生抖动缓冲；② 多对端 source 会话时同一本机采集帧会广播到各对端麦克风会话（当前模型单会话，多对端语义待真机联调确认）。
- **M-C 视频/副屏 Dart 层盘点收口（纯代码复核，无新增改动）**：核对 `video_stream_codec.dart`（封帧/拆帧/关键帧 flags/脏帧/半包粘包/超长/未知编码回落 h264）、`binary_stream_channel.dart`（video 信封、`keyFrame` 回调、入站拆帧 seq 透传）、仓库 `handleNativeVideoFrame`（source 视频分流）/`_wireSinkBridge`（camera/extendedScreen → `renderVideoFrame`、`videoSpec` 透传）/`sendPointerInput`（触摸白名单），并对照 `video_stream_codec_test.dart` 与 `mesh_repository_test.dart` 现有断言。结论：**Dart 层视频分流/渲染桥接/触摸放行拒绝/质量采样闭环，单测在库**；识别 4 项 Dart 待补缺口（C-gap-1 视频 sink 停止释放方法未映射、原生两侧亦未实现；C-gap-2 入站视频帧 codec/keyFrame/ts 通道层丢弃未贯通；C-gap-3 触摸参数校验语义未定；C-gap-4 测试缺口）。原生侧采集/解码渲染/编码（H.264/H.265）阻塞待真机/Windows。验证基线：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 105、ds_ui 25、ds_app 149 全绿；relay 17 pass / 0 fail。
  - **需人工确认（Dart 层未覆盖）**：① 触摸坐标单位（归一化 0..1 / 像素）与合法范围未定义，定协议前不补范围校验；② 视频渲染停止轨道方法名需与原生侧车对齐后再接入。
- **C-gap-2 视频帧元数据贯通（本轮落地）**：`StreamFramePacket` 新增 `videoCodec`/`keyFrame`/`timestampMs` 可空字段；`BinaryStreamChannel` 视频入站映射把 `VideoFrame` 的编码/关键帧/时间戳带上；仓库 `_wireSinkBridge` 对 camera/extendedScreen 的 `renderVideoFrame` 参数补 `codec`（枚举 name）/`keyFrame`/`timestampMs`，音频帧与桩通道保持 null 不臆造。补 `video_stream_codec_test.dart` 通道入站元数据透传用例（seq/编码/关键帧/时间戳/载荷）与 `mesh_repository_test.dart` 副屏渲染桥接元数据断言。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 106（+1）、ds_ui 25、ds_app 149 全绿；relay 17 pass / 0 fail。
  - **剩余（C-gap-1/3/4）**：视频 sink 停止释放方法映射待原生侧车对齐；触摸参数校验待坐标语义定协议；对应断言随缺口补齐。
- **M-D 编码协商/重连 Dart 层盘点收口**：核对 `commonAudioEncoding`/`commonVideoEncoding`/`negotiateAudioSpec`/`negotiateVideoSpec`（交集优先级、无交集回落基线、规格保守下限、集合缺省与单边 null 回落）、状态机 reconnect/restore 守卫与采样窗口清理。落地两项：**D-gap-1** 补视频无交集回落 h264 直接断言；**D-gap-2** `_syncPeripheralLinkState` 离线/恢复翻转时移除会话采样器，避免上一段会话字节/帧串入重连后质量估算，补重连采样清理断言。**D-gap-3（回落编码降级标注）** 待与 D-04.4 一并决策。真实编解码器、自适应码率/抖动缓冲、续流真机联调仍阻塞原生/双端环境。验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 106、ds_ui 25、ds_app 150（+1）全绿；relay 17 pass / 0 fail。
- **M-E 系统能力缺口 Dart 层盘点收口（纯代码复核，无新增改动）**：核对命令枚举 31 条权限映射、`CommandDispatcher` 权限→参数→执行→审计链路、`DeviceCapability` 序列化往返、回执口径与 dispatcher 测试。结论：**Dart 命令分发 / 权限 / 审计闭环**；E-gap-1（部分无参命令校验分支显式化）、E-gap-2（特殊权限梳理）待确认语义后落地。Windows 蓝牙枚举 / Win32 命令执行 / Android 通知剪贴板媒体真机读数 / 辅助功能验收 / 加密存储后端均阻塞原生或真机环境。基线维持：ds_protocol 59、ds_sensor 6、ds_control 106、ds_ui 25、ds_app 150、relay 17，analyze 0 issue。
- **P9 三大交互现象 Dart 层复核与加固**：针对真机反馈的①开关点了不即时刷新、②链路一直转圈切页才连上、③发起邀请对方无接受提示，逐项静态走查（区分静态结论与已运行验证）：
  - **现象①开关不即时（Dart 接线闭环，真机待复现）**：`updateSettings`→`_notify`→`ListenableBuilder` 在 builder 内重建 `IndexedStack` 与各页面；`SettingsTile`/`DSToggle` 均受控，对齐由 `widget.value` 驱动，未见本地状态缓存或漏 notify。**待确认**：IndexedStack Element 复用在真机/Widget 测试下是否仍漏刷新，需真机复现或补 Widget 用例，当前不臆改。
  - **现象②链路转圈（Dart 闭环，回调到达属真机/网络阻塞）**：`_setLink` 写状态并 `_notify`；在线/连接中/离线翻转由直连链路与中继通道的 `onStatus` 回调驱动。回调未触发时 UI 停在 connecting，根因落在原生侧车/网络可达性（AP 隔离、入站可达、EPERM），云端不可替代。
  - **现象③邀请无提示（收发闭环；呈现形式已定）**：发起侧 `sendPairingInvite` 经 `channel.sendTo(pairing)`；接纳侧 `_handlePairing` pending→`submitPairingInvite`→`_notify`，UI 呈现为**顶部横幅 + 设备导航角标 + 待配对卡片**。最优口径不做强模态弹窗（易打断、易误关），保留当前横幅/角标/卡片呈现，后续可在设备页强化待配对卡片视觉层级。
  - **本轮落地加固（纯 Dart、可测）**：`sendPairingInvite` 的 `sendTo` 包 try/catch——投递异常记 `send-failed` 审计、返回 false，不登记本机等待态（避免假等待）；补两条单测：投递异常兜底断言、入站待确认邀请经收件箱进入待配对列表（锁定跨端入站基线）。
  - **P9-gap-1（身份校正，✅ 已落地）**：入站 pending 邀请以通道鉴权 `from` 校正 `peerId`（payload.peerId 不可信），回执纳入/匹配前校验 `from` 与记录 peerId 一致，身份不符的 accepted/declined 回执忽略，防止伪造回执纳入陌生设备；`PairingRequest.copyWith` 增加 peerId 可选参数。补入站身份校正、回执身份不符忽略两条测试。字段命名保持 `peerId`（语义=对端设备 ID），未改序列化结构。
  - 验证：五包 analyze 0 issue；ds_protocol 59、ds_sensor 6、ds_control 106、ds_ui 25、ds_app 152（+2）、relay 17 pass / 0 fail。
- **P9 补充复核（含一处等价重构）**：① **入站权限闸门一致性**——telemetry/processes/bluetooth/media/displays/summary 均走 `viewTelemetry` 闸门，clipboard/notification 各走 `clipboardSync`/`readNotification`，越权记 denied 审计不入库；本轮已将 clipboard/notification 内联判断统一复用 `_requireViewPermission` 辅助（行为等价，消除重复）。② **dispose 资源释放**——定时器（本地/中继/待决）、relay/lan/直连/直连监听/主通道、在途请求、告警冷却、外设控制器、流通道、sink 桥接订阅、采样器均在 `dispose()` 释放并置空。③ **死入口扫描**——未发现空回调假按钮；触控板 tap/move/drag/scroll 经 `sendCommand` + `canRun` 守卫接线；媒体栏/趋势图/空态均为诚实空态，不凭空填数。基线维持 59/6/106/25/152/17，analyze 0 issue。
- **relay 鉴权兜底加固（本轮落地）**：新增纯函数 `validateTokenConfig({token,requireToken})`——强制令牌模式（`RELAY_REQUIRE_TOKEN`，1/true/yes/on）下未配 `RELAY_TOKEN` 拒绝监听并退出；新增 `redactAuthorization(header)` 纯函数，鉴权头只保留方案名（Bearer/B Basic…），令牌替换 `***`，日志/错误摘要不回显令牌。`require.main === module` 启动段接入强制校验；导出两函数。补 2 条 Node 单测（配置校验拒绝/放行、头脱敏不回显令牌）；README 环境变量表补 `RELAY_REQUIRE_TOKEN`，安全要求段补"令牌不得写入日志"。
- **链路状态翻转通知回归（本轮落地）**：仓库层补"链路离线→在线翻转触发监听者回调"断言（复用 `_ScriptedRelay` 脚本桩，`addListener` 计数），锁定状态变更不丢通知、界面无需切页即可刷新；现象②在 Dart 层可验证的核心闭环。Widget 级链路状态断言需造 Socket 桩（`P2pTcpLink.client` 可注入 connector，但 `attachDirectLink` 内部覆盖 `onStatus`、`start()` 才走 connector），成本与风险偏高，改用仓库层 `addListener` 通知断言替代。
- **relay 在线设备容量上限加固（本轮落地）**：新增 `MAX_PEERS`（默认 256，`RELAY_MAX_PEERS` 可覆盖）与纯函数 `isPeerCapacityReached(peers,maxPeers,deviceId)`——已存在设备续约不算超限，仅新设备且达上限时拒绝；`/register` 超限返回 `503 peer capacity exhausted`，`createServer(options)` 支持注入 `maxPeers` 供测试；导出纯函数。补 2 条 Node 单测（纯函数未满/满员/续约、集成 503 + 续约 200）；README 环境变量表补 `RELAY_MAX_PEERS`。
- **F-03 字典英文覆盖静态复核（无新增改动）**：脚本扫描 ds_app/ds_ui 字典全部 getter 与模板方法，英文分支无残留中文；未走 `_isEn` 分支的仅 `langZh/langEn`（语言名显示原名，属合理设计）。英文覆盖在云端静态层面闭环。
- **F-04 分包/资源裁剪结论（阻塞/待出包联调）**：CI 现有 `flutter build apk --release` 出单一 fat APK、产物路径固定 `app-release.apk`；若启用 ABI splits，产物变为按 ABI 拆分的多 APK，路径不再匹配当前 CI 上传步骤，必须同步改造构建与产物收集流程。云端 Linux 无法出包验证，列入出包联调阻塞项，不擅自改 Gradle。
- **A 组待决策项最优口径落地（本轮落地）**：
  - **E-gap-1**：dispatcher 定义显式 `noParamCommands` 集合（13 个无参/开关型命令），default 分支未定义规则命令返回校验错误不再静默放行；新增分类完整性测试遍历全部命令，断言有参命令均显式校验、无参命令均在集合内。
  - **C-gap-3**：触摸协议口径定为 relative 增量模型（dx/dy 相对像素增量，button/phase 枚举），写入 `command.dart` 注释；类型/枚举校验本就在 dispatcher 覆盖。
  - **D-gap-3**：`AudioStreamSpec`/`VideoStreamSpec` 增 `isFallback` 标志，协商函数无交集回落基线置 true、交集命中 false；补序列化往返与降级/非降级断言；模型层落地，UI 提示视图接线见下方本轮记录。
  - **P9-gap-1**：入站 pending 以鉴权 `from` 校正 peerId，回执路径校验身份一致，伪造回执忽略；补两条仓库层测试。
  - **邀请弹窗**：最优口径不做强模态，保留横幅 + 角标 + 待配对卡片，后续仅强化卡片视觉层级。
  - 验证：五包 analyze 0 issue；ds_protocol 61、ds_sensor 6、ds_control 108、ds_ui 25、ds_app 155、relay 21 全绿；format 0 changed。
- **D-gap-3 视图接线落地（本轮）**：会话 `spec`/`videoSpec.isFallback` 传入 PeripheralCard，降级会话展示"已降级"；字典 `statusFallback`（zh/en）与 widget 断言补齐；未降级不展示。验证：五包 analyze 0 issue；ds_ui 26、ds_app 155、relay 21 全绿；format 0 changed。
- **Cloud 云端可选加固（本轮）**：
  - **relay 速率限流**：新增固定窗口限流器 `createRateLimiter`（阈值/窗口可注入，`sweep` 清理过期桶），按远端地址计数，超阈值 429；环境变量 `RELAY_RATE_LIMIT`/`RELAY_RATE_WINDOW_MS` 可配；补纯函数（窗口超限/重置/分 key 独立/sweep）与 HTTP 429 共 3 条用例。
  - **出站消息兜底**：抽 `_sendOutbound` 统一兜底，剪贴板/通知/媒体/显示器/摘要 5 个上行方法发送失败记审计（`send-failed`）、不抛未捕获 Future 错误；补发送异常审计回归用例。
  - **启动期错误覆盖（评估结论，未落地）**：全局错误处理器当前在 `HomePage.initState` 挂载，runApp 前/首个 initState 前的早期异常无缓冲回写；早期错误收集→仓库就绪后回写链路改动面大、早期阶段原生 IO 少，列入阶段6 监控接入，本轮不强行加缓冲。
  - 验证：五包 analyze 0 issue；ds_protocol 61、ds_sensor 6、ds_control 108、ds_ui 26、ds_app 156、relay 24 全绿；format 0 changed。
- **Cloud 出站兜底口径统一（本轮）**：
  - **`_sendOutbound` 会话校验可选**：新增 `requireSession` 参数（默认 true）；配对回执、命令回执等接纳前上行对端可能尚未纳入 peers，传 false 仅判通道存在，避免回执被会话存在性闸门误拦。
  - **配对回执兜底**：`respondPairing` 接受/拒绝回执由裸 `sendTo`（fire-and-forget、无 catch）改走 `_sendOutbound`（action `pair.reply`）；投递异常记 `send-failed` 审计，不抛未捕获 Future。
  - **命令回执兜底**：`_replyAck` 的 ack 上行改走 `_sendOutbound`（action `cmd.ack`，`requireSession: false`）；异常记审计不冒泡。
  - **周期上行逐对端隔离**：`_reportToPeers` 的 telemetry/processes/bluetooth/capability 四类上行由裸 `await channel.sendTo` 改走 `_sendOutbound`（action `telemetry.push`/`processes.push`/`bluetooth.push`/`capability.push`）；单对端失败被吞并记审计，不再中断整轮后续对端上报。
  - **流帧发送兜底**：`handleNativeAudioFrame`/`handleNativeVideoFrame` 的 `channel.send(frame)` 加 `catchError((_) => null)`；断链后失败帧静默丢弃，不产生未捕获错误（帧流不记审计，避免高频刷屏）。
  - 补 3 条回归：配对回执异常审计、命令回执 ack 异常审计、周期上行某对端失败不中断其余对端（p2 仍收到 telemetry/capability）。
  - 验证：五包 analyze 0 issue；ds_protocol 61、ds_sensor 6、ds_control 108、ds_ui 26、ds_app 159（+3）、relay 24 全绿；format 重排 2 文件后复检 0 changed。
- **Cloud 静态走查收口（本轮，无业务代码改动）**：
  - **relay 输入边界复核**：鉴权→限流统一前置（OPTIONS 预检除外）；`validId` 限长、`normalizeInfo` 类型兜底、`MAX_BODY_BYTES` 256KB 请求体上限、`MAX_INBOX` 条数、`MAX_PEERS` 容量、长轮询不自动登记未注册设备；未发现新的纯 Node 缺口。
  - **protocol 反序列化复核**：枚举经 `decodeEnum/OrNull` 回落，字符串/数值/布尔经 `asStringOrNull/asNumOr/asBoolOr` 兜底；抽查模型均有 `is num/is List/is Map` 前置守卫，无裸强转脏数据抛错路径。
  - **control 分发复核**：权限→参数→执行→审计→catch 闭环；`_validateArgs` 覆盖命令参数类型/枚举/范围。
  - **仓库释放复核**：本地/中继/局域网定时器、pendingTimers、relay/lan/直连链路与服务端通道、在途请求、告警冷却、外设控制器、流通道、sink 桥接订阅、采样器均在 `dispose()` 释放并置空。
  - **持久化复核**：令牌经 SecretStore 剥离出普通设置 JSON，读失败回落默认、脏条目跳过、设备 ID UUID v4 安全随机；加密后端（Keystore/DPAPI）仍阻塞原生。
  - **UI 禁用态复核**：`autoStart` 开关已启用接线（`onChanged` 接 `updateSettings` 并下发侧车），库内无残留 `onChanged: null` 的假可点入口；自启动真机拉起效果登记为 F-07 待验收项。
  - 结论：云端纯 Dart/Node/文档加固已到收口边界；剩余项全部阻塞原生/真机/双端联调（见 G 组）。基线维持：ds_protocol 61、ds_sensor 6、ds_control 108、ds_ui 26、ds_app 159、relay 24。
- **A1 英文文案字典补全（本轮）**：
  - **ds_ui 徽标去重复**：ChannelMode.relay 英文徽标由 `Relay relay`（重复啰嗦）改为 `Relayed`；对应 widget 字典断言同步更新。
  - **运行时长模板迁入字典**：`runtimeMinutes`/`runtimeHours` 原静态层文案含中文「运行」，切英文会漏译；迁入 `AppStringsDictionary`（zh 沿用现有中文，en 给 `$min min` / `$h h $m m`），`formatUptime` 改为接收字典参数，概览页调用点传入 strings；`page_common.dart` 纳入 `ds_app.dart` 公开导出。
  - **语言无关项保留静态层**：`manualConnectHint`/`relayUrlHint`（IP:端口示例）、`idEllipsis`（ID 截断）不依赖语言，保留静态层，不强行字典化。
  - 补字典模板与 `formatUptime` 中英/走分钟/走小时断言 2 组。验证：五包 analyze 0 issue；ds_protocol 61、ds_sensor 6、ds_control 108、ds_ui 26、ds_app 161（+2）、relay 24 全绿；format 0 changed。
- **A2 Dart 层针对性补单测（本轮）**：
  - **ds_protocol**：补 `DeviceInfo` 往返与脏 JSON 兜底（缺字段回落空串/unknown）；补 `ConnectionDiagnostics` 健康判定——`isHealthy`（在线 + 有控制通道 + 无 error 级）、`worstSeverity`（空问题 ok、多级别取最高）、`DiagnosticIssue` 等值/哈希与脏数据回落。ds_protocol 61 → 67。
  - **ds_control**：补 `PeerSession` 会话聚合层在线判定——设备离线任何状态不在线；在线时 connected/relay 在线、connecting/disconnected 不在线；补序列化往返与脏 JSON 兜底。ds_control 108 → 112。
  - **ds_ui**：补 `ResponsiveInfo` 边界档位（medium 竖屏两列底部栏、compact 横屏回退底部栏）与 `cardPadding` 随紧高度切换（12/16）断言。ds_ui 26 → 28。
  - 复核：ds_sensor 缓冲/不可变边界已覆盖、ds_app 各子域 store 与 secret 兜底已覆盖，本轮不重复补测。验证：五包 analyze 0 issue；ds_protocol 67、ds_sensor 6、ds_control 112、ds_ui 28、ds_app 161、relay 24 全绿；format 0 changed。
- **A4 兼容矩阵静态核对（本轮，纯文档）**：
  - 校正 `docs/19` 与代码现状偏差：relay 单测数 15 → 24；工具链基线补 CI 版本分布（analyze/android 走 runner stable 3.50.3，desktop 锁定 3.50.2，本地 3.50.2/Dart 3.14.2）；响应式层由「规划中」更正为 `ResponsiveInfo` 已统一封装且有单测。
  - 复核一致项：Android 9 项落地命令目录与 `mobileImplementedCommands` 一致；裸帧兜底编码目录音频 pcm16/视频 rawYuv 与代码一致；minSdk/targetSdk 跟随 Flutter 默认未写死；macOS/Linux/iOS/Web 无 runner 不支持。
  - 仍待真机：拓扑/EPERM 根因/采集回包/Windows 读数/AP 隔离入站（G-01~G-06），云端不可闭环。
- **A2 续 · page_common 纯映射加固（本轮）**：
  - **缺陷修复**：`metricIcon` 原分支顺序中 `cpu`/`battery` 前缀先于 `temperature` 判定，导致 `cpu.temperature`/`battery.temperature`/`gpu.temperature` 温度指标错配为内存/电池图标；将 `temperature` 分支提到最前，温度键统一映射温度计图标。
  - 补 `page_common_test.dart`：`formatValue` 整数/一位小数、指标键→图标/强调色映射（含温度优先于 cpu/battery/gpu 的防回归断言）、设备类型→图标。ds_app 161 → 165。
  - 复核：BinaryStreamChannel 成帧拆包/空帧丢弃/关键帧回调、P2pDirectChannel 回执/超时/dispose 收口、FrameDecoder 残片/脏帧/超长丢弃、relay 限流纯函数/sweep/429 均已有覆盖，本轮不重复补测。
- **A2 续 · 纯模型 / 注册表边界补测（本轮）**：
  - **ds_protocol**：补 `StreamQualityStats.grade` 三档边界（good/fair/poor，丢包与抖动两条阈值分支）、`AudioStreamSpec.bytesPerSample`/`VideoStreamSpec.pixels` 派生 getter、`defaultDirectionFor` 五角色方向映射、`PeripheralStreamSession.isActive/isPending` 派生判定、`copyWith` 不传保留原值与显式传 null 清空 quality/lastDisconnectedAt 的占位语义。ds_protocol 67 → 72。
  - **ds_sensor**：新增 `sensor_keys_test.dart`，覆盖 `SensorKey.byKey` 命中/未命中、`all` 注册表键唯一不重复、标签非空、双向可找回。ds_sensor 6 → 10。
  - **复核未补**：ds_control 状态机转移矩阵、relay 内部小工具（isTruthy/validId/normalizeInfo/safeEqual/normalizeAddr）均已有相邻集成或纯函数测试间接覆盖；`metricAccent` 温度键无专属配色分支，缺设计口径，登记待确认，不臆改。
- **决策落地（本轮，拍板口径）**：
  - **F-04 ABI 分包（已定：按 ABI 拆分多 APK，✅ CI 已验证）**：`build-android.yml` 构建命令改 `flutter build apk --release --split-per-abi`，产物收集由固定 `app-release.apk` 改为 glob `*-release.apk`；versionCode 由 Flutter 按 ABI 自动加 1000*ABI_VERSION，Gradle 侧无需手写 splits。CI 产物核实：arm64-v8a 18.71MB、armeabi-v7a 16.43MB、x86_64 19.95MB（原 fat APK 52.3MB），单包裁剪明显；upload-artifact 将三 APK 合并为一个 zip。**剩余待真机**：三架构装机运行兼容、老设备 armeabi-v7a 表现。
  - **视频编码优先（已定：H.264 优先）**：核对协商层 `_videoEncodingPreference` 现状即 `[h264, h265, rawYuv]`，H.264 优先、H.265 作能力项协商不默认开启、rawYuv 为调试裸帧兜底；协议层无需改动。真实硬编解码本体仍阻塞原生侧车（D-01）。
  - **监控上报（已定：保留可插拔抽象，暂不接后端）**：维持 `ErrorReporter`（Noop/Composite/Audit）与 `PerformanceSampler`/`PerformanceMonitor` 抽象；不引入第三方 SDK、不伪造上报成功。后端/文件上报通道待真机读数阶段再选定后接入（F-01.2/F-01.3 后续）。

## 8. G 组 · 阻塞/待真机确认清单（云端无法判定）

| 编号 | 待确认项 | 为什么阻塞 | 需要的环境/材料 |
|---|---|---|---|
| G-01 | 双端安装包是否最新 main | 旧包可能含已修复问题，结论会失真 | 真机安装包版本截图 |
| G-02 | 网络拓扑（同 WiFi/热点/跨子网/AP 隔离） | 决定广播发现与 TCP 直连可达性 | 两端 IP 网段与路由器隔离设置 |
| G-03 | EPERM 真机根因（权限/移动数据/ROM 限制） | 云端不可复现 UDP 行为 | 真机权限状态 + 操作记录 |
| G-04 | 原生采集真机回包是否非空 | 取决于桥接是否生效，云端无法交叉编译运行 | 双端概览指标/进程截图 |
| G-05 | Windows 工具链真机读数 | Linux 不能编译 Windows exe | Windows 真机运行读数 |
| G-06 | NAT/AP 隔离网络下的入站可达性 | 模拟器/隔离网络常拦入站 | 真机网络实测 |
| G-07 | 音频双向真机出声/延迟/断续/原生资源释放 | 云端不能跑 `AudioRecord`/`AudioTrack`/WASAPI，编码仅 PCM16、抖动缓冲在原生侧 | 双端真机音频联调记录与内存/句柄读数；上机勾选表见 `docs/21-m-b-audio-real-device-checklist.md`；骨架落地见 13.ai |
| G-08 | 视频/副屏双端真机出画、坐标映射与原生采集/渲染释放 | 云端不能跑 Camera2/MediaProjection/Desktop Duplication 与解码渲染，H.264/H.265 未落地 | Android 真机 + Windows 双端视频联调记录与画面/句柄读数 |

## 9. 与优化流程阶段映射

| 优化阶段（docs/17） | 对应未落地任务 | 进入条件 |
|---|---|---|
| 阶段1 止血加固 | F-01 错误捕获前置、F-05 能力一致性、F-06 中继鉴权止血、A-01/A-02 真机闭环 | 阶段0 基线绿、回归用例成稿 |
| 阶段2 架构拆分 | 不新增原生任务；为 D-04/E-05 稳定抽象 | 阶段1 错误可见性就位 |
| 阶段3 体验一致性 | E-03 真机读数核对、F-03/F-04 体验与体积 | 阶段2 结构稳定 |
| 阶段4 安全加固 | D-04 E2EE、E-05 加密存储 | 阶段2 通道/会话抽象稳定 |
| 阶段5 外设管线 | B-01/B-02、C-01~04、D-01~03、E-01/E-02/E-04 | 对应原生/真机环境就绪 |
| 阶段6 工程化收尾 | F-01 监控、F-02 兼容矩阵、F-03 i18n、F-04 体积 | 各主线功能验收后 |

## 10. 里程碑顺序（建议执行）

1. **M-A**：A-01 控制链路真机闭环 + A-02 EPERM 根因（无需新原生开发，先做）。
2. **M-B**：B-01/B-02 音频双向可闻。
3. **M-C**：C-01~04 视频/副屏可见可触。
4. **M-D**：D-01~03 编码、自适应、重连加固；D-04 与 E-05 安全项在抽象稳定后跟进。
5. **M-E**：F-05 收口能力面一致性，F-01/F-02/F-03/F-04 工程化收尾，长稳测试后出包。

> 每完成一个里程碑：五包 `flutter analyze` + `flutter test`、relay `npm test`、`dart format --set-exit-if-changed`，CI 三流水线 success 后再核销 `docs/14` 对应条目。

## 11. 本轮云端落地记录（P10：已落地命令入口补齐 + 外设文案诚实化）

**真机反馈核对（静态审查，证据在源码）**：双方链路在线、本机遥测非空；外设五开关置灰、调音量等命令无入口。

- **P10-1 已落地命令 UI 入口补齐（✅ 云端 Dart/UI 落地）**：原生 `executeCommand` 已实现 `volumeSet` / `displayBrightnessSet` / `flashlightToggle` / `ringPhone` / `mediaStop`，但概览此前仅暴露 4 个媒体命令。新增 `SystemControlPanel`（ds_ui），经 `commandAvailable` 按对端能力独立判定：音量 / 亮度滑块（0-100，拖动结束下发）、闪光灯 toggle、响铃寻机、媒体停止；对端不支持即置灰，Windows 空目录自然不出现。
  - 状态回环：音量 / 亮度当前档位由两侧侧车纳入周期遥测回读——Android `AudioManager` 媒体音量档位 / 最大档位归一化、`Settings.System` 屏幕亮度 0-255 归一化；Windows `IAudioEndpointVolume.GetMasterVolumeLevelScalar`、WMI `WmiMonitorBrightnessInstances.CurrentBrightness`。概览面板打开 / 收到遥测帧时读取对端最近一次读数回填滑块；拖动期间（onChanged 置拖动态）不被外部帧打断，松手才下发。未收到读数前保留占位 50；本机本地改动由下一轮周期采集回读上行，事件级即时推送（不等下一轮轮询）仍待状态通道落地。
  - 测试：ds_ui 补 2 条 Widget 回归（全禁用不触发回调 / 可用态触发并回传闪光灯状态）；ds_ui 28 → 30。
- **P10-2 外设禁用文案诚实化（✅ 落地）**：`peripheralSelectHint` 由"选择对端设备后可用"改为"需先选择对端设备"，去掉"选了即可用"的承诺；已连但角色管线未接通仍显示"该外设管线尚未接通"，避免误读为连接问题。

**仍阻塞（云端不可替代）**：

- 外设原生管线 B-01/B-02、C-01~04：麦克风 / 喇叭 Dart 骨架与原生桥接在，端到端音质 / 双向通话未真机闭环；摄像头 / 副屏原生回 unsupported；收音机扩展无原生映射（占位卡片，待决策保留 / 下线）。
- E-02 Windows 受控命令全回 unsupported，桌面端命令目录为空。
- 音量 / 亮度当前值已纳入周期遥测回读并回填滑块（本轮落地）；事件级即时推送（本机改动不等下一轮 5s 轮询即刷新对端）待状态通道落地。

## 12. 本轮云端落地记录（P11：控制不可用原因诊断上屏 + 热点发现兜底梳理）

**真机反馈核对（静态审查，证据在源码）**：双方能连上，但控制入口全灰、看不出原因；同 Wi-Fi 可发现，手机开热点（同局域网）发现不到。

**控制不可用的四道闸（`commandAvailable`，源码可核）**：对端非空 → 有控制通道 → 对端在线 → 权限 `canRun` → 能力 `supportsCommand`。此前诊断摘要只覆盖"未见到 / 离线 / 无通道 / 中继 / 健康"，缺"能力声明是否到达""权限档位""对端目录是否为空"三道闸，界面静默置灰、无可读原因。

- **P11-1 诊断闸点可见性（✅ 云端 Dart/UI 落地）**：
  - `diagnosticsFor` 在线有通道分支补三类 issue：`capability-missing`（能力声明未到达）、`peer-catalog-empty`（能力目录为空，Windows 现状）、`permission-basic`（基础档仅遥测，需到设备页升二级控制）。
  - 概览系统控制面板下方展示首要非健康闸点文案，不再静默全灰；设备页诊断摘要同步可见。
  - 文案字典 zh/en 齐备；ds_app 补 1 条诊断闸点单测（缺能力 / 目录空 / 升档后 basic 闸点消失），ds_app 165 → 166。
- **P11-2 热点 / 隔离网络发现兜底（⚠️ 静态梳理，连通性待真机验证）**：
  - 自动发现走 UDP 37021 组播（239.255.255.250）+ 广播；手机热点常启用 AP 隔离 / 转发受限，组播广播可能被拦，表现为同网段也搜不到。
  - 兜底为 TCP 37022 手动直连 `IP:37022`（单播，不依赖组播）；热点下单播是否互通、手动直连能否建链，云端无法复现，需真机实测。
  - 中继 8760 是跨网段 / 隔离网络的另一兜底路径，需双端登录同一中继服务。

**仍阻塞（云端不可替代）**：

- 真机判定当前卡在哪一道闸：需双端最新包后看概览诊断提示 / 设备页诊断摘要与审计日志（命令回执、能力帧到达时间）。
- M-A 控制链路真机闭环 + EPERM 根因；M-B 音频双向；M-C 视频 / 副屏；E-02 Windows 受控命令目录；配对默认 basic 是否提升属待决策安全项，未擅自改。

## 13. 本轮全量连通性复核（P12：媒体状态接线补齐 + 功能面诚实盘点）

**复核方法**：逐子系统静态走查双端入口装配、采集轮询、入站分发、命令下发/回执、直连/中继建链、告警触发、UI 接线；对照能力目录与原生 `when` 分支，确认无"目录声明但原生不实现"的假命令。

**已闭环（Dart 层可验证，单测覆盖）**：
- 双端装配：错误上报、本机轮询、LAN 发现、TCP 监听、中继发现均在 `initState` 启动；未注入客户端判空返回，不造假对端。
- 本机遥测/进程/蓝牙采集回填本机分区并周期上行；入站 12 类 kind（telemetry/processes/bluetooth/command/ack/pairing/capability/clipboard/notification/media/displays/summary）全部分发，未知 kind 落审计。
- 配对邀请/接受/回执身份校验；命令下发去重、10s 超时、回执审计；入站命令经 CommandDispatcher 统一权限/参数/执行/审计，ack 回传。
- 直连服务端首帧挂出站通道、客户端 attachDirectLink；中继注册/心跳/在线列表/收件箱轮询；告警阈值匹配 + 冷却去重；趋势历史缓冲；快捷动作编辑与下发。
- 能力目录与原生一致：Android 9 项（音量/亮度/闪光灯/响铃/5 媒体命令），其余命令原生回 unsupported；UI 入口经 `commandAvailable` 四道闸过滤，不支持即置灰。

**P12-1 媒体状态本机接线补齐（✅ 云端 Dart 落地）**：采集器 `collectMediaState` 与 Android `getMediaState`（MediaSessionManager）原生就绪，但仓库轮询此前未接。本轮 `_collectLocal` 增采媒体状态、回填本机分区，`_reportToPeers` 向在线对端 `sendMedia`；补 1 条本机媒体回填单测，ds_app 166 → 167。

**仍未落地 / 诚实禁用（不包装成可用）**：
- 通知 / 剪贴板本机上行：采集器与原生桥接就绪，但需增量追踪（避免周期刷屏）与通知监听/剪贴板授权，涉隐私，暂不接轮询上行，待决策。
- 文件互访：协议已增 `fileList`/`fileTransfer` kind 与入站分发骨架（F-08）；字节通道、目录遍历、分片收发、断点续传与文件选择发起动作仍未落地。
- 外设五角色：`peripheralRoles` 空，开关诚实禁用；麦/喇叭骨架在，摄像头/副屏原生 unsupported，收音机无原生映射。
- Windows 受控命令目录为空（E-02）；桌面蓝牙枚举空；显示器清单/系统摘要本机采集未接入站以外路径。
- `autoStart` 自启动原生接线已落地（Android 接收者 + Windows Run 项 + UI 开关启用），真机后台拉起/注册表生效待验收；Opus/AAC、H.264/H.265 压缩编码未落地；E2EE 对称后端/加密存储 Dart 骨架在，ECDH 协商与 Keystore/DPAPI 密钥托管待原生。
- 以上原生/真机项云端不可替代，需双端真机联调（M-A~M-E）。

### 13.x 热点 / AP 隔离场景发现根因复核（P12-2）

**真机反馈**：手机开热点、电脑连入（或反向），两端在同一网段，但互相发现不到；同 Wi-Fi 下可发现。

**分层根因（源码核实）**：

| 层 | 结论 | 证据 / 状态 |
|---|---|---|
| 二层拓扑 | 热点下两端确实同段（手机 softap 通常 192.168.43.x，Windows 热点 192.168.137.x），单播 IP 可达；但"同段"不等于"广播/组播互通" | AP 模式常带客户端隔离与广播抑制，广播/组播包在 AP↔station 间被丢弃 |
| 组播轨道 | **只发不收**：Dart:io `RawDatagramSocket` 仅暴露 `multicastHops`/`multicastLoopback`/`multicastInterface`，无 `joinGroup`/`leaveGroup`，socket 未加入 239.255.255.250，组播包到达网卡也不投递 | 原生侧车缺口（Android `DatagramSocket.joinGroup` / Windows `WSAJoinLeaf`），Dart 层无法替代，列入 M-E |
| 广播轨道 | 全局广播 255.255.255.255 + 子网广播兜底；**本轮修复多接口漏推**：原 `_deriveSubnetBroadcast` 只取首个本机 IPv4 推导广播，手机同时挂蜂窝 + softap 时可能漏掉热点网段 | ✅ 本轮改为 `subnetBroadcastsFor` 逐接口推导、去重保序，`_sendAnnounce` 遍历全部子网广播推送；补 1 条多接口去重纯函数单测，ds_control 112 → 113 |
| 单播兜底 | TCP 37022 手动直连（`IP:37022`），不依赖广播/组播；服务端 `ServerSocket.bind(anyIPv4, 37022)`，客户端 `Socket.connect` | 代码已实现；热点下是否建链受 Windows 防火墙入站规则、两端是否同段影响，待真机验证 |
| 中继兜底 | 中继 8760 可跨隔离网络，但 `relayBaseUrl` 默认空 → `relay = null`，未配置时不启用第二条自动路径 | 需在设置页填中继地址 + token；内置默认公网中继涉部署与隐私，未擅自加 |
| 桌面防火墙 | 桌面端为绿色 zip，未内置 Windows Defender 入站放行规则；37021/37022 入站可能被拦（电脑收不到手机包的常见原因） | 待打包/安装器阶段补防火墙规则，或真机手动放行 |

**本轮云端落地（✅ Dart 层）**：多接口子网广播逐接口推送 + 纯函数单测；analyze 0 issue、format 0 changed。

**仍待真机 / 原生（云端不可替代）**：
- 热点下手动直连 `IP:37022` 是否建链；Windows Defender 是否放行 37021/37022；两端 IP 段是否一致。
- 原生组播 `joinGroup` 侧车（收组播）；桌面防火墙规则打包；中继默认地址是否内置（待决策）。

### 13.y Windows 被控命令首批落地（P13：媒体五键）

**真机反馈**：链路已建立（局域网直连、控制通道已建立），诊断先报"尚未收到对端能力声明"，随后变为"对端暂未开放可受控命令（能力目录为空）"。核对结论：能力帧上行/到达/回填链路闭合（6 秒内从 missing 变为目录为空），卡点是 Windows 端命令目录原为空、原生侧车 `executeCommand` 全回 unsupported（E-02）。

**本轮云端落地（✅ Dart 目录 + Windows C++ 侧车，CI windows-latest 编译校验）**：
- `desktopImplementedCommands` 登记首批 5 项系统媒体键：`mediaPlayPause / mediaNext / mediaPrevious / mediaStop / mediaMuteToggle`。
- Windows 侧车 `executeCommand` 经 `WM_APPCOMMAND` 广播到前台媒体会话落地五键（APPCOMMAND 码：播放暂停 13 / 下一曲 11 / 上一曲 12 / 停止 14 / 静音 8）；未识别命令仍回 unsupported，不伪造成功。
- 目录校验：5 项均有 `controlMedia` 权限映射、不在高危集合；测试断言同步更新。

**仍未落地（Windows 侧车，留待后续）**：
- `volumeSet` 主音量（需 `IAudioEndpointVolume` COM 枚举渲染端点）；`displayBrightnessSet` 亮度（WMI `WmiMonitorBrightness`，台式机/外接显示器常不支持）；会话控制（锁屏/休眠等属高危，未审批不入目录）；进程/输入控制。
- 媒体键对具体播放器的响应取决于应用是否注册系统媒体会话；云端无法真机验证，需双端实测回执与实际播放控制。

### 13.z Windows 音量 / 亮度被控命令落地（P14）

**本轮云端落地（✅ Dart 目录 + Windows C++ 侧车，CI windows-latest 编译校验）**：
- `volumeSet`：经 Core Audio `IMMDeviceEnumerator` → 默认渲染端点 → `IAudioEndpointVolume.SetMasterVolumeLevelScalar` 设主音量标量（0..100 → 0..1）；链接 `mmdevapi.lib`/`ole32.lib`。
- `displayBrightnessSet`：经 WMI `root\wmi` 的 `WmiMonitorBrightnessMethods.WmiSetBrightness` 设亮度（0..1 → 0..100）；链接 `wbemuuid.lib`/`oleaut32.lib`。台式机/外接显示器不暴露该 WMI 接口时回 unsupported，不伪造成功。
- `desktopImplementedCommands` 扩为 7 项（5 媒体键 + 音量 + 亮度）；目录校验与测试断言同步更新。

**仍待真机 / 原生（云端不可替代）**：
- 音量在默认渲染端点被独占 / 通信设备被设为默认时的回落；亮度在各机型（笔记本面板 / DDC/CI 外接屏）的实际支持情况。
- 会话控制（锁屏/休眠/注销）、进程与输入控制仍属高危/未落地，未入目录。

### 13.aa 直连能力帧未到达根因修复（P15：出站身份信封 + 惰性建会话 + 能力握手）

**真机现象**：两端 TCP 已直连、控制通道显示"链路正常"，但对端一直"尚未收到能力声明"，遥测 / 命令回执同样收不到。

**根因（Dart 层复核定位）**：
- **出站直连帧信封缺 `from`**：`P2pTcpLink.tcpLinkSender` 原只写 `{kind, payload}`，未带本机 deviceId；对端入站 `from == null` 即被 `_handleInboxMessage` 丢弃，导致能力 / 遥测 / 回执等双向都收不到（中继帧本就带 `from`，故仅直连暴露）。
- **入站会话无惰性兜底**：手动直连 / 被连服务端在发现与配对阶段尚未登记对端，入站首帧到达时 `_sessionOf(from)` 落空，后续能力 / 遥测被忽略。
- **能力握手空窗**：能力帧原先只挂在 5 秒采集周期里，建链瞬间不立即互发。

**本轮落地修复**：
- 出站帧信封补 `from`：`tcpLinkSender(localDeviceId)` 输出 `{from, kind, payload}`，与中继信封对齐。
- 入站通用入口按 `from` 惰性补建 / 唤醒在线会话（`_ensurePeerOnline`）；配对帧 `pairing` 仍走专属身份鉴权，不在此预建会话，防止伪造回执纳入陌生设备。
- 会话新建 / 离线唤醒后立即回发本机能力声明（`_reportCapabilityTo`），不等采集周期；直连建链成功状态同步上报能力。
- `upsertPeer` 合并时保留已有 `capability`，避免被空会话覆盖成 null。

**仍待真机验证**：直连双向能力 / 遥测 / 回执到达；手动直连（未知对端 ID）与被连服务端两条路径的身份回填；回环单测已覆盖出站 `from` 信封、惰性建会话、能力回发与配对身份忽略。

### 13.ab 手机控电脑方向参数类型兼容修复（P16）

**真机现象**：电脑→手机方向（亮度 / 闪光灯 / 响铃 / 媒体播放）已可用；手机→电脑方向被控失败，回执"参数无效：缺少 volume 参数"；触摸板不可用。

**根因**：Windows C++ 侧车 `numericArg` lambda 只兼容 `double` 与 `int64_t`，漏了 `int32_t`；Flutter 标准编解码把 Dart 小整数（音量 0–100）编码为 `int32_t`，于是音量解析失败返回 -1，被回"缺少 volume 参数"。回执文案来自原生侧车而非 Dart dispatcher，说明权限校验已放行、命令确实到达被控端。

**本轮落地**：
- `numericArg` 补 `int32_t` 兼容分支，与 `int64_t` / `double` 并列。
- 复核一致项：通道名 `com.devicemesh/control`、方法名 `executeCommand`、媒体五键命令名 cpp/Dart 对齐；权限映射音量 / 亮度 / 媒体均在 standard 档；入站 `command` 帧 → `_handleIncomingCommand` 路由正常；桌面 capability 装配 7 项目录。

**边界（不造假可用）**：
- 触摸板 `pointerMove / Tap / Scroll / Drag`：两端原生均未实现、目录未登记，`commandAvailable` 判 false，触摸板区域诚实禁用；待 M-C 输入控制落地。
- 媒体键经 `WM_APPCOMMAND` 广播到前台媒体会话，具体播放器是否响应取决于其是否注册系统媒体会话；回执 success 与实际播放效果需分开判断。
- 亮度在台式机 / 外接显示器不暴露 WMI 接口时回 unsupported。

**待真机验证**：音量 int 参数修复后回执是否 success；亮度 0..1 口径在 Windows 机型表现；媒体键实际播放控制；触摸板未落地时禁用提示是否清晰。

**P16 出包（commit aac3fea，CI 三绿）**：
- arm64-v8a：https://aka.doubaocdn.com/s/WlXv6SMNs6
- armeabi-v7a：https://aka.doubaocdn.com/s/0h7QuqyaAZ
- x86_64：https://aka.doubaocdn.com/s/EXZS2480Uv
- Windows：https://aka.doubaocdn.com/s/TfIPtkUaUD

### 13.ac 外接屏亮度 DDC/CI 兜底（P17）

**真机回执（aac3fea 包）**：音量调节成功（P16 int32_t 修复生效）；亮度两次失败 `unsupported · 亮度 WMI 查询失败`。用户为外接扩展屏，且屏本身支持亮度调节。

**根因**：原亮度仅走 WMI `WmiMonitorBrightnessMethods`，该接口只覆盖笔记本内置面板；外接便携屏 / 扩展屏一般不暴露 WMI 亮度方法，且原实现只取第一个监视器实例。

**本轮落地（Windows C++ 侧车）**：
- WMI 路径改为遍历全部监视器实例（不再只取第一个）；内置面板仍优先走 WMI。
- WMI 不可用时追加 DDC/CI 兜底：`EnumDisplayMonitors` → `GetPhysicalMonitorsFromHMONITOR` 枚举物理显示器 → `SetVCPFeature(handle, 0x10 /*Brightness*/, percent)`（VESA MCCS over I2C，dxva2.dll）；任一物理显示器写入成功即回执成功。
- 链接 `dxva2.lib`；头 `physicalmonitorenumerationapi.h` / `lowlevelmonitorconfigurationapi.h`。
- 兜底失败区分文案：枚举到显示器但 DDC 不响应 → "外接屏 DDC/CI 未开启或不响应亮度指令"；未枚举到物理显示器 → "未枚举到可控制的物理显示器"。

**边界 / 待真机验证**：
- DDC/CI 需在显示器 OSD 菜单中开启；部分便携屏 / Type-C 转接不暴露 I2C 通道，仍可能不响应。
- 外设五角色（摄像头 / 麦克风 / 喇叭 / 收音机 / 副屏）两侧 `peripheralRoles` 仍为空，采集 / 回放 / 虚拟设备管线属 M-B / M-C 原生落地；卡片按口径禁用、文案"该外设管线尚未接通"，不造假可用。

**待真机验证**：外接屏 DDC/CI 路径亮度是否生效；内置面板 WMI 路径未回归。

**P17 出包（commit e605ad8，CI 三绿）**：
- arm64-v8a：https://aka.doubaocdn.com/s/mttc2zkmFS
- armeabi-v7a：https://aka.doubaocdn.com/s/ZZBKl1fGgi
- x86_64：https://aka.doubaocdn.com/s/8uv5jZCyGV
- Windows：https://aka.doubaocdn.com/s/b1D9EkHwkW


### 13.ad Windows 被控触摸板鼠标注入（P18）

**P18 出包（commit d9fdffb，CI 三绿；首轮 build-desktop C2039 字段名 `dwTime` 已修复）**：
- arm64-v8a：https://aka.doubaocdn.com/s/lv86dyziYH
- armeabi-v7a：https://aka.doubaocdn.com/s/1fsLIX5qhX
- x86_64：https://aka.doubaocdn.com/s/zYcmLHfVzD
- Windows：https://aka.doubaocdn.com/s/Uu1QXkNTxw

**背景**：触摸板命令枚举、权限映射、Dart 参数校验、UI 发送参数早已就绪，缺 Windows 原生执行器。手机控电脑方向：手机触摸板 → 电脑鼠标。

**本轮落地（Windows C++ 侧车 `mesh_platform_handler.cpp`）**：
- 指针注入辅助：`MapMouseButton`（left/right/middle ↔ LEFTDOWN/UP、RIGHTDOWN/UP、MIDDLEDOWN/UP）；`InjectMouseEvent`（`INPUT_MOUSE` 经 `SendInput`）；`MovePointerBy`（`GetCursorPos` + `SetCursorPos` 相对偏移）；`ClickPointer`（支持双击连发）；`ScrollPointer`（垂直 `MOUSEEVENTF_WHEEL`、水平 `MOUSEEVENTF_HWHEEL`，`WHEEL_DELTA` 刻度）；`DragPointer`（start=按下 / move=移动 / end=抬起）。
- 分发四条：`pointerMove` / `pointerTap` / `pointerScroll` / `pointerDrag`；参数解析补 `stringArg` / `boolArg`，数值兼容 int32_t / int64_t / double（P16 口径延续）。
- 能力目录 `desktopImplementedCommands` 登记指针四件；目录测试断言同步。

**边界 / 待真机验证**：
- 相对位移模型：触摸板多指/惯性由 Dart 侧换算为 dx/dy；注入落点取决于系统鼠标加速与目标窗口焦点。投屏预览走另一条 `x/y` 绝对定位通道（见第 68 段），不受鼠标加速影响。
- 云端 Linux 无法交叉编译 Windows exe，原生注入行为以真机 + CI `build-desktop` 结果为准。

### 13.ae 剪贴板上行 / 下行闭环（P19）

**背景**：剪贴板帧此前只入库展示：发送端 `sendClipboard` 可发帧；收件端 `_handleClipboard` 仅 `addClipboard` 入库，未写系统剪贴板；也无本机剪贴板采集调用方。Android 侧车已有 `getClipboard` 读取方法可参照。

**本轮落地**：
- **上行（本机 → 对端）**：repository 新增 `readLocalClipboardText()`（经原生桥 `getClipboard`，空文本 / 桥未挂载 / 异常返回 null）与 `shareLocalClipboard(peerId)`（受 `clipboardSync` 开关；桥取到文本后构造文本条目，`preview` 截断 60 字，出站 clipboard 帧）。文件页剪贴板区标题右侧加"发送本机剪贴板"按钮，选中对端可用。
- **下行（对端 → 本机）**：`ClipboardTile.onTap` 点击条目经 `Clipboard.setData` 写入本机系统剪贴板，提示"已复制到本机剪贴板"；空文本不动作。**不做自动覆盖本机剪贴板**，避免隐私问题，由用户主动点击落盘。
- Windows 侧车补 `getClipboard`：`OpenClipboard` → `CF_UNICODETEXT` → `GlobalLock` 取宽串转 UTF-8，附时间戳；无文本返回空映射，不编造内容。
- 本地化文案（zh/en）：`clipboardSendLocal` / `clipboardCopied` / `clipboardEmptyLocal` / `clipboardSent`。

**边界 / 待决策**：
- 图片 / 链接类型条目仅支持文本回写；图片引用走文件通道，本轮未打通。
- 自动同步（复制即推对端、收到即写本机）未接；现行为手动触发。是否开启自动剪贴板镜像、是否默认提升配对档位，列入待决策。
- 通知上行：Android 监听服务骨架在、上行未接；Windows 通知读取受限，本轮不在范围。

### 13.af 独立 TCP 媒体通道装配（M-B1，#302）

**背景**：信令 TCP（37022）是换行 JSON 帧，二进制 PCM/视频混入必然解析崩；音视频信封（`audio_stream_codec`/`video_stream_codec`）自带魔数 + 长度前缀，可跨 TCP 流式拆包。此前 `BinaryStreamChannel` 成帧/拆帧齐备，但从未被真实 socket 装配，仓库桥接骨架（source 原生帧 → channel.send、sink inboundPackets → 原生回放）等待通道接入。

**本轮落地（纯 Dart 通道装配 + 接线骨架，原生接方法名 CI 编译兜底，真机待验）**：
- 新增 `ds_control/lib/media_tcp_channel.dart`：`MediaTcpChannel` 独立 TCP 媒体通道，与信令链路隔离（媒体端口规划 **37023**，不复用信令混帧、不预留 UDP）。工厂 `connect`（主动连出）/ `listen`（独占绑定监听）/ `fromServer`（复用外部常驻 server，备用）；内部复用 `BinaryStreamChannel` 成帧拆帧。服务端绑定后即返回通道，首个连接异步到达再接入；连接到达前出站帧静默丢弃。
- `BinaryStreamChannel` 抽出 `encodeForSend`（信封成帧复用）与 `attachInbound`（socket 晚到后接入，已打开则立即重订阅）；入站源字段由 final 改为可重挂。
- 仓库装配 `_ensureMediaChannel(controller)`：按对端直连地址解析 host；谁主动连出复用信令字典序判定（设备 ID 较小一方连出，与 `maybeConnectDirect` 一致）；角色 → 信封类型（摄像头/副屏走 video，麦克风/喇叭/收音机走 audio）；编码取协商规格。建链异常落会话 error 态，不抛未捕获错误。`startPeripheral` 成功激活后、入站 `acceptInboundPeripheral` 同意后分别装配通道并 `attachStreamChannel`。
- 仅中继可达（无直连地址）时不建媒体 TCP 通道，静默跳过；不在信令链路上伪造媒体入口。

**验证基线**：五包 analyze 0 issue；ds_protocol 72、ds_sensor 10、ds_control 117（+3 通道往返测试）、ds_ui 30、ds_app 170 全绿；relay 24 pass / 0 fail；format 0 changed。commit `dea8092`，CI analyze / build-android / build-desktop 三流水线 success。

**出包（0.3.0，CI 三绿）**：
- arm64-v8a：https://aka.doubaocdn.com/s/oQZHitXx1u
- armeabi-v7a：https://aka.doubaocdn.com/s/YLeUm9UdLR
- x86_64：https://aka.doubaocdn.com/s/VXmImma397
- Windows：https://aka.doubaocdn.com/s/gsIoqqos5N

**边界 / 待办（#303/#304 及后续）**：
- 多角色并发复用同一监听套接字的多路分派尚未做：当前一条会话对应一条媒体通道，`listen` 独占绑定 37023；mic + camera 并发的 server 多路分派随原生采集落地阶段补齐。
- 原生采集/回放：Windows WASAPI 渲染回放已落地（#303 部分，见 13.ag），采集 loopback 线程未动工；Android AudioRecord/AudioTrack 双向骨架贯通待真机（#304）。云端 Linux 不可交叉编译 Windows exe、不可真机复现，原生行为靠 CI build-desktop 编译兜底 + 真机回执。
- 编码本体（Opus/AAC/H.264）、抖动缓冲/乱序重排、自适应码率待 M-B/M-D 阶段。
- 上行帧分发兜底（✅ 已修复，commit `3405974`）：`handleNativeAudioFrame` / `handleNativeVideoFrame` 遍历 source 会话时跳过 `stopped` / `error` 终态会话，避免条目移除滞后导致残留帧误推通道并计入采样；sink 桥接订阅随 `_detachStreamChannel` cancel 释放，复核无残留。



### 13.ag Windows WASAPI 采集 + 回放落地（M-B1，#303）

**背景**：媒体通道装配后，Windows 侧车 `playAudioFrame` 与 `startMicCapture` 均回 unsupported；Dart↔Windows 方法名契约另有断裂（Dart 下发 `startMicCapture/startCameraCapture`，cpp 只监听 `startSystemAudioCapture/startVideoCapture`）。本轮在 Windows 原生侧车落地 WASAPI 外放回放与 loopback 系统声采集，并补齐方法名别名；未接通的管线（摄像头 / 副屏 / 麦克风端点）仍诚实占位，不伪造可运行入口。

**回放落地（Windows C++ 侧车，CI build-desktop 编译兜底，真机出声待验）**：
- 新增 `EnsureAudioRenderer`：`MMDeviceEnumerator` → `GetDefaultAudioEndpoint(eRender/eConsole)` → `Activate(IAudioClient)` → `GetMixFormat` → `Initialize(SHARED, CROSSPROCESS)` → `GetService(IAudioRenderClient)`，端点资源惰性初始化、失败回填错误信息。
- 新增 `PlayAudioFrame`：按端点混音格式 `nBlockAlign` 切帧，`GetBuffer` → 拷字节 → `ReleaseBuffer`；元素取值兼容 int32 / int64 / double；空帧 / 初始化失败返回 false。`ReleaseAudioRenderer` 析构释放 render/client/format，重复调用安全。

**采集落地（loopback 系统声回采上行）**：
- 新增 `StartAudioCapture`：默认渲染端点 `GetDefaultAudioEndpoint(eRender)` → Activate / GetMixFormat / `Initialize(SHARED, LOOPBACK)` → GetService `IAudioCaptureClient` → `Start()` 启动数据流，失败路径逐级释放 capture / format / client / enumerator。
- 新增 `CaptureLoop` 后台线程：`GetNextPacketSize` 取包 → `GetBuffer` 读包（跳过 `AUDCLNT_BUFFERFLAGS_SILENT` 静音包）→ 组 PCM 字节列表 → `channel_->InvokeMethod("onAudioFrame", ...)` 回传 Dart → `ReleaseBuffer`。
- 新增 `StopAudioCapture`：置停止标志 → join 采集线程 → 释放 capture / client / format；析构先停采集再释放回放，采集与回放资源独立管理、互不释放。
- 采集 / 摄像头 / 副屏 / 视频渲染分支补 Dart 侧方法名别名（`startMicCapture/stopMicCapture`、`startCameraCapture/stopCameraCapture`）；采集启动接 `StartAudioCapture`，停止接 `StopAudioCapture`。

**编译兜底记录**：首跑 C2039（误写 `GetDefaultEndpoint`，正确 `GetDefaultAudioEndpoint`，与现有 `SetMasterVolume` 写法一致）已修正；次跑 C1083（include 了不存在的 `audiocaptureclient.h`，`IAudioCaptureClient` 本就由 `audioclient.h` 提供）已移除多余头文件。复核其余 WASAPI 签名（Activate / GetMixFormat / Initialize / GetService / GetBuffer / ReleaseBuffer / GetNextPacketSize）无同类错误。

**验证基线**：本轮改 Windows C++ 侧车与头文件，Dart 未变，沿用 13.af 基线（五包 analyze 0 issue；ds_protocol 72、ds_sensor 10、ds_control 117、ds_ui 30、ds_app 170 全绿；relay 24 pass / 0 fail；format 0 changed）；CI analyze / build-android / build-desktop 三流水线 success。commit `bc126d7`（WASAPI 回放 + 别名对齐）、`79993ad`（修正 `GetDefaultAudioEndpoint`）、`a7da00b`（loopback 采集线程落地）、`2f4b5de`（移除不存在的 audiocaptureclient.h）。

**出包（0.3.0，CI 三绿）**：
- arm64-v8a：https://aka.doubaocdn.com/s/KsJISaZrOw
- armeabi-v7a：https://aka.doubaocdn.com/s/D0YYVrsvXa
- x86_64：https://aka.doubaocdn.com/s/jUKlZy2P9q
- Windows：https://aka.doubaocdn.com/s/mIburN3wQK

**边界 / 待办**：
- 资源回滚收尾（✅ 已修复，commit `a8727a7`）：`StartAudioCapture` 原在 `client->Start()` 失败时局部指针已 Release、成员 `capture_client_/audio_capture_/capture_format_` 未清空形成悬垂，后续 `StopAudioCapture` 会二次 Release；改为启动成功后再登记成员，失败路径成员保持 null。渲染回放路径复核无同类悬垂。
- COM 句柄规范收尾（✅ 已修复，commit `f732a48`）：渲染 / 采集 / 主音量三处 `GetDefaultAudioEndpoint` 失败分支在 `device` 已填充时未 `Release`，按 COM 规范补 `if (device != nullptr) device->Release();`；其余枚举 / 激活 / 混音格式失败路径逐级释放复核完备。
- 格式匹配缺口：WASAPI 端点混音格式可能为 IEEE float32，而对端当前推 PCM16，直接写字节会失真/噪声；采样率 / 声道 / 位深随编码协商（M-D）阶段收尾，本轮代码注释与台账已标注。
- 采集范围为 loopback 系统回放声；麦克风物理端点（eCapture）已按 `source` 参数化（见 13.ai T3），Dart 侧端点选择尚未透传。
- Android 真机音频回传 / 外放待验（#304 规格透传已落地，见 13.ah）。
- 多角色并发复用同一监听套接字的多路分派尚未做：当前一条会话对应一条媒体通道，`listen` 独占绑定 37023。



### 13.ah Android 音频规格透传落地（M-B1，#304）

**背景**：Android `AudioRecord` / `AudioTrack` 此前硬编码 44.1kHz / 单声道 / 16bit，未消费 Dart 会话协商出的 `AudioStreamSpec`；Dart 侧 `startMicCapture` / `playAudioFrame` 已在入参携带 `spec`（`session.spec?.toJson()`），原生侧未解析。

**本轮落地（Android Kotlin 侧车，CI build-android 编译兜底，真机出声 / 回采待验）**：
- 新增 companion `AudioSpecConfig(sampleRate, channels, bitDepth)` 与 `parseAudioSpec`：从 spec map 解析采样率 / 声道 / 位宽，越界 clamp（8000–192000 Hz、1–2 声道、8–32 bit），字段缺失回落默认 44.1kHz / 单声道 / 16bit，不抛异常。
- 声道 / 编码映射：`channelIn`（MONO/STEREO 采集）、`channelOut`（MONO/STEREO 回放）、`encoding`（8→PCM_8BIT、24→PCM_24BIT_PACKED、32→PCM_32BIT，其余→PCM_16BIT）。
- `startMicCapture` 接收 spec map，按规格配置 `AudioRecord`；`playAudioFrame` 接收 spec map，首帧更新 `speakerSpec` 后惰性创建 `AudioTrack`，轨道规格由首帧 spec 决定，中途变更不重建。
- 分发入口 `startMicCapture` / `playAudioFrame` 透传 `call.argument("spec")`。

**验证基线**：本轮改 Android Kotlin 侧车，Dart 未变，沿用 13.af 基线（五包 analyze 0 issue；ds_protocol 72、ds_sensor 10、ds_control 117、ds_ui 30、ds_app 170 全绿；relay 24 pass / 0 fail；format 0 changed）；CI analyze / build-android / build-desktop 三流水线 success。commit `ae7a7a1`。

**出包（0.3.0，CI 三绿）**：
- arm64-v8a：https://aka.doubaocdn.com/s/PVJy4pCRiF
- armeabi-v7a：https://aka.doubaocdn.com/s/r3nPsUDWHL
- x86_64：https://aka.doubaocdn.com/s/iXdan6Z8Ur
- Windows：https://aka.doubaocdn.com/s/hjqVCgcyfy

**边界 / 待办**：
- 真机联调：AudioRecord 回采上行、AudioTrack 外放是否出声 / 断续 / 底噪，需真机核对；厂商 ROM 后台录音限制待验。
- 编码本体（Opus/AAC）尚未接入，当前仍为 PCM 直传；抖动缓冲 / 乱序重排随 M-B/M-D 收尾。
- 采集 / 回放规格若与对端协商结果不一致（如 stereo vs mono），当前不做重采样或转声道，直接写帧可能失真。


### 13.ai 外设能力入口 / 会话 ID 路由 / 物理麦端点 / 相机枚举骨架（#307 #308 #309 #310）

**背景**：M-B 音频双向骨架贯通后，按“全部落地”并行推进四个子项；纯 Dart / Node 可独立闭环项先行收口，原生侧只落可编译骨架，真机行为留待双端联调。

**本轮落地**：
- **T1 开放音频外设入口（#307，commit `2117194`）**：双端 `apps/*/lib/main.dart` 的 `peripheralRoles` 原为空清单（五张卡片全灰）；改为仅声明骨架已接通真实代码路径的 `microphone` + `speaker`。`camera` / `radio` / `extendedScreen` 仍不声明，保持禁用，不承诺未落地能力。
- **T2 媒体会话 ID 路由骨架（#308，commit `42d5bee`、`d559f55`）**：出站 `peripheralStart` 信令携带 `sessionId`；停止 / 拒绝 `peripheralStop` 对称携带 `sessionId`；入站会话解析对端 `sessionId` 并绑定到 `PeripheralStreamController`（旧对端缺省时本地生成，兼容）。当前单会话通道仍按 `peerId:role` 匹配，`sessionId` 为后续同一媒体连接上多路会话按会话路由预留；二进制媒体信封布局未改。补单测断言会话 ID 出站透传与入站绑定往返。
- **T3 Windows 物理麦 eCapture 端点（#309，commit `2117194`）**：`StartAudioCapture` 签名加 `const std::string& source`；`source=="mic"` 走 `eCapture` 物理麦克风（Initialize 不带 LOOPBACK 标志），其余缺省走 `eRender` loopback 系统回放声；分发分支从 `call.arguments()` 解析 `source`。Dart 侧 `_nativeStartSource` 已对 microphone 角色透传 `source:"mic"`（Windows eCapture 分支触达；Android 固定 MIC，忽略该参数）；物理麦与系统声是否在协议层拆成两个独立角色仍待决策。
- **T4 Android 摄像头枚举骨架（#310，commit `7733e6b`）**：`startCameraCapture` 权限校验后经 `CameraManager` 枚举后置 / 前置摄像头数量并写入回执，供真机诊断；本轮不打开 `CameraDevice`、不建 `ImageReader` / `CaptureSession`，不占用摄像头。`openCamera` + `YUV_420_888` 帧循环 + 编码上行留 M-C 真机阶段。

**验证基线**：五包 analyze 0 issue；ds_protocol 72、ds_sensor 10、ds_control 117、ds_ui 30、ds_app 170 全绿；relay 24 pass / 0 fail；format 0 changed。CI analyze / build-android / build-desktop 三流水线 success（`2117194`、`42d5bee`、`7733e6b`、`d559f55` 均回读确认；`d559f55` 首轮 build-android 遇 Maven Central 429 限流，rerun 后转绿，非代码错误）。

**边界 / 待办**：
- T2 多路并发会话的媒体信封会话标识、按会话分派尚未做；第二并发会话绑 37023 仍会 Address already in use，阻塞协议 / 连接重构。
- T3 Dart 侧已透传采集端点 `source:"mic"`（触达 Windows eCapture）；物理麦与系统声是否在协议层拆成两个独立角色待决策。
- T4 相机帧采集 / 编码 / 渲染属 M-C 真机阶段；云端不可验 ImageFormat、尺寸选择与 YUV 编码。
- 五角色中 `radio`（FM 无通用 Android API）、`extendedScreen`（MediaProjection 授权 + VirtualDisplay）仍为占位，语义待拍板。

### 14. 桌面采集器接线对齐 + 原生回放停止对称 + 侧车 TODO 按官方流程结构化（#316，commit `1fd9078`）

**背景**：按“联网查参考实现补全侧车骨架”，先盘点两端车已落地方法与 Dart 通道契约；云端可编译可验证部分落地，原生未接通管线保持诚实 `unsupported`，不伪造成功回执。

**本轮落地**：
- **桌面采集器对齐 Android（#316）**：`DesktopSensorCollector` 原先 `collectClipboard` 直接返回 null、`collectBluetooth` 返回空列表、遥测只映射内存两项；cpp 侧车其实已实现 `getClipboard`（CF_UNICODETEXT 文本）与 `getBluetooth`（枚举未接入回空列表），遥测也已回传 `cpu.usage` / `storage.total` / `storage.used` / `battery.level`。补齐 Dart 侧接线：剪贴板 / 蓝牙走对应 MethodChannel 并按条目解析，遥测补 CPU / 存储 / 电量指标映射；通道改为构造可选注入，便于单测。补 5 条采集器单测（遥测映射、剪贴板文本条目、空剪贴板、蓝牙解析与空地址过滤、通道未注册空态兜底）。
- **Windows 回放停止分支对称（#316）**：Dart sink 扬声器停止调 `stopSpeakerPlayback`，Kotlin 侧已实现；cpp 侧原先只在析构释放 WASAPI 回放客户端，缺该方法分支。补 `stopSpeakerPlayback` 分支复用既有 `ReleaseAudioRenderer()`（加锁、空指针安全、重复调用安全，下一会话惰性重建），消除双端方法名不对称。
- **原生 TODO 按官方 API 流程结构化（#316）**：联网核对 Android Camera2 / MediaProjection、Windows Desktop Duplication / Media Foundation 官方流程，把两端车原先一行 TODO 扩成带对象生命周期与释放顺序的落地清单（HandlerThread / ImageReader / CaptureSession / setRepeatingRequest；授权令牌 / VirtualDisplay / 回调释放；D3D11 → DuplicateOutput → AcquireNextFrame → ReleaseFrame；MF 拓扑 / sample grabber）。注释改动不引入新 include 或链接依赖。

**验证基线**：五包 analyze 0 issue；ds_protocol 74、ds_sensor 10、ds_control 123、ds_ui 30、ds_app 170 全绿；relay 24 pass / 0 fail；desktop 测试 6（既有 widget 1 + 采集器 5）；format 0 changed。

**边界 / 待办**：
- 桌面蓝牙枚举仍阻塞在 WinRT / WMI 未接入（`getBluetooth` 回空列表）；桌面通知 / 媒体会话原生侧车尚未实现，采集器保持空态。
- 摄像头 / 屏幕采集 / 视频解码渲染仍属 M-C 真机阶段；云端 Linux 不可复现 Camera2、MediaProjection、Desktop Duplication、MF 管线，未接通前一律回 `unsupported`。
- 进程启停 / 会话控制（锁屏 / 注销 / 睡眠 / 重启 / 唤醒）属 `dangerousCommands`，真机验收前不进入落地目录；云端不写入未授权高危动作。

### 15. 第五轮云端健壮性扫描 · 列表型入站解析逐条兜底（#317，commit `2b599f2`）

**背景**：继续从纯 Dart / Node / 协议可独立闭环路径做健壮性收口；先全量复核协议模型 `fromJson`、控制通道、音视频二进制编解码、持久化、relay 服务端与桌面 cpp 亮度兜底链路的脏输入守卫。

**本轮落地**：
- **列表型入站 handler 逐条 try 兜底（#317）**：`_handleProcesses` / `_handleBluetooth` / `_handleDisplays` 原先 `.map((e) => Model.fromJson(e.cast<String, dynamic>()))` 批量解析，单条脏条目若在未来模型字段变化时抛类型异常，会导致整批列表被丢弃。对齐既有单条 handler（剪贴板 / 通知 / 媒体 / 摘要）的 try 口径，改为逐条解析、异常条目跳过、合法条目正常入库；非 Map 元素仍由 `whereType<Map>()` 前置过滤。补 1 条回归测试：进程 / 蓝牙 / 显示器三类消息混入字符串、数字与不完整 Map 脏元素时不抛异常，合法条目正确入库。

**扫描结论（未发现新的可复现硬伤）**：
- 协议模型：`peer_session` / `capability` / `device_info` / `peripheral_stream` / `packet` / `mesh_message` / `system_summary` / `file_entry` / `file_transfer` / `media_state` / `display_info` 等数值与对象字段均先 `is num` / `is Map` / `is List` 守卫再取值，枚举经 `decodeEnum` 回落默认，未见未守卫裸转。
- 二进制编解码：音频 / 视频帧解码器对魔数、版本、载荷上限、半包等待、编码索引越界回落均有守卫；`BinaryStreamChannel` 订阅 / controller 关闭有 `isClosed` 守卫与 onError 转发；文本帧解码器有长度上限与 `FormatException` 归一化。
- 服务端与持久化：relay 有请求体体积上限、收件箱上限、鉴权、限流、容量上限与主 try/catch；`settings_store` 读写整体 try/catch 回落默认；`PlainSecretStore` 读写清异常收敛为空值 / 静默成功。

**验证基线**：五包 analyze 0 issue；ds_protocol 74、ds_sensor 10、ds_control 123、ds_ui 30、ds_app 171 全绿；relay 24 pass / 0 fail；desktop 测试 6；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `2b599f2` 均 success。

**边界 / 待办**：
- 本轮改动仅为防御性一致性加固；现有模型自身守卫齐全，当前脏输入不会触发解析异常，catch 分支面向未来字段演进兜底。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 16. 第六轮云端收口：权限兜底收紧 + relay info 收敛 + 阻塞项联网调研参考（#318，commit `b8663bd`）

**背景**：继续把纯 Dart / Node / 协议可独立闭环项落地；对必须原生 / 真机的阻塞项，联网核对官方文档与成熟开源项目，沉淀结构化参考与落地路线（见 [22 · 阻塞项联网调研参考](22-blocked-references.md)）。

**本轮落地**：
- **权限兜底收紧（#318）**：`PermissionSet.canRun` 原先对未登记权限映射的命令回落 `viewTelemetry` 基础权限，存在漏配映射被穿透授权的风险；改为映射缺失即拒绝（返回 false），不回落基础权限。`validatePlatformCatalog()` 校验范围从「落地目录内命令有权限映射」扩展为「全枚举命令均有权限映射」，新增命令漏配在静态校验阶段即暴露。补默认基础档不放行任何控制命令、未登记映射命令拒绝放行两条回归用例。
- **relay info 标量收敛（#318）**：`normalizeInfo` 原先仅校验为普通对象即整体透传，嵌套对象 / 数组 / 超长串会随 `/peers` 在设备间分发；改为逐字段只保留字符串 / 数字 / 布尔标量，对象 / 数组丢弃，字符串截断到 `MAX_INFO_VALUE_LENGTH`（128）。补嵌套字段丢弃与超长截断用例。
- **阻塞项联网调研沉淀（#318）**：核对 Android MediaProjection / Camera2、Microsoft DXGI Desktop Duplication / Windows.Graphics.Capture、scrcpy 工程文档、pub.dev 加密包元数据，整理为 docs/22：M-B 音频源选型与抖动缓冲 / 重采样；M-C 三端采集对象生命周期与释放顺序、解码渲染路径；M-D 编解码路线与 E2EE 选型（主选 `cryptography`、兜底 `pointycastle`，密钥托管 Keystore / DPAPI，禁止手写弱加密）。

**验证基线**：五包 analyze 0 issue；ds_protocol 76、ds_sensor 10、ds_control 123、ds_ui 30、ds_app 171 全绿；relay 25 pass / 0 fail；desktop 测试 6；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `b8663bd` 均 success。

**边界 / 待办**：
- 本轮权限与 relay 加固为防御性收口；现状 31 条命令均已映射、info 标量化不影响既有合法字段。
- docs/22 只沉淀 API 路径、生命周期与选型结论，原生采集 / 编码 / 加密实现仍须在真机或原生编译环境落地；云端不可复现项保持 `unsupported`。

### 17. 第七轮云端收口：时间戳可信度 + 缓冲容量下界 + 消息载荷上限（#319，commit `4c7c707`）

**背景**：继续从纯 Dart / Node / 协议可独立闭环路径做健壮性收口；本轮聚焦两类输入侧隐患——对端包内可被伪造的时间戳（未来心跳导致永不超时），以及容量 / 载荷缺少下界或独立上限导致的内存膨胀面。

**本轮落地**：
- **心跳时间戳可信度（#319）**：`LanDiscovery.isFresh` 与 `relayPeerIsOnline` 原先只做 `now - lastSeen <= TTL` 判定，对端条目被伪造巨大（未来）时间戳时差值为负恒为真，可让不可信对端永不超时；改为拒绝负时间戳与未来时间戳，仅在 `0 <= lastSeen <= now` 内按 TTL 判新鲜。补 LAN 与中继两处回归用例：负时间戳、未来心跳均判过期。
- **缓冲容量下界归一（#319）**：`TelemetryHistoryBuffer` 与 `PerformanceMonitor` 构造原先未校验容量下界，传 0 / 负值会使环形 / 淘汰缓冲语义异常；统一归一为 `capacity < 1 ? 1 : capacity`，保证只保留最新样本。补两处「容量传 0 / 负归一为 1、只留最新点」回归用例。
- **中继单条消息载荷上限（#319）**：relay 此前仅有请求体上限与收件箱条数上限，单条消息 payload 无独立体积约束，大载荷可随收件箱累积抬高内存峰值；新增 `MAX_MESSAGE_PAYLOAD_BYTES`（64 KiB），投递前序列化校验，超限返回 413 且不入收件箱。纯函数 `payloadByteSize` 导出供单测；循环引用 / 不可序列化内容按超限处理。补超限拒绝投递、收件箱为空的回归用例。

**扫描结论（未发现新的可复现硬伤）**：
- 协议 / 权限 / 目录：31 条命令与 `commandPermission` 映射一一对应；`validatePlatformCatalog()` 全枚举覆盖检查；`canRun` 漏配映射拒绝放行。
- 二进制编解码：音视频帧解码器魔数、版本、载荷上限、半包等待、编码索引越界回落守卫齐全；文本帧解码器有长度上限与 `FormatException` 归一化。
- 应用仓库 / 持久化：入站分发 payload 非 Map 兜底空对象、未知 kind 走 default 审计；命令经 dispatcher 统一权限 / 参数 / 执行 / 审计，native 回执归一化；`settings_store` / `secret_store` 读写异常整体收敛为空值 / 默认配置。

**验证基线**：五包 analyze 0 issue；ds_protocol 76、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 172 全绿；relay 26 pass / 0 fail；desktop 测试 6；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `4c7c707` 均 success。

**边界 / 待办**：
- 本轮改动均为防御性一致性加固，不改变既有合法消息的处理口径；时间戳可信判定仅作用于发现 / 中继在线状态，真机会话心跳仍待 M-A 闭环验证。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 18. 第八轮云端收口：媒体通道旧套接字回收 + 错误上报聚合兜底（#320，commit `4851f13`）

**背景**：继续复核前几轮未逐行展开的通道层（P2P TCP 链路、媒体 TCP 通道、二进制流通道、中继 / 直连通道、外设会话控制器）与 ds_app 各子域存储，聚焦资源回收与链路自身的兜底健壮性。

**本轮落地**：
- **媒体通道旧套接字回收（#320）**：`MediaTcpChannel._attachSocket` 在新连接到达替换旧 socket 时，旧套接字未关闭，服务端模式下重复接入会留下悬垂 TCP 连接；对齐 `P2pTcpLink` 的旧连接关闭口径，新套接字与旧对象不同时先 `close()` 旧套接字再替换。
- **错误上报聚合逐通道兜底（#320）**：`CompositeErrorReporter.report` 原先顺序遍历已注册通道，单个通道抛错会中断后续通道写入；错误上报链路自身必须可兜底，改为逐通道 try/catch 收敛，一条坏通道不连累其余通道。补「抛错通道之后的捕获通道仍收到记录」回归用例。

**扫描结论（未发现新的可复现硬伤）**：
- 通道层：连接状态机合法转移校验；P2P TCP 链路 dispose 守卫、退避重连、旧连接替换；二进制流通道 attachInbound 取消旧订阅、`isClosed` 检查；中继 / 直连通道在途命令释放时完成失败回执、回执超时归一；外设会话控制器终态锁定、非法转移忽略。
- 应用子域：告警 / 审计 / 收件 / 设备状态 / 遥测 / 文件传输存储均为只读视图、容量裁剪与按对端清理；持久化与敏感标识读写异常整体收敛为空值 / 默认配置。

**验证基线**：五包 analyze 0 issue；ds_protocol 76、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 173 全绿；relay 26 pass / 0 fail；desktop 测试 6；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `4851f13` 均 success。

**边界 / 待办**：
- 本轮改动为资源回收与链路兜底加固，不改变消息语义；媒体通道多角色并发复用同一监听套接字的多路分派仍随原生采集阶段补齐。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。



### 19. 阻塞项联网调研扩充：官方 API 口径 + 开源项目对照（#321，文档回填，代码基线不变）

**背景**：用户要求对尚未完成的阻塞项扩大检索面，核对官方接口文档与成熟开源项目的公开实现信息，把可回溯的落地路线沉淀进 `docs/22`；本轮为纯文档调研回填，不改 Dart/Node/C++/Kotlin 代码，测试基线不变。

**本轮沉淀（docs/22 增量）**：
- **Windows WASAPI 系统声回环（2.4）**：`GetDefaultAudioEndpoint` 取 `eRender` 渲染端点，`Initialize` 带 `AUDCLNT_STREAMFLAGS_LOOPBACK`，`GetService` 取 `IAudioCaptureClient`；环回仅支持共享模式、独占模式不可用；Win10 1703+ 事件驱动；物理麦走 `eCapture`，系统声与物理麦是两条独立端点流。
- **Android 音频并发（2.5）**：Android 10 优先级抢占，新采集方可能让旧方收静音；Android 11 `setPrivacySensitive` 控制并发采集；采集循环需对静音/空样本判空降级。
- **MediaProjection 令牌约束（3.2）**：一次授权令牌仅用于一次 `getMediaProjection()`，同一 projection 实例仅可 `createVirtualDisplay()` 一次；Android 14+ 重复使用抛 `SecurityException`；每次重采必须重新走授权弹窗。
- **加密库复核（4.3）**：`cryptography` 跨六平台、原生后端回落纯 Dart；提供 AesGcm / ChaCha20-Poly1305 / X25519 / Ed25519；`SecretBox` 三段式（nonce + cipherText + mac）；`cryptography_flutter` 在 Apple/Android 提速。
- **开源对照扩充（5）**：RustDesk（hbbs 会合 + hbbr 中继、优先 P2P、NaCl/ChaCha20+RSA、多编码）；Moonlight/Sunshine（主机编码客户端硬解、Opus、10 点触摸、指针捕获/直控）；scrcpy 输入注入链路与 `INJECT_EVENTS`/UHID/AOA 权限约束（5.1）。
- **传输选型（5.2）**：现状媒体走独立 TCP 37023；记录 TCP 队头阻塞取舍，未来低延迟路径（UDP/RTP 或 WebRTC + STUN/ICE/DTLS/SRTP）须真机测到 UDP 可达性与 NAT 类型后再评估，不在云端落地。
- **来源清单（7）**：本轮核对过的官方文档与开源仓库 URL 集中列出；B站/抖音二次解读未作选型依据。

**验证基线**：五包 analyze 0 issue；ds_protocol 76、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 173 全绿；relay 26 pass / 0 fail；desktop 测试 6；format 0 changed（本轮无代码改动，基线复核）。CI analyze / build-android / build-desktop 三流水线对 `8f0dbb6` 均 success。

**边界 / 待办**：
- 文档只沉淀 API 路径、生命周期与选型结论；原生采集 / 编码 / 加密实现仍须在真机或原生编译环境落地，云端不可复现项保持 `unsupported`。
- 未决决策项（物理麦/系统声是否拆独立角色、收音机语义、通知/剪贴板增量上行、配对默认档位、默认中继地址、防火墙规则打包、剪贴板自动写入）维持台账待拍板状态，未擅自改默认值。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控）。

### 20. 第九轮云端收口：数值有限值守卫归一 + 直连端口范围校验（#322，commit `5eae5ba`）

**背景**：继续从纯 Dart / Node / 协议可独立闭环路径做健壮性收口；本轮聚焦入站脏数值（NaN / Infinity）与网络端口入参两类边界，与前几轮帧缓冲、时间戳、容量下界的有限值守卫口径对齐。

**本轮落地**：
- **协议数值读取有限值守卫（#322）**：`enum_decode.dart` 的 `asNumOr` 原先仅判 `value is num`，NaN / Infinity 会被当作合法数值透传到遥测、时间戳、尺寸等字段；改为 `value is num && value.isFinite`，非有限数回落 fallback。补 `enum_decode_test.dart`：合法有限数返回原值、null/字符串/布尔/列表回落、NaN/±Infinity 回落；并覆盖 `decodeEnum` 未知/空名称回落。
- **中继 info 数值有限值守卫（#322）**：relay `normalizeInfo` 原先 `typeof value === 'number' || typeof value === 'boolean'` 原样保留，NaN / Infinity 脏数值会留在 peers 内存；number 分支加 `Number.isFinite` 守卫（布尔分支单独保留），非有限数丢弃；`normalizeInfo` 导出供单测。补用例：布尔/有限数保留，NaN/±Infinity 与嵌套对象/数组/null 丢弃。
- **直连端口范围校验（#322）**：`MeshRepository.splitHostPort` 原先 `int.tryParse` 通过即放行，0 / 65536 / 负端口等非法值会透传到 `Socket.connect` / `ServerSocket.bind`；限定端口 1–65535，越界返回 null；解析抽为公开静态纯函数便于单测隔离（不触网）。补 `host:port` 解析用例：合法地址放行，端口 0 / 65536 / -1 / 非数字 / 缺冒号 / 空输入一律拒绝。

**扫描结论（未发现新的可复现硬伤）**：
- 命令参数校验：音量/亮度/饱和度 0–100、指针位移 finiteNum、按键/方向枚举、剪贴板非空、快捷键结构、定时动作正延时均已守卫；代码内无裸 `int.parse` / `double.parse` 未 tryParse 的异常路径。
- 协议/权限/目录、二进制编解码、入站分发、命令调度、各子域存储沿用上几轮收口结论，本轮复核无回退。

**验证基线**：五包 analyze 0 issue；ds_protocol 80、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 174 全绿；relay 27 pass / 0 fail；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `5eae5ba` 均 success。

**边界 / 待办**：
- 本轮改动为入参边界归一与校验收紧，不改变既有合法消息的处理口径；直连解析当前按 IPv4 `host:port` 处理，IPv6 字面量地址解析属后续增强。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 21. 第十轮云端收口：快捷动作逐条解码收敛 + relay kind 字符串归一（#323，commit `087abc0`）

**背景**：继续从纯 Dart / Node / 协议可独立闭环路径做健壮性收口；本轮聚焦持久化列表解码的单条容错，以及中继信封类型字段的脏类型归一。

**本轮落地**：
- **快捷动作逐条解码收敛（#323）**：`SettingsStore.loadQuickActions` 原先用 `.map(QuickAction.fromJson)` 一次性映射，单条脏条目若在解码期抛错会中断整个映射、连累其余合法动作；改为逐条 try/catch 循环，坏条目跳过、好条目保留，缺 id / 缺 label 的条目过滤。补用例：混合合法、缺 id、缺 label 三条时仅保留合法动作。
- **relay kind 字符串归一（#323）**：`/signal`、`/relay` 投递时 `kind` 若为对象 / 数字 / 空串 / 空白，原先原样塞进消息信封；归一为「非空字符串沿用，否则按路径回落默认 `signal` / `relay`」。补用例：`{}`、`5`、`''`、`'   '`、`null` 五类脏 kind 全部回落 `signal`，合法 `telemetry` 保持原值。

**扫描结论（未发现新的可复现硬伤）**：
- 持久化：`AppSettings.fromJson` 布尔回落、字符串过滤、List whereType 守卫完备；`PlainSecretStore` 读写异常收敛为空值 / 静默成功；审计 / 收件 / 遥测为内存态，容量裁剪与只读视图沿用上几轮结论。
- 协议信封：`Packet.fromJson` 枚举回落、数值有限值守卫、payload Map 兜底完备；代码内无裸数值解析路径。

**验证基线**：五包 analyze 0 issue；ds_protocol 80、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 175 全绿；relay 27 pass / 0 fail；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `087abc0` 均 success。

**边界 / 待办**：
- 本轮改动为解码容错与类型归一，不改变既有合法消息的处理口径；审计 / 收件 / 遥测的持久化落盘属后续阶段，当前为内存态。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 22. 第十一轮云端收口：配对锁定守卫构造参数下界归一（#324，commit `93f6d18`）

**背景**：继续从纯 Dart / 协议可独立闭环路径做健壮性收口；本轮聚焦本地防御性参数的下界归一，与前几轮缓冲容量、定时延时的口径一致。

**本轮落地**：
- **PairingGuard 下界归一（#324）**：`PairingGuard` 构造原先未校验 `maxAttempts` / `lockout` 下界——`maxAttempts` 传 0/负时首次失败即误锁定，`lockout` 传负时长会让锁定截止时间落在过去、立即过期；构造 initializer 归一：`maxAttempts < 1` 归 1，`lockout` 负值归 `Duration.zero`。补用例：`maxAttempts` 取 0 / -3 首次失败即锁定；负 `lockout` 归一为零时长，锁定后立即过期、剩余时长为 null。

**扫描结论（未发现新的可复现硬伤）**：
- 配对模型：`PairingRequest.fromJson` 枚举回落、字符串/数值守卫完备；`PairingCode` 正则 6 位数字 + trim；`DeviceCapability.fromJson` 列表 whereType、枚举 decodeEnumOrNull 过滤、Map 规格兜底完备。
- 协议信封 / 帧编解码 / 中继入站校验 / 各子域存储沿用上几轮收口结论，本轮复核无回退。

**验证基线**：五包 analyze 0 issue；ds_protocol 82、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 175 全绿；relay 28 pass / 0 fail；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `93f6d18` 均 success。

**边界 / 待办**：
- 本轮改动为本地防御参数归一，不改变配对协议语义；`PairingGuard` 为会话内内存态，不持久化，重启计数清空。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 23. 第十二轮云端收口：协议模型时间戳 / 字节量 / 百分比非负与有限值守卫（#325，commit `fa03106`）

**背景**：继续从纯 Dart / 协议可独立闭环路径做健壮性收口；本轮补齐前几轮有限值守卫未覆盖的「非负」约束与可空数值字段的有限/非负归一，避免脏时间戳、负字节量、越界百分比进入视图与计算。

**本轮落地**：
- **守卫工具集扩充（#325）**：`enum_decode.dart` 新增 `asNonNegativeInt` / `asNullableNonNegativeInt` / `asNonNegativeDouble` / `asNullableFiniteDouble` / `asPercent` / `asNullablePercent`——合法有限非负取值，负值 / NaN / Infinity / 类型不符按字段语义回落默认值或 null；百分比钳到 0–100。
- **协议模型接入守卫（#325）**：必填时间戳（剪贴板 / 通知 / 历史 / 告警 / 审计 / 遥测 / 信封 / 配对请求）负时间戳回落 0；可空时间戳 / 播放位置 / 时长 / 心跳 / 修改时间非法回落 null；文件传输字节量非负、进度钳到 0–1；文件大小、PID、活跃连接数、采样率 / 声道 / 位宽 / 分辨率 / 帧率 / 码率等规格字段先取有限值再 clamp；蓝牙电量、CPU 占用钳到 0–100；进程内存非负；系统摘要开机时长非负；告警冷却时长非负。`ds_control` 的中继心跳与会话心跳两处可空时间戳同步接入非负守卫。
- **relay 部署变量归一（#325）**：`envInt` 统一解析 PORT / 在线上限 / 限流窗口等部署整数——缺省回落默认，非有限（NaN / Infinity）、低于下限 / 高于上限回落默认，避免脏环境变量让容量、限流、端口上限失效；补缺省 / 非法 / 越界 / 合法四分支单测。
- **回归用例（#325）**：守卫函数各分支（合法 / 负 / NaN / Infinity / null / 类型不符 / 钳制）；模型层脏数据——负字节进度钳制、负文件大小与时间戳回落 null、负播放位置 / 时长为 null、电量与 CPU 越界钳制、负活跃连接数回落 null、负信封 / 配对 / 冷却时间戳回落。

**扫描结论（未发现新的可复现硬伤）**：
- 协议信封 / 帧编解码 / 权限映射 / 目录校验 / 二进制编解码 / 入站分发 / 命令调度 / 各子域存储沿用上几轮收口结论；代码内已无裸 `is num` 跳过有限值守卫的解码路径（工具函数自身除外）。
- 中继入站校验、响应体归一、限流 / 容量沿用上几轮结论，本轮复核无回退。

**验证基线**：五包 analyze 0 issue；ds_protocol 96、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 175 全绿；relay 29 pass / 0 fail；format 0 changed。CI analyze / build-android / build-desktop 三流水线对 `fa03106`、`13a14f6`、`1fe3d3f` 均 success。

**边界 / 待办**：
- 本轮改动为解码边界归一，不改变既有合法消息的处理口径；时间戳以 Unix 毫秒非负为语义，不做未来时间戳拦截（沿用心跳可信度既有口径）。
- 剩余缺口全部为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM 根因；M-B AudioRecord/AudioTrack + WASAPI 真机音质 / 抖动缓冲 / 重采样；M-C Camera2/MediaProjection/Desktop Duplication 采集解码渲染；M-D 真实编解码 / 自适应续流 + E2EE 与加密存储；M-E Windows 能力 / 真机读数 / 监控），云端 Linux 不可复现，未接通管线一律回 `unsupported`，不伪造成功回执。

### 24. M-C 视频 / 副屏真机复测清单成册（#326，commit `2b6b840`）

**背景**：补齐与 M-A（docs/20）、M-B（docs/21）同口径的真机勾选表，使 M-C 采集 / 解码渲染 / 副屏触摸回传在真机上机时有可执行的判定口径与留证清单。

**本轮落地（纯文档，无代码改动）**：
- **新增 `docs/23-m-c-video-real-device-checklist.md`**：按现状边界 → 上机准备 → 视频通道建立 → Android 摄像头（Camera2）→ Android 屏幕/副屏（MediaProjection）→ Windows 桌面采集（Desktop Duplication）→ 双端解码渲染与触摸回传 → 资源释放 → 已知缺口留证 → 回填口径组织；每条标注预期现象、失败回传、台账编号与释放顺序 / 令牌约束等边界。
- **交叉引用补齐**：台账 §4 C 组顶部接入 docs/23 与 docs/22 第 3 节；兼容矩阵 §6 补三份真机清单指引；docs/22 顶部清单引用补 docs/23。
- **口径核对**：清单引用的角色（`extendedScreen`）、规格字段（`VideoStreamSpec` width/height/fps/encoding/bitrateKbps）、裸帧基线（`rawYuv`）与 `platform_capability.dart` / `peripheral_stream.dart` 现状一致；视频采集命令未入落地目录，清单按占位 `unsupported` 口径描述。

**验证基线**：代码侧无改动；relay 29 pass / 0 fail；五包 analyze 沿用上轮基线（ds_protocol 96、ds_sensor 11、ds_control 125、ds_ui 30、ds_app 175）。文档相对链接目标均存在，无断链。

**边界 / 待办**：
- 本清单只沉淀真机验收口径，不写入不可运行的原生采集 / 解码实现；M-C 各子项仍属原生阻塞，待真机环境按表核销。
- M-D（编解码 / E2EE）与 M-E（工程收尾）的真机联调项与 B/C 清单重叠，未单独成册；后续如需可按同口径补 D 组安全 / 编解码验收表。

### 25. 命令参数与发现地址补范围上限守卫（#327，commit `872ec53`）

**背景**：前几轮协议模型补齐了有限 / 非负 / 百分比守卫，但**入站命令参数**与**局域网发现包**仍只判有限或类型，未给物理合理上限；量级荒谬的有限值（如 1e200 位移、99999 端口、24h 以上延时、超大 PID）会透传到原生注入 / 建链层。

**本轮落地（纯 Dart / Node 校验层，云端可闭环）**：
- **调度器参数上限**（`command_dispatcher.dart`）：
  - 指针 / 滚轮 / 拖拽 `dx`/`dy`：有限且绝对值 ≤ `pointerDeltaLimit`（100000 像素），拒绝有限但量级荒谬的位移；
  - `scheduleAction` 延时：`>0` 且 ≤ `maxScheduleDelayMs`（24 小时），不排超长定时器；
  - `processTerminate` PID：`>0` 且 ≤ `maxPid`（4194304，对齐 Linux `pid_max` 常见上限）；包名 / 应用名兜底口径不变。
- **局域网发现包归一**（`lan_discovery.dart`）：`tcpPort` 限 1–65535，越界 / 非有限回落默认直连端口；`ts` 接 `asNonNegativeInt`，负时间戳回落当前时间，不进入负 `lastHeartbeatAt`。
- **relay 部署整数上限**（`index.js`）：`RELAY_MAX_PEERS` 上限 1024、`RELAY_RATE_LIMIT` 上限 1_000_000、`RELAY_RATE_WINDOW_MS` 上限 3_600_000（1h）；缺省 / 非有限 / 越界仍回落 fallback。
- **测试**：调度器补 3 例（超 24h 延时、PID 超上限、位移超上限）；发现包补 2 例（脏端口回落默认、负时间戳回落当前）。

**验证基线**：ds_protocol 96、ds_sensor 11、ds_control 130（+5）、ds_ui 30、ds_app 175 全绿；relay 29 pass / 0 fail；五包 analyze 0 issue；format 0 changed。CI analyze / build-android / build-desktop 对 `872ec53` 均 success。

**边界 / 待办**：
- 本轮只收紧入站校验与发现地址归一，不改变合法参数的处理口径；上限取值覆盖真实手势 / 定时 / PID 场景，未对二进制媒体流帧时间戳做整帧丢弃（端到端自绘侧车，发送端不产负时间戳）。
- 剩余缺口仍为原生 / 真机阻塞项（M-A 控制链路真机闭环 + UDP EPERM；M-B AudioRecord/AudioTrack + WASAPI；M-C Camera2/MediaProjection/Desktop Duplication；M-D 编解码 / E2EE；M-E 工程收尾），云端 Linux 不可替代，未接通管线一律回 `unsupported`。

### 26. relay 消息 kind 标签限长截断（#328，commit `5407b8e`）

**背景**：中继收件箱按 `kind` 分类标签在在线设备间重复分发；此前 `kind` 仅判非空字符串，未限长，超长标签会随收件箱膨胀并在分发时重复占用带宽。

**本轮落地（纯 Node 中继层，云端可闭环）**：
- 新增 `MAX_KIND_LENGTH = 32`：入站 `kind` 非字符串或空白回落默认（`/relay` → `relay`，`/signal` → `signal`）；合法字符串超长按前 32 字符截断，不带超长串进收件箱。
- 复核其余入站面：`deviceId/from/to` 走 `validId`（非空 + 128 长度）；`payload` 走 64 KiB 上限；`info` 标量归一 + 128 截断；命令权限映射 31 条对 31 枚举；平台目录 `validatePlatformCatalog()` 覆盖全枚举；未知入站 kind 在应用层记审计不崩溃；回执 `errorCode` 为字符串常量类，口径一致。
- **测试**：补 1 例超长 kind 截断断言（64 字符 → 前 32 字符）；导出 `MAX_KIND_LENGTH` 供单测。

**验证基线**：ds_protocol 96、ds_sensor 11、ds_control 130、ds_ui 30、ds_app 175 全绿；relay 30 pass / 0 fail（+1）；五包 analyze 0 issue；format 0 changed。CI analyze / build-android / build-desktop 对 `5407b8e` 均 success。

**边界 / 待办**：
- 本轮只收紧中继标签长度，不改变合法 kind 的分类口径；截断只作用于中继层标签，不截断业务 `payload`（payload 大小仍由 64 KiB 上限兜底）。
- 剩余缺口仍为原生 / 真机阻塞项，云端 Linux 不可替代；未接通管线一律回 `unsupported`，不伪造成功回执。

### 27. 音量 / 亮度双向状态对齐（周期遥测回读回填滑块）

**背景**：此前 `SystemControlPanel` 音量 / 亮度滑块写死 50 占位，未接对端实时档位；目标为双端软件打开即显示对端当前音量 / 亮度，之后无论手机调、电脑本地调，另一端都经同一遥测通道同步更新。

**本轮落地（云端 Dart + 双端原生骨架）**：
- 协议 / 注册表：`ds_sensor` 新增 `audio.volume`（0-100，`%`，新分类 `audio`）；`display.brightness` 复用既有键；`page_common` 图标 / 强调色补音量（`volume_up`）/ 亮度（`brightness_medium`）分支。
- 仓库取值：`TelemetryStore.metricValueOf(peerId, key)` 按键取最近一次读数（未上报该键返回 null）；`MeshRepository.metricValueOf` 门面转发。
- UI：`SystemControlPanel` 接收外部 `volume` / `brightness`（0-100），`didUpdateWidget` 在非拖动状态同步最新读数；拖动期间（onChanged 置拖动态）不被外部帧打断，松手才下发；概览页从 `metricValueOf` 取 `audio.volume` / `display.brightness` 传入面板。
- 原生回读：Android `telemetry()` 回读媒体音量（`STREAM_MUSIC` 档位 / 最大档位归一化）与屏幕亮度（`Settings.System` 0-255 归一化）；Windows `ReadTelemetry()` 回读主音量（`GetMasterVolumeLevelScalar` ×100）与当前亮度（`WmiMonitorBrightnessInstances.CurrentBrightness`，`WmiPropInt` 补 `VT_UI1` 分支）；读不到的键不上报，不估算填充。
- 测试：补 store 取值命中 / 未命中 1 例；面板初始值绑定、外部刷新同步、拖动中不被打断、空态占位 4 例。

**验证基线**：ds_protocol 160、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 265 全绿；relay 42 pass / 0 fail；五包 analyze 0 issue。

**边界 / 待真机**：
- 同步粒度为现有 5s 周期遥测轮询；命令下发成功后对端要等下一轮采集才刷新，事件级即时推送属未落地项。
- Windows 外接显示器若不暴露 WMI 亮度接口，亮度读数不上报（不伪造）；Android 亮度读系统全局值，应用内临时窗口亮度与系统全局的差异待真机核对。
- 静音态、媒体播放位置等其余被控状态的双向对齐未纳入本轮。

### 28. 硬件传感器维度补齐（温度 / 风扇 / 电压 / 电流 / 功耗）

**背景**：对照 AIDA64 / 图吧工具箱截图，概览指标此前只覆盖电量、内存、CPU 占用、存储、音量、亮度；温度、风扇转速、电压、电流、功耗等维度在注册表已预留键但双端原生未回读。本轮把标准系统 API 可读的维度接入遥测，读不到的键诚实不上报，不估算填充。

**本轮落地（云端 Dart + 双端原生骨架）**：
- Windows C++ 侧车：新增 `ThermalZoneTemperatures()`（WMI `root/wmi` `MSAcpi_ThermalZoneTemperature.CurrentTemperature`，0.1 K 转 °C；备选 `Win32_PerfFormattedData_Counters_ThermalZoneInformation.HighPrecisionTemperature`）与 `FanSpeeds()`（`root/cimv2` `Win32_Fan.CurrentRPM`，缺失回退 `DesiredSpeed`）；`ReadTelemetry()` 注入 `cpu.temperature` / `fan.speed`。`WmiPropInt` 补 `VT_I2/VT_UI2/VT_UI4/VT_I8` 类型分支，修正 `VT_UI4` 误用 `lVal` 读取的截断风险。
- Android Kotlin 侧车：`telemetry()` 回读电池电压（`EXTRA_VOLTAGE` mV→V）、瞬时电流（`BATTERY_PROPERTY_CURRENT_NOW` µA→A，取绝对值）、瞬时功耗 W=|电流|×电压；经 `HardwarePropertiesManager` 取 CPU / GPU / 机身（skin）温度（`TEMPERATURE_CURRENT`），`SecurityException` / 越界（<-20 或 >150 °C）兜底空；注入 `system.voltage` / `system.current` / `battery.power` / `cpu.temperature` / `gpu.temperature` / `mainboard.temperature`。
- Dart 采集器：`AndroidSensorCollector` / `DesktopSensorCollector` 白名单与解析补本轮新键；`AndroidSensorCollector` 构造开放可选 `channel` 注入（对齐 desktop）；`page_common` 图标补电流（`flash_on`）分支，温度 / 电压 / 功耗 / 风扇沿用既有图标配色。
- 测试：desktop 补热区温度 + 风扇转速映射 1 例；mobile 新建采集器测试，补温度 / 电压 / 电流 / 功耗映射与空通道兜底 2 例。

**验证基线**：ds_protocol 160、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 265、mobile 3、desktop 7 全绿；relay 42 pass / 0 fail；七处 analyze 0 issue。

**可读 / 不可读边界（诚实口径）**：
- 标准系统 API 可读并已接入：Windows ACPI 综合热区温度、Win32_Fan 转速；Android 电池电压 / 电流 / 瞬时功耗，CPU/GPU/skin 温度（受权限限制，普通应用常取不到）。
- 标准 WMI / 系统 API 读不到、本轮保持不上报：CPU 逐核心温度、GPU 核心温度 / 占用 / 显存、CPU/GPU 封装功耗、主板/内存/SSD 温度、各路电压电流、风扇占空比。这些需 NVML（英伟达）/ ADL（AMD）/ 主板 EC 驱动等第三方库，云端 Linux 无工具链无法链接验证，留注册表预留键，真机接入第三方驱动后再补采集器分支。
- 温度读数口径：Windows ACPI 热区多为主板 / 机箱综合温度，不保证是 CPU 核心；Android `HardwarePropertiesManager` 普通应用常抛 `SecurityException`，取不到时对应键不出现在快照中，不显示占位读数。

### 29. 诊断暗门：原生接口探测表随诊断日志导出

**背景**：云端 Linux 无真机 / 无 Windows 工具链，部分硬件接口是否可读、返回什么值只能在用户真机上确认。此前诊断快照的 `nativeEnv` 只回填机型 / 系统版本，缺少"哪个接口通、哪个不通、读到什么"的实测记录。本轮在诊断导出里留一个原生探测暗门：软件在本机把计划读取的接口逐个试跑一次，把结果写进诊断日志，用户导出回传后据此补采集分支。

**本轮落地（协议文本渲染 + 双端原生探测 + Dart 透传）**：
- 协议：`diagnosticSnapshotToText` 渲染 `nativeEnv.probes` 探测表，每条 `[status] key · interface · method · value / message`；状态口径 `ok=读到值 / empty=接口存在但无数据 / error=调用失败或无权限`。
- Windows C++：`BuildDiagnosticProbes()` 枚举实测——原生 API（`GetSystemInfo` 架构、`GlobalMemoryStatusEx` 内存总量、`IMMDeviceEnumerator` 主音量、`WmiMonitorBrightnessInstances` 亮度）；WMI `root\cimv2`（`Win32_OperatingSystem` 版本/型号、`Win32_Processor` 型号/核心数/占用、`Win32_VideoController` 显卡名、`Win32_Battery` 剩余电量、`Win32_Fan` 转速）；WMI `root\wmi`（`MSAcpi_ThermalZoneTemperature` 热区温度）。`ReadDiagnosticEnv()` 把探测表并入 `probes` 字段。
- Android Kotlin：`diagnosticProbes()` 实测——电池电量 / 电压 / 瞬时电流、媒体音量档位、系统亮度、`SensorManager` 全部传感器清单（名称 / 类型 / 厂商）、`HardwarePropertiesManager` 的 CPU/GPU/skin 温度；`getDiagnosticEnv()` 并入 `probes`。
- Dart 透传：`readDiagnosticEnv` / `DiagnosticCollector` 原样透传 `probes`，不改快照结构；补协议文本渲染 1 例、采集器透传 1 例测试。

**验证基线**：ds_protocol 161、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 265、mobile 3、desktop 7 全绿；relay 42 pass / 0 fail；七处 analyze 0 issue。

**边界 / 待真机**：
- 探测表只记录标准系统 API / WMI 可触达的接口；NVML（英伟达）/ ADL（AMD）/ 主板 EC 驱动等第三方通道未纳入探测，需引入对应库后再补 probe 项。
- `empty` 与 `error` 的区别：接口可枚举但属性为空 / 无实例记 `empty`；连接失败、抛异常或无权限记 `error` 并带 message；回传日志据此判断是驱动缺失还是权限问题。
- 探测在导出诊断快照时即时跑一次，不做后台轮询；探针结果随快照一次性打包，密钥等敏感项仍按既有脱敏规则不落明文。

### 30. 跨 OS 版本 / 硬件厂商兼容识别与分层口径

**背景**：软件不能只在单机验证；需明确同一安装包在 Win7/8/8.1/10/11、Intel/AMD/高通、不同主板/品牌机上哪些能力通用、哪些依赖版本或厂商私有库。本轮把环境识别纯函数落地，并在兼容矩阵里按依赖范围分层。

**本轮落地（纯 Dart 协议层 + 文档）**：
- 协议层新增 `os_compat.dart`：`windowsMarketingName(build)` 按 WMI `BuildNumber` 分界识别 Win7/8/8.1/10/11（≥22000=Win11，10240–21999=Win10，9600=8.1，9200=8，7600/7601=7；缺失/XP 及更早返空）；`cpuVendorFromModel(model)` 从型号名提取 Intel/AMD/Qualcomm/ARM。
- 诊断快照：`DiagnosticCollector` 在 local 回填派生标签 `osMarketingName` / `cpuVendor`；识别不出留空，不猜测。
- 兼容矩阵 `docs/19` 新增 §5.1：控制/读数按 A 通用（SendInput/APPCOMMAND/Core Audio/系统 API 与通用 WMI）、B 版本/设备依赖（亮度 WMI+DDC、ACPI 热区）、C 厂商私有（功耗/逐核心/GPU/显存/EC 温度风扇，需 NVML/ADL/EC 库）三层标注；写明版本识别以 BuildNumber 为准、兜底空态口径。
- 测试：os_compat 分界/厂商提取 5 例；诊断快照版本名/厂商标签回填 1 例。

**验证基线**：ds_protocol 165、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 266、mobile 3、desktop 7 全绿；relay 42 pass / 0 fail；analyze 0 issue。

**边界 / 待真机**：
- 通用层（鼠标键盘/媒体键/音量/整机规格）跨版本跨厂商可读，但 UAC 提权窗口输入注入、品牌机 EC 等仍受桌面隔离与厂商接口限制，真机探测表确认。
- 厂商私有层未引入 NVML/ADL/EC 依赖前不上报；新环境以诊断日志回传的 `ok/empty/error` 探测结果为准，再补专属分支。

### 31. 静态规格补整机型号与内存类型

**背景**：对照图吧工具箱“型号信息”一行与内存条明细，原模型缺整机型号（机型）与内存类型（DDR3/DDR4/DDR5）。本轮在标准 WMI 可读范围内补齐。

**本轮落地**：
- 协议模型 `hardware_info.dart`：`HardwareInfo` 新增 `machineModel`（整机型号，`Win32_ComputerSystem.Model`）；`MemoryModuleSpec` 新增 `memoryTypeCode`（SMBIOS 内存类型编码），配套纯函数 `memoryTypeName(code)` 映射常见 DDR/DDR2/DDR3/DDR4/LPDDR3/LPDDR4/DDR5，未知返空。往返 JSON 与脏值兜底贯通。
- Windows 侧车：`Win32_ComputerSystem.Model` 填入 `machineModel`；`Win32_PhysicalMemory.SMBIOSMemoryType` 填入 `memoryTypeCode`。
- Android 侧车：`Build.MODEL` 填入 `machineModel`；手机内存条明细不可枚举，模块列表保持空。
- UI 硬件卡片：系统分组展示整机型号行；内存频率行前置内存类型（如 `DDR3 · 8.0 GB · 1333 MHz`），类型识别不出则跳过不占位。
- 测试：模型往返保留新字段；类型编码映射常见/未知/null 分支；卡片渲染整机型号与类型行断言。

**验证基线**：ds_protocol 166、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 266、mobile 3、desktop 7 全绿；relay 42 pass / 0 fail；analyze 0 issue。

**边界 / 待真机**：
- 内存类型以 SMBIOSMemoryType 为准；部分老主板该字段为 0/未知，类型行隐藏，不臆测 DDR 代际。
- 整机型号在组装机上 WMI Model 常为通用字符串，与品牌机机型口径不同，真机探测表核对。

### 32. 诊断暗门补整机型号与内存明细探测

**背景**：诊断探测表原先只覆盖 OS/CPU/GPU/电池/风扇/热区，整机型号与内存条条数、类型是否读到，真机导出日志里看不到直接判断依据。本轮把这两项纳入探测。

**本轮落地**：
- Windows probes：`system.model`（`Win32_ComputerSystem.Model`）、`memory.type`（`PhysicalMemory.SMBIOSMemoryType` 首条）、`memory.modules`（PhysicalMemory 枚举计数）。
- Android probes：`device.model`（`Build.MODEL`）、`device.vendor`（`Build.MANUFACTURER`），空值记 `empty`。
- 探测口径沿用既有 ok / empty / error；新增项不改变协议模型，结果仍走 `nativeEnv.probes` 透传。

**验证基线**：七处 analyze 0 issue；mobile 3、desktop 7 全绿；relay 42 pass / 0 fail。C++ 与 Kotlin 侧车编译由 CI build-desktop / build-android 兜底。

**边界 / 待真机**：
- 组装机 `ComputerSystem.Model` 常为通用字符串，类型字段可能为 0；探测结果如实记录，真机回传后核对是否需要补充别来源。

### 33. 网卡链路速率与连接状态

**背景**：对照图吧工具箱网卡一项，原网卡规格只有名称 / MAC / 类型，缺链路速率与是否在线。本轮在标准 WMI 可读范围内补齐。

**本轮落地**：
- 协议模型 `NetworkAdapterSpec` 新增 `speedBps`（链路速率 bps，可空）与 `connected`（已连接，可空）；解码新增 `asNullableBool`，脏类型回落 null。
- Windows 侧车：`Win32_NetworkAdapter.Speed` 填 `speedBps`（>0 才填）；`NetConnectionStatus`（7=已连接）映射 `connected`，状态未知留空。
- UI 硬件卡片：网卡名称行末尾显示在线 / 未连接；新增链路速率行，按 bps 格式化为 Gbps / Mbps / kbps；无速率读数时隐藏该行。
- 测试：模型往返保留新字段、脏类型回落；卡片渲染在线状态与速率断言。

**验证基线**：ds_protocol 167、ds_sensor 18、ds_control 212、ds_ui 67、ds_app 266、mobile 3、desktop 7 全绿；relay 42 pass / 0 fail；analyze 0 issue。

**边界 / 待真机**：
- 显示器刷新率（`VideoController.CurrentRefreshRate`）需与显卡输出 / 显示器配对对齐，本轮未纳入；真机探测表确认后再补。
- 组装机 / 虚拟适配器 Speed 常为 0、NetConnectionStatus 为未知，相关行隐藏不占位；Android 网卡速率本轮未采集，留 null。

### 34. GPU 厂商名归一化

**背景**：原显卡厂商字段直接取 WMI `VideoProcessor`，常与型号重复或为空；卡片不能稳定显示 NVIDIA / AMD / Intel。

**本轮落地**：
- 纯函数 `gpuVendorFromModel(gpuName)`：从型号名关键词提取 NVIDIA（GeForce/RTX/GTX）、AMD（Radeon/Vega）、Intel（UHD/Iris/HD Graphics）、Qualcomm（Adreno）、ARM（Mali）；识别不出返空。
- 硬件卡片：原生 vendor 非空用原值，为空时按型号名兜底归类，避免显卡行只显示型号。
- 测试：各厂商识别与未知回落；卡片以空 vendor + Radeon 型号渲染出 AMD 兜底。

**验证基线**：ds_protocol 169、ds_app 266 全绿；其余 analyze 0 issue；relay 42 pass / 0 fail。

**边界 / 待真机**：多显卡 / 移动端 GPU 命名差异真机核对；品牌定制名（如 OEM 显卡名）识别不出时厂商列留空，不臆测。

### 35. 趋势观察键扩展与指标分组配色

**背景**：概览趋势曲线原先只画 CPU 占用/温度、GPU 占用、内存占用、风扇五项；已被双端采集到的频率、GPU 温度、可用内存、存储占用、电量、网卡速率、亮度等无样本外的指标不进趋势图。指标强调色也只覆盖 CPU/GPU/内存/风扇/电池。

**本轮落地**：
- 趋势观察键纳入 cpu.frequency、gpu.temperature、memory.available、storage.used、battery.level、network.up/down、display.brightness；无样本的键仍自动隐藏，空态文案不变。
- 指标强调色补 storage/disk 与 display 分组（warning），其余回落 seedColor。
- 测试：新增分组配色断言；概览趋势由仓库 seriesOf 驱动，未改变采集协议。

**验证基线**：ds_app 266 全绿；analyze 0 issue。

**边界 / 待真机**：趋势曲线是否出图仍取决于真机实际上报的样本；未接通的指标不会凭空生成曲线。

### 36. Windows 遥测补 CPU 当前频率

**背景**：Android 侧车已上报 cpu.frequency；Windows 遥测原先只有占用/温度/风扇，当前运行频率未上报，概览趋势该键无样本。

**本轮落地**：
- C++ 新增 CurrentCpuClock()：经标准 WMI Win32_Processor.CurrentClockSpeed 读取首条有效频率（MHz），读不到不上报；ReadTelemetry 汇入 cpu.frequency。
- 诊断探测表补 cpu.frequency（CurrentClockSpeed）一条，便于真机核对接口可用性。
- desktop 采集器白名单与解析对齐 cpu.frequency（MHz），与 Android 侧口径一致；测试补频率断言。

**验证基线**：desktop 7 全绿、analyze 0 issue；C++ 由 build-desktop 流水线兜底编译。

**边界 / 待真机**：CurrentClockSpeed 为 WMI 上报值，部分机型可能恒等于标称频率；逐核心频率、GPU 频率标准接口读不到，留厂商私有层。

### 37. Windows 遥测补网络上下行速率

**背景**：Android 侧车经 TrafficStats 上报 network.up/down；Windows 原先无网络流量遥测，概览趋势该组键无样本。

**本轮落地**：
- C++ 新增 NetworkThroughput()：经 IP Helper GetIfTable 累加各非回环接口 IP 字节计数，与上次采样差值除以时间间隔换算 KB/s；首次无基线不上报，接口计数回退（差值为负）跳过本次，不产生负速率。
- ReadTelemetry 汇入 network.up / network.down，单位与口径对齐 Android（KB/s）。
- 诊断探测表补 network.interfaces（GetIfTable 枚举非回环接口数），ok/empty/error 口径沿用。
- CMake 链接 iphlpapi.lib；desktop 采集器白名单与解析对齐，测试补速率断言。

**验证基线**：desktop 8 全绿、analyze 0 issue；C++ 由 build-desktop 流水线兜底编译。

**边界 / 待真机**：GetIfTable 为接口级 IP 计数，不含回环；按进程 / 按应用的流量归属、WiFi 信号强度标准接口未覆盖，留真机探测表后再补。

### 38. 贯通 SystemSummary 运行时长本机采集与上报

**背景**：概览概览条预留运行时长（SystemSummary.uptimeMs），但双端均未组装本机概要，该值恒为 0；入站 summary 链路已通，缺本机生成与上报。

**本轮落地**：
- 采集器抽象新增 `collectSummary()`，默认空概要；EmptySensorCollector 对称覆写。
- Windows C++ `GetTickCount64()` 回读 `system.uptime`(ms)；Android Kotlin `SystemClock.elapsedRealtime()` 回读同键。
- 双端采集器覆写 `collectSummary`，从遥测键解析 uptimeMs；仓库 `_collectLocal` 采集概要并 `replaceSummary(local)`，`_reportToPeers` 随遥测共享向在线对端 `sendSummary`。
- 测试：双端 collector 补概要断言；仓库 5 个 fake 采集器补齐 collectSummary 实现。

**验证基线**：ds_protocol 169 / ds_sensor 18 / ds_control 212 / ds_ui 67 / ds_app 266 / mobile 4 / desktop 9 全绿；relay 42 pass；analyze 0 issue。

**边界 / 待真机**：平均负载 loadAverage1m/5m、活动连接数 activeConnections 标准接口未采集，留 null；后续可经性能计数器 / 网络表补齐。双端诊断探测表另补 `system.uptime` 条目（GetTickCount64 / elapsedRealtime），便于真机核对运行时长接口。

### 39. 修复 WMI 容量 / 速率大数值被截成 INT_MAX

**背景**：真机日志（Win10 Pro Workstations 22H2，E3-1241 v3 / RX 580）出现多处容量 / 速率被截成魔数 `2147483647`（INT_MAX = 0x7FFFFFFF）：内存总量、两条内存条容量、磁盘容量、Realtek 有线网卡与 Wi-Fi Direct 虚拟网卡速率。同机探针 memory.total 经 GlobalMemoryStatusEx 读到 17133387776（约 15.96GB，正确），证明数据源正常，截断发生在 C++ WMI 整数读取层。

**根因**：`WmiPropInt` 对 `VT_BSTR` 用 32 位 `_wtoi` 解析，超出 int32 范围的大数字串（8GB、512GB、1Gbps）解析溢出返回 INT_MAX；浮点型速率 / 容量字段未覆盖。

**本轮落地**：
- BSTR 分支改用 64 位 `_wtoi64` 解析；补 `VT_R8`(dblVal) / `VT_R4`(fltVal) 分支，覆盖以浮点返回的速率 / 容量字段。
- Dart 解码层 `num.toInt()` 在 64 位平台为 64 位，非截断点，未改。

**验证基线**：Dart 全量 analyze 0 issue、相关包 test 全绿；C++ 由 build-desktop 流水线兜底编译。

**边界 / 待真机**：Win32_PhysicalMemory.Capacity 部分 WMI 提供程序本身以 32 位字段返回，单条 >4GB 时可能仍受限；Win32_VideoController.AdapterRAM 同为 32 位字段，>4GB 显存不可靠（保持 null）。以本轮真机下一份诊断日志核对大数值是否落位。

### 40. GetIfTable 容量查询失败兜底与错误码透传

**背景**：真机诊断探测 `network.interfaces` 报 `[error] GetIfTable 容量查询失败`，导致网络上下行速率无样本；原代码先以 NULL 首参查缓冲大小，非 ERROR_BUFFER_OVERFLOW 即判失败，未记录具体错误码。

**本轮落地**：
- 匿名 namespace 抽出 `IfTableSnapshot`（error / nonLoopback / inOctets / outOctets）与 `CollectIfTable()`：NULL 查大小失败时按 `sizeof(MIB_IFTABLE)+64*sizeof(MIB_IFROW)` 固定初始 buffer 兜底重试一次；`IfTableErrorText(DWORD)` 将错误码转短文案（INVALID_PARAMETER / NOT_SUPPORTED / OUTOFMEMORY / INSUFFICIENT_BUFFER / hr=原值）。
- `NetworkThroughput()` 与诊断探测段统一复用 `CollectIfTable()`，消除重复 malloc 逻辑；探测段失败时把具体错误码写进 message，便于下一份真机日志定位。

**验证基线**：Dart analyze 0 issue、test 全绿；C++ 由 build-desktop 兜底编译。

**边界 / 待真机**：若兜底后仍 error，下一份日志的错误码可指向换 `GetAdaptersAddresses`（现代 IP Helper）枚举接口；按进程流量归属、WiFi 信号强度标准接口未覆盖。

### 41. 网卡归类细化与显示器分辨率 / 主屏补强

**背景**：真机网卡 Realtek PCIe GbE Family Controller 被归 unknown（原仅按名称含 Wi-Fi/Ethernet 归类）；显示器条目宽高 0、主屏 false，Win32_DesktopMonitor 在新系统不回填 EDID 与分辨率。

**本轮落地**：
- 网卡归类优先取 WMI `AdapterType`（Ethernet 802.3 / Wireless 等标准字段），名称关键字兜底；有线补 GbE / Gigabit / Realtek / PCIe / 以太网，无线补 WiFi / Wireless / 802.11 / 无线；仍无法判定留 unknown。
- 新增 `EnumActiveMonitors()`：经 user32 `EnumDisplayDevicesW` 枚举活动显示器，`EnumDisplaySettingsW(ENUM_CURRENT_SETTINGS)` 取当前分辨率，`StateFlags` 判 `DISPLAY_DEVICE_PRIMARY_DEVICE`；友好名取监视器 DeviceString。Win32 枚举为空时回落 Win32_DesktopMonitor，取不到的宽高记 0、型号留空，不臆造。
- CMake 显式链接 user32.lib。

**验证基线**：Dart analyze 0 issue、相关包 test 全绿；C++ 由 build-desktop 兜底编译。

**边界 / 待真机**：显示器 EDID 厂商 / 型号（序列号、生产日期）标准接口不回填，留空；多屏镜像 / 复制模式下分辨率与主屏标记以当前活动配置为准；下一份真机日志核对宽高、主屏位与网卡 kind 是否落位。

### 42. 音频外设诊断暗门：双端录音 / 回放端点探测

**背景**：真机回传日志里音频端点不可见，麦克风 / 喇叭不通时无法判断是端点缺失、权限未授还是原生激活失败。既有诊断表只有 `audio.volume` 主音量，缺端点可用性与混音格式探测。

**本轮落地**：
- Windows 侧车新增 `ProbeAudioEndpoint(EDataFlow)`：枚举默认 eCapture / eRender 端点 → 激活 `IAudioClient` → 取混音格式（采样率 / 声道 / 位宽）；失败如实记原因（COM 不可用 / 无默认端点 / 激活失败），不伪造可用。诊断探测表补 `audio.capture`（麦克风）、`audio.render`（喇叭 / 外置音响）两条，value 为混音格式串。
- Android 诊断探测补 `audio.mic`（`FEATURE_MICROPHONE` 硬件具备 + `RECORD_AUDIO` 授权状态）与 `audio.devices`（`AudioManager.getDevices` 输入 / 输出端点名称汇总）。
- 协议层 probes 为通用 Map 透传，新增 key 不改动协议模型。

**验证基线**：七处 Dart analyze 0 issue；ds_protocol 169 / ds_sensor 18 / ds_control 212 / ds_ui 67 / ds_app 266 / mobile 4 / desktop 9 全绿；relay 42 pass；C++ / Kotlin 由 build-desktop / build-android 流水线兜底编译。

**边界 / 待真机**：采集 / 回放骨架（WASAPI loopback + eCapture、AudioRecord / AudioTrack）与 Dart 会话桥接此前已落地，本轮只补端点诊断可见性；真实出声 / 出麦、抖动缓冲、规格对齐、编码本体（Opus/AAC）与重复启停资源释放仍待真机联调。下一份真机日志按 `audio.capture`/`audio.render`/`audio.mic`/`audio.devices` 状态定位卡点。


### 43. 双向音频：speaker 系统声上行轨道 Dart 仓库接线

**背景**：双向音频两个场景——① 手机充当电脑音响：电脑把本机系统回放声（loopback）上行推给手机外放；② 电脑连接的音响充当手机音响：把对端推送来的声音在本机外放（既有 sink 轨道）。此前 speaker 角色被 `defaultDirectionFor` 固定为 sink（本机外放），"本机系统声上行"这一半在 Dart 会话层没有接到原生采集方法；Windows 侧车 `startSystemAudioCapture` 已存在，但仓库映射表未把任何角色指向它。

**本轮落地**：
- 仓库 `_sourceNativeMethods`：speaker 作为 source 映射到 `startSystemAudioCapture`/`stopSystemAudioCapture`；microphone 仍映射 `startMicCapture`/`stopMicCapture`。两条采集轨道方向互斥，由会话方向决定是否拉起。
- `_nativeStartSource`：仅 microphone 透传 `source='mic'` 走 eCapture 物理麦克风；speaker source 不传端点，原生缺省采 loopback 系统回放声。
- Android 命令分发表补 `startSystemAudioCapture`（回 unsupported：AudioPlaybackCapture/MediaProjection 待真机）与 `stopSystemAudioCapture`（回 true，无资源可释放）占位分支，保持诚实口径，不伪造采集。
- 补 ds_app 单测：speaker 作为 source 激活时调 `startSystemAudioCapture`、不含 `startMicCapture`、参数不带 `source='mic'`。

**验证基线**：七处 Dart analyze 0 issue；ds_protocol 169 / ds_sensor 18 / ds_control 212 / ds_ui 67 / ds_app 267 / mobile 4 / desktop 9 全绿；relay 42 pass；C++ / Kotlin 由 build-desktop / build-android 兜底编译。

**边界 / 待真机与待办**：
- UI 方向选择入口已在 44 段落地；入站接纳方向由对端发起信令决定，出站发起方向由卡片分段选择。
- Android 系统声采集（AudioPlaybackCapture / MediaProjection，API 29+）真机受限；Opus/AAC 编码、抖动缓冲、乱序重排、双端采样率/声道对齐、断网恢复续上、重复启停资源释放仍待真机联调；未接通部分保持诚实禁用，不伪造可用回执。

### 44. 外设卡片 UI 双向方向选择入口（speaker source/sink）

**背景**：43 段把 speaker 作为 source 的仓库轨道接到了原生系统声上行，但概览页卡片方向仍写死 `defaultDirectionFor`（sink），UI 无法触发"本机把系统声推给对端外放"这一出站方向。

**本轮落地**：
- `PeripheralCard` 新增可选契约：`directionOptions`（可选择的方向列表，null 或单项不显示分段）、`selectedDirection`、`onDirectionChanged`。固定方向角色（麦克风/摄像头/收音机/副屏）不传参数，行为与此前完全一致。
- 方向分段用 `Wrap` 排布（窄屏可换行，避免横向溢出），选中态 mint 高亮、禁用态灰化；`ds_ui` 字典补 `peripheralDirectionLabel`（sink=本机外放 / source=推给对端，中英双语）。
- 概览页升为 `StatefulWidget`：维护 `_pickedDirection` 选择态，缺省回落 `defaultDirectionFor`；仅 speaker 提供 `[sink, source]` 两段，切换后 `setState` 记录；发起会话时按所选方向调 `startPeripheral`。
- 补 widget 测试：ds_ui 双向卡片渲染两段并触发回调、固定角色不显示分段；ds_app 在线对端 + 能力声明含 speaker 时概览渲染方向分段。

**验证基线**：七处 Dart analyze 0 issue；ds_protocol 169 / ds_sensor 18 / ds_control 212 / ds_ui 69 / ds_app 268 / mobile 4 / desktop 9 全绿；relay 42 pass；C++ / Kotlin 由 build-desktop / build-android 兜底编译。

**边界 / 待真机**：方向选择只决定出站发起方向；入站会话方向由对端 peripheralStart 信令携带，本地接纳后按会话既有方向挂载。分段交互在真机窄屏 / 横竖屏下的观感待回归；真实出声 / 出麦链路仍受 43 段原生待真机项约束。

### 45. Android 系统声采集真实落地（AudioPlaybackCapture + MediaProjection 授权）

**背景**：43 段把 speaker 方向接通到 `startSystemAudioCapture`，但 Android 侧仍是 unsupported 占位——「手机充当电脑音响」两个方向里，Android 作为音频 source 那一半从未真正采集过系统声。Android 的系统声只能经 `AudioPlaybackCapture` 拿，而它必须挂在一个 `MediaProjection` 令牌上，令牌只能由系统「屏幕录制」授权弹窗发放，因此这条链路天然带一次用户确认。

**本轮落地**：
- `MainActivity` 新增 `startSystemAudioCapture` / `stopSystemAudioCapture` 真实实现：API < 29 直接回 unsupported；已采集回 ok 幂等；等待授权期间再点回 unsupported（提示去系统弹窗允许）。
- 授权流程按 `MediaProjectionManager.createScreenCaptureIntent()` + `startActivityForResult` 走（FlutterActivity 不是 ComponentActivity，不能用 `registerForActivityResult`），`override onActivityResult` 处理 `PROJECTION_REQUEST_CODE=1002`，其余 requestCode `super` 转发，避免吞掉 Flutter 自身的插件回调。
- 授权通过后：`getMediaProjection(resultCode, data)` → `registerCallback`（系统撤销 / 用户停止录制时自动收尾）→ `AudioPlaybackCaptureConfiguration.Builder(token).addMatchingUsage(USAGE_MEDIA).addMatchingUsage(USAGE_GAME)` → `AudioRecord.Builder` 按协商 spec（采样率 / 声道 / 16bit）建轨道，buffer 取 `max(minBuffer, sampleRate/5)`。
- 采集线程沿用麦克风范式：`record.read` 分块 → `channel.invokeMethod("onAudioFrame", chunk)` 上行；停止时退出线程、`stop/release` 轨道、`stop` 投影令牌。拒绝授权、令牌或轨道初始化失败、`startRecording` 异常全部回 unsupported + 可读原因，不伪造采集。
- 新增 `MediaProjectionService.kt`（`Service` + `startForeground(..., FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)`，通知通道 `devicemesh_media_projection`，smallIcon 用系统 `ic_media_play` 免加资源），Manifest 补 `<service android:name=".MediaProjectionService" android:exported="false" android:foregroundServiceType="mediaProjection" />`。Android 14+ 不先跑这个前台服务，`getMediaProjection` 会抛 SecurityException，这是硬要求而非可选项。
- 诊断暗门补 `audio.systemCapture`（key / `AudioPlaybackCapture` / `Build.VERSION.SDK_INT`，ok 或 empty，备注「需用户授权屏幕录制」）。
- `onPause` / `onDestroy` 一并 `stopSystemAudioCapture()`：界面退到后台后 Dart 不再出帧，留着采集只会白占录屏指示。

**验证基线**：七处 Dart analyze 0 issue；ds_app 269 全绿（新增 1 例）；其余包不受影响；relay 42 pass；Kotlin 由 build-android 流水线兜底编译。

**边界 / 待真机**：
- 被捕获的应用按系统策略会被系统静音，这正是「本机不再外放、声音改由对端音响发出」的预期表现；只捕获 `USAGE_MEDIA` / `USAGE_GAME`，通话与语音助手不在范围内。
- **后台常驻播采未落地**：当前音频帧全靠 Dart 侧编码上行，App 进后台 Dart 不出帧，所以「手机锁屏当音响」「电脑后台当音响」两个场景要等前台服务 + 原生直连码流（不经 Dart）落地后才能真正闭环。本轮不假装能后台跑。
- 编码仍为 pcm16 裸流（未上 Opus/AAC），跨网络带宽占用高；抖动缓冲、乱序重排、双端采样率/声道对齐、断网续传仍待真机联调。

### 46. 原生采集启动失败回执回灌会话错误态

**背景**：`_nativeStartSource` 此前是 void + fire-and-forget，原生回 `{success:false, message}` 也不上屏：UI 上会话一直显示「在线 / 推流中」，实际一帧未出。45 段让 Android 系统声采集开始真的可能失败（用户拒绝授权、版本过低、轨道初始化失败），这个洞必须先补，否则「诚实禁用」在界面上失效。

**本轮落地**：
- `_nativeStartSource` 改为 `Future<void>`：`invokeMethod<Object?>` 拿回执 → `_sourceStartFailure` 解析 → 明确失败时先 `_nativeStopPeripheral` 回收半启动轨道，再 `controller.fail(message)` 落 error 态并 `_notify()` 刷新 UI。
- 回执兼容三种形态：`{success, message}`（双端侧车标准回执）、`bool`（旧口径）、`null`（桥接未实现，保持既有静默口径，既不伪造成功也不误判失败）；`success` 缺失或非布尔按成功处理。
- 回执期间会话可能已被用户停止 / 已失败：`if (!controller.isActive) return;` 不覆盖终态。
- 两处调用点（`acceptInboundPeripheral` 入站同意、`startPeripheral` 出站发起）改为 `unawaited(...)`，不阻塞信令返回。
- 补 ds_app 单测：mock 原生回 `{success:false, message:'已拒绝屏幕录制授权，无法采集系统声'}` 时，会话落 `error`、`errorMessage` 带原因、且发出 `stopSystemAudioCapture` 回收轨道。

**验证基线**：七处 Dart analyze 0 issue；ds_app 269 全绿；relay 42 pass。

**边界**：sink 方向（本机外放）原生无显式启动回执（帧到才建轨道），失败仍只能在播放侧体现；视频 sink 的 `stopVideoRender` 原生未实现，按原口径静默。

### 47. Windows 外接屏亮度读数（DDC/CI 回读）

**背景**：真机日志里 `display.brightness · WMI root\wmi` 是 `empty`（台式外接屏没有 WMI 亮度接口），`GetCurrentBrightnessPercent()` 只走 WMI 就返回 nullopt，导致遥测里没有亮度、手机上亮度滑块既没有初始值也看不到对端当前亮度。写方向此前已有 DDC/CI 兜底（`SetVCPFeature` 0x10），读方向一直是空缺。

**本轮落地**：
- 新增 `ReadBrightnessDdcCi()`：`EnumDisplayMonitors` → `GetNumberOfPhysicalMonitorsFromHMONITOR` / `GetPhysicalMonitorsFromHMONITOR` → `GetVCPFeatureAndVCPFeatureReply(handle, 0x10, ...)` 读当前值与最大值，按 `max_value` 归一化到 0-100；优先主屏（`MONITORINFOF_PRIMARY`），否则取任一读到的屏。
- `GetCurrentBrightnessPercent()` 改为「WMI 内置面板优先 → DDC/CI 兜底」，并对 DDC 结果做 5 秒缓存：DDC 单次读走 I2C，部分显示器要数百毫秒，逐秒遥测会拖慢循环；缓存只复用真实读数，不做估算。
- 原 WMI 读数改名 `GetWmiBrightnessPercent()`，语义更直白；诊断暗门把亮度拆成两条——`display.brightness`（WMI）与 `display.brightness.ddc`（DDC/CI，VCP 0x10），读不到时备注「显示器 DDC/CI 未开启或不支持」，便于按日志判断卡在哪条路径。

**验证基线**：C++ 由 build-desktop 流水线兜底编译；Dart 侧协议 / UI 无需改动（`display.brightness` 键沿用）。

**边界**：DDC/CI 需要显示器菜单里打开 DDC/CI 且线材支持（HDMI/DP 一般可以，部分转接器不行）；笔记本内置屏走 WMI 那条，不受影响；亮度写与读可能因显示器固件延迟而不完全同步，属硬件特性。

### 48. 后台音频保活（前台服务 + 唤醒锁 + 生命周期口径修正）

**背景**：45/46 段让系统声采集真的能跑，但「手机当电脑音响」还有一个致命断点：`onPause` 里原本把 `stopSpeakerPlayback()` 和系统声采集一起掐掉，用户一锁屏、一切到别的 App，声音立刻没了。而这两个场景本来就要求手机放在一边当音箱，界面必然退到后台。

**本轮落地**：
- 新增 `AudioPlaybackService.kt`（前台服务，`foregroundServiceType="mediaPlayback"`，通知通道 `devicemesh_audio_playback`），Manifest 补 `<service>` 与 `FOREGROUND_SERVICE_MEDIA_PLAYBACK` 权限。
- Android 分发表补 `setBackgroundAudio`：点亮时拉起 `mediaPlayback` 前台服务 + `PARTIAL_WAKE_LOCK`（6 小时上限兜底）+ `WIFI_MODE_FULL_HIGH_PERF` Wi-Fi 锁；关闭时全部释放并停服务。幂等，重复开不重复取锁。
- 生命周期口径修正：`onPause` 只停麦克风 / 摄像头 / 副屏（隐私类），喇叭回放与系统声采集交给后台保活继续跑；`onDestroy` 统一收尾并 `setBackgroundAudio(false)`。
- Dart 仓库新增 `syncBackgroundAudio()`（`@visibleForTesting`）：存在活跃喇叭会话（source 或 sink）→ `setBackgroundAudio(true)`，无 → `false`；状态未翻转不跨平台调用。挂在 `_notify()` 上，任何会话状态变化都会自动对齐，无需每个入口手写调用。
- 补 ds_app 单测：喇叭 sink 会话激活后 `enabled=true`；重复 `syncBackgroundAudio()` 不重复下发；`stopPeripheral` 后补一次 `enabled=false`。

**验证基线**：七处 Dart analyze 0 issue；ds_app 270 全绿；relay 42 pass；Kotlin 由 build-android 兜底编译。

**边界 / 待真机**：
- 保活只是「不被系统挂起」的必要条件，不是充分条件：不同厂商 ROM 的省电策略仍可能杀进程（小米/华为/OPPO 需在电池设置里允许后台活动）。真机若出现「锁屏半分钟断」，先查 ROM 电池白名单，再查 Dart 出帧线程是否被冻结。
- Windows 端本就没有随窗口收起的收尾逻辑（C++ 采集 / 回放独立于窗口状态），最小化后仍在跑；本轮不涉及。
- 编码仍为 pcm16 裸流，后台长时间跑会持续占带宽与电量，Opus/AAC 与静音帧抑制仍在待办。

### 49. 音频 sink 重排闸门（乱序归一 + 缺口跳过）

**背景**：`ds_control` 里的 `JitterBuffer` 早就写好并有单测，但**从来没接进音频回放路径**：`_wireSinkBridge` 收到对端帧就直写 `playAudioFrame`。局域网抖动 / 中继多跳时帧会乱序到达，直接写回放轨道就是咔哒声；丢一帧也可能让后续声音错位。

**本轮落地**：
- sink 桥接按角色分流：音频（speaker）先过重排闸门，视频仍直通（视频重排代价大于收益，等编译帧重建更合适）。
- 每路会话一条 `JitterBuffer<StreamFramePacket>`（`maxFrames=12`≈1.4 秒、`maxWaitMs=240`），`initialNextSeq` 取首帧序号——不假设对端从 0 开始，避免连上后先卡半秒。
- 序号未知（非信封通道 / 老版本对端）直接透传，不缓冲：宁可多延迟也不吞帧。
- 生命周期对齐：`_detachStreamChannel`、按对端清理、`dispose`、`_wireSinkBridge` 重挂都同步清闸门，避免沿用过期的期望序号。
- 补 ds_app 单测：乱序 0/2/1 归一为 0→1→2、无序号直通；缺 1 帧后超过 240ms 跳过缺口继续交付 2、3（不把后续声音卡死）。

**验证基线**：七处 Dart analyze 0 issue；ds_app 272 全绿；relay 42 pass。

**边界**：闸门只做顺序与缺口容忍，不做重采样 / 变速播放；时间戳对齐已在 §126 补上（迟到帧丢弃 + EWMA 偏移平滑），断流重建后仍靠重锚兜底。

### 50. Windows 音频双方向格式转换（变调 / 噪声根因修复）

**背景**：这是「声音不对」最可能的硬根因，之前一直被当成「编码未接入」含糊带过。事实是：WASAPI 端点混音格式通常是 **48kHz / 32 位浮点 / 立体声**，而会话协商规格是 **44.1kHz / PCM16 / 单声道**；侧车两个方向都在**原样搬运字节**——
- 采集方向：把 float32@48k 立体声的字节当 PCM16@44.1k 单声道上行，手机按错规格播放 → 变调 + 噪声；
- 回放方向：把对端 PCM16@44.1k 单声道的字节直接写进要求 float32@48k 立体声的渲染缓冲 → 同样变调 + 爆音。

**本轮落地**：
- 新增 `AudioConvertState`（namespace 级结构，双向共用）：输入历史 + 重采样相位 + 源 / 目标速率与声道数。
- 一组转换助手：`MixFormatIsFloat`（按 `wFormatTag` 0x0003 / EXTENSIBLE 子格式 Data1==3 判定浮点，免引入 ksmedia）、`ReadSampleFloat`（float32 / float64 / int16 / int24 / int32 → 归一 float，全程夹到 [-1,1]）、`AppendMixInput`（端点格式 → 目标声道数解交织，立体声降单声道取均值、单声道升立体声复制）、`AppendPcm16Input`（对端 PCM16 入历史）、`ProduceConverted`（按 `dst_rate` 线性重采样，跨包保留相位与一帧输入避免拼接咔哒，输出 float32 或 PCM16）、`ConfigureConvert`。
- 采集侧：`StartAudioCapture` 接收 `spec_rate` / `spec_channels`，按端点格式 → 协商规格转换；`CaptureLoop` 每包转换后按 PCM16 字节列表上行；`SILENT` 包按全零样点推进相位（不推进会导致恢复出声时错位）。
- 回放侧：`PlayAudioFrame` 接收 `spec_rate` / `spec_channels`，规格变化即重建转换状态（不沿用旧相位），转换后按端点是否浮点分别写 float32 / PCM16；重采样后不足一整帧时先积累，不写缓冲也不算失败。`ReleaseAudioRenderer` 同步作废转换态。
- 分发层解析 `spec` 里的 `sampleRate` / `channels`（int32 / int64 / double 三种编码都兼容），传给上述两侧。

**验证基线**：C++ 由 build-desktop 流水线兜底编译；Dart 侧协议与 UI 无需改动（`spec` 本来就随 `playAudioFrame` / 采集启动方法下发）。

**边界 / 待真机**：
- 线性插值重采样不是高质量算法（无抗混叠低通），48k→44.1k 会有轻微混叠；听感先要「能听懂」，后续可换窗函数 / 多相滤波。
- 回放侧按包写入，若对端帧节奏不均会出现缓冲欠载（表现为轻微断续），抖动缓冲已在 Dart 侧重排，真正的恒定速率喂数据要靠独立渲染线程，列为后续。
- 编码仍是 PCM16 裸流，带宽未优化。

### 51. 音频转换算法抽成可移植头文件 + CI 算法测试

**背景**：50 段的双向格式转换是「云端做不到验证」的典型——Windows 侧车只能在 Windows 上编译，算法错了也只在真机听感上暴露。既然这段逻辑不依赖任何 Windows API，就应该从侧车里拆出来，用可移植编译器直接测。

**本轮落地**：
- 新增 `apps/desktop/windows/runner/audio_format_convert.h`（纯 C++17，只依赖 `<cstdint>/<cstring>/<vector>`）：`AudioConvertState`、`ReadSampleFloat`（float32/float64/int16/int24/int32 → 归一 float，全程削波到 [-1,1]）、`AppendInterleaved`（按目标声道数解交织，降混取均值 / 升混复制末声道）、`AppendPcm16`、`Produce`（线性重采样 + float32/PCM16 编码 + 历史裁剪）、`Configure`。
- 侧车 `mesh_platform_handler.h/.cpp` 改为 `using AudioConvertState = mesh_audio::AudioConvertState;` 并删掉重复实现，`AppendMixInput` / `AppendPcm16Input` / `ProduceConverted` / `ConfigureConvert` 变成薄封装（只负责把 `WAVEFORMATEX` 字段翻译成参数）。侧车与测试从此跑同一份代码，不存在「测的和跑的不是一个东西」。
- 新增 `tools/native/audio_format_convert_test.cpp`：16 项断言覆盖四种位深解码、越界削波、立体声降单声道取均值、单声道升立体声复制、48k→44.1k 与 44.1k→48k 帧数比例、**分两包与一次喂入输出逐字节一致（重采样相位跨包连续）**、200 包后历史仍有界、非法规格回落与空指针安全。
- `analyze.yml` 增加「原生音频转换算法测试（C++）」步骤：`g++ -std=c++17 -O2 -Wall -Wextra -Werror` 编译并运行，红即阻塞合并。

**验证基线**：本地 g++ 编译 0 warning、16 项全部通过；Dart 侧无改动（七处 analyze 0 issue 沿用），C++ 侧车由 build-desktop 兜底编译。

**边界**：算法测试只能证明「数学对」，不能证明「WASAPI 时序对」——缓冲欠载、设备独占、采样率被系统强制重采样仍需真机听感验收。

### 52. Android 采集 / 回放块降到 20ms（端到端延迟）

**缺口**：`AudioRecord` 读块与 `AudioTrack` 缓冲按 `sampleRate / 10` 字节算，单声道
PCM16 下相当于约 50ms 一块，双端串联（采集块 + 网络 + 重排闸门 + 回放缓冲）叠加后
「手机当电脑音响」可以听出明显滞后，看视频时口型对不上。

**落地**：`MainActivity` companion 新增 `chunkBytes(spec, millis = 20)` 与
`recordBufferBytes(spec, minBuffer)`，按**协商规格的声道数与位深**算字节（此前硬编码
2 字节/样点，24 / 32 位时会多切一半）；麦克风与系统声采集统一 20ms 块，轨道缓冲留
两块（约 40ms）吸收线程唤醒抖动；`AudioTrack` 播放缓冲同样两块。

**边界**：块越小线程唤醒越频繁，低端机在 8kHz 窄带上仍按 512 字节下限兜底，避免 reads
过碎把 CPU 打满。真机延迟值未实测（云端无法跑 `AudioRecord`）。

### 53. 双向转换参数进诊断暗门（audio.convert.* / audio.selfMute）

**缺口**：上一轮的格式转换只在代码里「应该有」，下线日志看不到源格式与目标格式，
一旦用户反馈「还是变调」只能靠猜。

**落地**：侧车新增 `ConvertSnapshot` / `ConvertInfo`（`std::mutex` 保护），采集启动与
回放首帧时分别记录「源 → 目标」的采样率、声道、位深形态，释放时清空；探测表新增
`audio.convert.capture`、`audio.convert.render`（未启动对应方向记 empty 并写明原因）。
Android 同表新增 `audio.selfMute`。`BuildDiagnosticProbes` 在自由函数里，因此状态放
匿名 namespace 的全局量（`g_convert_info` / `g_self_output_muted`），不用成员变量。

### 54. 推流时静音本机输出（「手机当电脑音响，电脑自己不出声」）

**缺口**：用户明确要求「电脑没有喇叭 / 显示器没音响时手机当音箱，声音只从手机出」，
反之「手机嫌不够响时借电脑所连音响，手机自己不再发声」。此前只做了串流通道与采集，
采集端仍在本地外放，两边同时出声（还可能让对端听到自己）。

**落地**：
- Windows：`SetMasterMute(bool)` 走 `IAudioEndpointVolume::SetMute`，只翻静音位不动
  音量值；`StartAudioCapture` 的 loopback（非麦克风）分支成功后静音，`StopAudioCapture`
  时按标记复原（`g_self_output_muted` 原子量，避免重复复原把用户手动静音改掉）。
- Android：`muteSelfOutput()` / `restoreSelfOutput()`，系统声采集启动后把 `STREAM_MUSIC`
  置 0 并记录原下标，停止采集按记录复原；已记录则直接返回，避免嵌套调用把「原值」
  覆盖成 0。
- 原理口径：两端采集点都在**流音量之前**的混音（WASAPI loopback / AudioPlaybackCapture），
  所以静音本机输出不会把上行数据一起静掉；若某机型不符合该假设，`audio.selfMute`
  探测项与听感会同时暴露，届时改为「仅在检测到帧流后用音量档位下限」策略。

**边界**：Android 勿扰模式或系统策略可能拒绝改音量（`setStreamVolume` 抛异常），
此时静音不生效但不影响采集，探测项记 empty 而不是伪造成功。

### 55. 外设会话起停 `peripheralStart` / `peripheralStop` 双端落地

**缺口（用户可见的硬伤）**：两侧车**都没有** `peripheralStart` / `peripheralStop` 分发分支，
Dart 发起喇叭 / 麦克风串流时对端一律回 `unsupported`，界面直接显示「暂未在 Windows 落地：
peripheralStart」——用户看到的现象就是「麦克风和喇叭你都没解决」。前面几轮做的采集、
回放、格式转换其实都在**原生方法**（`startSystemAudioCapture` / `playAudioFrame`）里，但
**信令层的门根本没开**，所以那些能力一次都没被执行过。

**落地**：
- Windows：`peripheralStart` 校验 role / direction，喇叭 sink 走 `EnsureAudioRenderer`
  预热 WASAPI 渲染端点（端点不可用当场失败，不留「点了没反应」）；喇叭 / 麦克风 source
  走 `HasDefaultAudioEndpoint` 校验采集端点；麦克风 sink、摄像头、收音机、副屏分别回明确
  `unsupported` 原因。`peripheralStop` 停止采集线程并释放渲染客户端，重复调用安全。
- Android：同构闸门；麦克风上行额外校验 `RECORD_AUDIO` 权限（未授予回 `denied` 而不是假
  成功）；`peripheralStop` 一次性释放麦克风 / 系统声 / 播放三路。
- 登记：两条命令进 `mobileImplementedCommands` / `desktopImplementedCommands`，兼容矩阵
  §5 补行（测试要求文档与目录双向一致），`platform_capability_test` 的两处集合断言同步。

**边界**：闸门只证明「端点 / 权限可用 + 答应这次会话」，真实帧流仍要用户在对端点「同意」
后由原生方法启动；摄像头 / 收音机 / 副屏保持 unsupported（编解码管线未落地）。

### 56. Windows 回放缺 `Start()` + 恒定速率渲染线程（有声 / 不断续）

**缺口一（致命）**：`EnsureAudioRenderer` 初始化共享模式 `IAudioClient` 后**从没调用
`Start()`**。共享模式渲染流不 Start，`GetBuffer` 会一路 `AUDCLNT_E_NOT_STARTED`——表现
是「会话激活了、帧也在推、但电脑一点声音都没有」，而且只在真机可见，云端编译不报错。

**缺口二（断续）**：原来每收到一包就 `GetBuffer` 写一次。共享模式引擎按自己的周期
抽数据，网络包之间（抖动 / 突发 / 音源停顿）缓冲被抽干就是欠载：轻则断续，重则爆音；
包到达成串时又会瞬时写满，反而把延迟推高。

**落地**：
- `client->Start()` 放到初始化成功路径，失败回「启动渲染数据流失败」并释放全部资源。
- 新增可移植头文件 `audio_pcm_ring.h`（`mesh_audio::PcmRing`）：定长字节环，写满丢
  **最旧**（低延迟优先于完整性），`Read` 有多少取多少，不加锁（侧车用专用 mutex 包）；
  26 项断言覆盖回绕、溢出丢最旧、超量写只留尾部、零容量 / 空指针、分段与单次写等价。
- 侧车新增 `RenderLoop()` 线程：按 `GetCurrentPadding` / `GetBufferSize` 算剩余空间，
  从环形缓冲抽数据写入引擎，**不足处补静音**，抽空时睡 3ms；`PlayAudioFrame` 改为
  转换后只入队，不再直接写引擎缓冲（写引擎只由渲染线程做）。
- 生命周期：`ReleaseAudioRenderer` 先 `join` 线程再释放 client / render（顺序反了就是
  use-after-free）；新增 `render_init_mutex_` 防 `peripheralStart` 预热与首帧写入并发
  重复 `Initialize`（层级固定 `audio_mutex_` → `render_init_mutex_`，不会互锁）。
- 观测：diag 新增 `audio.renderer`（是否在跑 / 缓冲水位 / 累计欠载次数），欠载次数是
  区分「网络不够快」与「音源侧没声音」的第一手证据。

**边界**：环形缓冲 1 秒容量，只解决引擎侧供数节奏；端到端延迟仍由采集块（20ms）+ 网络
抖动 + 重排闸门（240ms 上限）决定。静态审查 + CI 编译 + 算法测试通过，听感待真机。

### 57. 投屏第一路真链路：Android 屏幕 → MJPEG → 对端 Dart 直接显示

**缺口**：视频三路（摄像头 / 副屏 / 投屏）此前只有「信令 + 会话状态 + 原生占位」，
Android `startScreenCapture` 直接回 `unsupported`（连授权弹窗都不拉），Windows
`renderVideoFrame` 也回 `unsupported`。用户界面上一按就是红。

**落地（不做 H.264，先做能看见画面的最短路径）**：
- 协议：`VideoEncoding` 新增 `mjpeg`，编码优选顺序改为 h264 → h265 → **mjpeg** →
  rawYuv（同属「无硬件编码器也能跑」的档，MJPEG 比裸 YUV 省一个量级带宽）；
  `baselineVideoEncodings` 变为 `{mjpeg, rawYuv}`，H.264/H.265 仍未进基线。
- Android：`startScreenCapture` 走 `createScreenCaptureIntent()` → `startActivityForResult`
  （请求码 1003，与系统声采集的 1002 分开）→ 授权后 `getMediaProjection` →
  `ImageReader(RGBA_8888)` + `VirtualDisplay(AUTO_MIRROR)` → 帧回调里 `acquireLatestImage`
  → 按 `rowStride` 处理对齐填充 → 裁到有效宽度 → `Bitmap.compress(JPEG, 60)` →
  `onVideoFrame` 上行。长边限 960、间隔 ≥100ms（10fps），超频帧直接丢；注册
  `MediaProjection.Callback` 处理系统撤销；停止时释放 VirtualDisplay / ImageReader /
  HandlerThread / 令牌。
- Dart：视频 sink 帧**不再下发原生 `renderVideoFrame`**，改为存「最新一帧」并限流
  10fps 通知重绘；新增 `latestVideoFrameOf(peerId, role)`（超 3 秒无新帧返回 null，
  避免卡死后画面假装还在推）。`PeripheralCard` 新增可选 `preview`，按 16:10 圆角
  铺满卡片底部，无帧不占位。UI 用 `Image.memory(gaplessPlayback: true)` 解码显示。

**测试**：协议包 169 全绿（含基线编码断言已更新）；`ds_app` 273 全绿（新增「视频 sink
帧留 Dart 侧不进原生」用例，两条旧断言改成「不走 renderVideoFrame」）；`ds_ui` 70
全绿（新增预览 16:10 / 无帧不占位）；七处 `flutter analyze` 0 issue。

**边界**：只有 Android→对端（看手机屏幕）这一向；Windows 桌面采集（Desktop
Duplication）、摄像头（Camera2 / Media Foundation）、副屏渲染与触摸回传仍未落地，
仍如实 unsupported。MJPEG 无帧间预测，同画质码率比 H.264 高 5–10 倍，1080p 投屏在
弱 Wi-Fi 上会掉帧（当前 960 长边 + 10fps 是为这个折中）。

### 58. 摄像头也走 MJPEG：HAL 直出 JPEG，免掉软件 YUV→JPEG

**缺口**：57 段落地的预览链路只认 MJPEG 帧（Dart 侧 `Image.memory` 直接解码）。相机此前
用 `ImageReader(640×480, YUV_420_888)` 把三平面拼成一段裸字节上行 —— 对端拿到这堆 YUV
会当 JPEG 解码失败，等于「相机是通的但看不见」。而手机端本来就一直在推 `rawYuv`，与
`baselineVideoEncodings` 新口径也对不上。

**落地**：
- `startCameraCapture` 改为 `ImageReader(ImageFormat.JPEG)`：`CaptureRequest.JPEG_QUALITY = 60`，
  编码在相机 HAL / 硬件编码器里做，App 侧零软件转码、零额外 CPU 与耗电。
- 尺寸不再写死 640×480：新增 `pickJpegSize()` 从 `CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP`
  的 `getOutputSizes(JPEG)` 里挑「长边 ≤ 960 的最大档」，无匹配档退最小档、再退 640×480；
  失败一律不抛异常（`try/catch` 包住，避免个别机型 `getOutputSizes` 返回 null 直接崩）。
- 帧回调复用投屏那套节流：`SystemClock.elapsedRealtime()` 差值 ≥ `VIDEO_FRAME_MIN_INTERVAL_MS`
  （100ms，10fps）才上行，超频帧直接丢；`acquireLatestImage()` 后必 `close()`。
- 删除 `imageToYuvBytes()`（YUV 三平面拼接，只有旧的相机路径在用）；`releaseCamera()` 里
  把 `lastVideoFrameAt` 归零，避免下一次起流继承上一轮时间戳被误节流。
- 回执文案改成真实规格：`摄像头采集已启动 ${frameW}x$frameH`。

**测试**：`apps/mobile` analyze 0 issue；Android 编译由 CI `build-android` 兜底（Kotlin 侧
云端不能本地编译）。

**边界**：前后摄切换仍靠 `facing` 参数选 id，不做运行中切换；帧率上限 10fps 与投屏共用
节流变量，相机与投屏不会同时开（两者都是 video source，会话层本就互斥）。

### 59. 电脑屏幕也能推：DXGI 桌面复制 + WIC JPEG，与手机端一路对称

**缺口**：57 段只解决了「手机屏幕 → 对端」。Windows 侧 `startScreenCapture` 一直回
`unsupported`，等于「电脑当投屏源」根本不存在——用户想让手机看电脑屏幕是做不到的。

**落地**：
- 新增 `desktop_capture.h/.cpp`（侧车同目录）：`mesh_capture::StartDesktopCapture /
  StopDesktopCapture / Running / FrameCount / ErrorCount / LastError`。实现是
  D3D11（`D3D11_CREATE_DEVICE_BGRA_SUPPORT`）→ `IDXGIOutput1::DuplicateOutput` →
  `AcquireNextFrame` → `CopyResource` 到 STAGING 纹理 → `Map` 逐行拷成紧凑 BGRA →
  WIC（`IWICImagingFactory`）`CreateBitmapFromMemory` → 可选 `IWICBitmapScaler`
  （`WICBitmapInterpolationModeFant`）→ JPEG 编码器（`24bppBGR`，质量 60）→ 回调。
- 采集线程独立，`CoInitializeEx(COINIT_MULTITHREADED)`；启动同步握手（`std::promise`
  + 5 秒超时），初始化失败同步返回 false 并把原因带回 Dart，绝不「假启动」。
- 细节口径：`LastPresentTime == 0`（只有鼠标移动）不编不传；`DXGI_ERROR_ACCESS_LOST`
  （分辨率切换 / 热插拔 / 会话切换）计数 + 结束本次采集，交给上层重启；
  `DXGI_ERROR_WAIT_TIMEOUT` 属正常空转不计错；帧数 / 失败数进诊断表 `video.desktopCapture`。
- 规格来自会话协商：`spec.width/height` 决定长边上限（默认 960），`spec.fps` 换算成
  最小间隔（钳在 66–1000ms），与 Android 侧同口径。
- 上行用 `EncodableValue(std::vector<uint8_t>)`（StandardMessageCodec 里就是
  `Uint8List`），不再逐字节塞 int 列表，省约 5 倍编码开销。
- CMake 追加 `desktop_capture.cpp` 与 `d3d11.lib` / `dxgi.lib` / `windowscodecs.lib`。
- 平台隔离：非 Windows 编译走同签名空实现（一律 false +「桌面采集仅支持 Windows」），
  这样云端 Linux 的静态检查不会因缺 DXGI 头文件而红。

**测试**：新增可移植头 `video_frame_util.h`（`mesh_video::FitWithin` / `ShouldEmitFrame`）
与 `tools/native/video_frame_util_test.cpp`（13 项断言：长边缩放、奇数取偶、竖屏、
超宽不塌 0、非法输入、1×1 下限、节流边界、时间戳回绕、间隔≤0 不节流），
`g++ -Wall -Wextra -Werror` 通过并挂进 CI。

**边界**：只采 `EnumOutputs(0)` 主输出（多屏 / 指定屏未做）；不做桌面帧差量编码，
MJPEG 码率仍高；不做鼠标指针叠加（`DXGI_OUTDUPL_FRAME_INFO` 有指针形状数据，未用）；
不做触摸回传；H.264 仍未接入。

### 60. 电脑摄像头也能推：Media Foundation SourceReader + 共用 WIC JPEG

**缺口**：C-01 只在 Android 落地。Windows 侧 `startCameraCapture` 原本直接回
`unsupported`，于是「电脑摄像头 → 手机看」这条路根本不存在。

**落地**：
- 新增 `camera_capture.h/.cpp`：`mesh_camera::StartCameraCapture / StopCameraCapture /
  Running / FrameCount / ErrorCount / LastError / DeviceName`。管线是
  `MFStartup` → `MFCreateAttributes` + `MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP` →
  `MFEnumDeviceSources` 选第 N 路（越界回 0）→ 读 `MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME`
  → `MFCreateSourceReaderFromMediaSource`（带 `MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING`，
  让 YUV 摄像头也能出 RGB）→ `SetCurrentMediaType` 优先 `ARGB32`（自上而下 BGRA，
  正好对上 WIC `32bppBGRA`），失败退 `RGB32`（自下而上，回读时翻行）→ 循环
  `ReadSample` → `ConvertToContiguousBuffer` → `Lock` 逐行拷进紧凑 BGRA → WIC JPEG 60。
- 启动同步握手（`promise` + 8 秒超时；枚举/打开慢的机型留了余量），失败把真实原因
  （被别的程序占用、无设备、HRESULT）带回 Dart，绝不假启动。
- 编码器抽出 `jpeg_encoder.h`（`mesh_capture::JpegWriter`），桌面复制与摄像头共用同一份，
  质量走编码器属性包 `ImageQuality`（`IWICBitmapFrameEncode` 上并没有 `SetQuality`）。
- 诊断表新增 `video.camera`：运行中 / 设备名 / 已上行帧数 / 失败次数 / 最近失败原因。
- 通用 `startVideoCapture` 语义未定（摄像头有独立方法），保持 `unsupported` 并说明该走哪个。

**测试**：`DS_Protocol` 一致性测试不变（这是方法通道名，不进命令目录）；C++ 编译由
CI `build-desktop` 兜底。

**边界**：只做「选第 N 路摄像头」与固定输出类型，不做运行中切换 / 分辨率协商 /
采集参数（曝光、对焦）控制；不做摄像头音频；多摄枚举顺序依赖系统，未做按名匹配。

### 61. 麦克风也能当「下行输出」：手机当无线麦，电脑侧真的出声

**缺口**：麦克风此前只支持上行（本机麦 → 对端），sink 方向两端都直接回
`unsupported`。这等于「把手机当无线麦克风、声音从电脑音箱出来」这个最常用场景做不了
——用户提过「我的手机不够响 / 我电脑没麦克风」，正是这条。

**落地**：
- Dart：`_wireSinkBridge` 把 `PeripheralRole.microphone` 的 sink 也映射到
  `playAudioFrame`（与喇叭 sink 共用同一条回放轨道），`_sinkStopNativeMethod` 让
  麦克风的停止也走 `stopSpeakerPlayback`，不留悬空回放客户端。
- Windows：`peripheralStart` 的麦克风 sink 闸门改为 `EnsureAudioRenderer` 预热并回
  「本机输出已就绪，对端麦克风声音将从这里播放」；真正回放走既有 `PlayAudioFrame`
  （含位深 / 声道 / 采样率转换与恒定速率渲染线程）。
- Android：同位置改为 `ok("麦克风下行已就绪…")`，回放复用 `playAudioFrame` 的
  `AudioTrack`；`peripheralStop` 里 `stopSpeakerPlayback()` 一并释放。

**测试**：`ds_app` 274 全绿（新增「麦克风 sink 用 playAudioFrame 回放 + 停止走
stopSpeakerPlayback」用例）；`ds_ui` 70 全绿。

**边界**：不做回声消除（对端喇叭外放时可能回授）；麦克风上下行仍走 PCM16 裸流，
带宽随采样率线性上升；麦克风 sink 不单独调增益，跟随本机系统音量。

### 62. 桌面采集降级到 GDI：Win7 / RDP / 老显卡也能投屏

**缺口**：59 段只走 DXGI 桌面复制，而 `IDXGIOutput1::DuplicateOutput` 是 Win8+ 才有的
接口；Win7、远程桌面会话、部分老显卡驱动上直接失败，等于「换个系统就投屏不了」。用户
反复问过「别人的 Win7 / Win8 怎么办」。

**落地**：
- `CaptureWorker::Run` 改成两段式：先试 DXGI（`OpenDuplication` + `CreateStaging`），
  建不起来就 `CleanupDuplication()` 并退到 GDI；两条都失败才报错，错误串里同时带
  DXGI 与 GDI 的失败原因，便于回传定位。
- GDI 通道：`GetDC(NULL)` + `CreateCompatibleDC` + `CreateCompatibleBitmap`（整块
  **虚拟屏**，`SM_XVIRTUALSCREEN` 等，多屏一并覆盖）→ `BitBlt(SRCCOPY | CAPTUREBLT)`
  → `BITMAPINFO`（`biHeight` 取负 = 自上而下，省一次翻转）→ `GetDIBits` 回读 BGRA。
- 32 位 BI_RGB 的 alpha 恒为 0，会被 WIC 当透明处理，所以 `JpegWriter::Encode` 增加
  `alpha_opaque` 开关，GDI 通道按 `GUID_WICPixelFormat32bppBGR` 读。
- 失败语义收紧：`OpenDuplication` / `CreateStaging` 内部不再直接 `Fail()`（那会把
  promise 提前置 false），只记 `last_error` 返回 false，最终由 `Run` 决定成功或失败。
- 诊断表 `video.desktopCapture` 增加通道名：`视频采集（DXGI/GDI）`，值里写明
  「桌面采集运行中（GDI BitBlt）」或「（IDXGIOutputDuplication）」，回传日志一眼可辨。

**测试**：GDI 与 DXGI 都无法在云端编译，靠 CI `build-desktop`（MSVC /W4 /WX）兜底；
纯算法部分（缩放 / 节流）已有 `video_frame_util_test` 覆盖。

**边界**：GDI 是 CPU 拷贝，1080p 全屏 10fps 约占用一个核的 10–20%，远不如 DXGI 省；
独占全屏 DirectX 游戏画面 BitBlt 抓不到（黑屏），这是 Windows 本身限制；
`CAPTUREBLT` 在某些分层窗口下会让画面闪一下。

### 63. 把「已落地」从三处对齐：能力声明、外设闸门、核验口径

**缺口**：投屏与摄像头代码都通了，但用户在实际界面上仍然按不下去——这是三处口径没跟上：

1. `apps/mobile/lib/main.dart` 与 `apps/desktop/lib/main.dart` 的 `peripheralRoles` 仍只声明
   `[microphone, speaker]`。概览页开关是否可用完全取决于这一项（`declared`），所以
   摄像头 / 副屏卡片永远是灰的、提示「该外设管线尚未接通」——功能在那儿，入口关着。
2. Windows `peripheralStart` 的 `camera` / `extendedScreen` 仍回 `unsupported`
   （"管线尚未接入"），即使 `startCameraCapture` / `startScreenCapture` 已经能跑；
   Android 侧同样把 `camera` / `extendedScreen` 一刀切成 unsupported。
3. 诊断日志里 `peripheralRoles` 也只报两项，回传后无法判断对端到底支不支持视频。

**落地**：
- 两端 `Capability.peripheralRoles` 扩到 `[microphone, speaker, camera, extendedScreen]`，
  注释写清每项对应的真实原生路径（AudioRecord/eCapture、AudioTrack/WASAPI、Camera2
  JPEG 直出 / MF SourceReader、MediaProjection / DXGI+GDI）。收音机仍未落地，继续不声明。
- Windows 闸门：`camera` / `extendedScreen` 的 source 回就绪文案（分别在同意后走
  Media Foundation / 桌面复制），sink 回「下行已就绪，本机直接预览」；`radio` 保持
  unsupported，不再把三个角色混在一条错误里。
- Android 闸门：`camera` source 校验 `CAMERA` 权限（缺失回 `denied` 并提示授权），
  `extendedScreen` source 说明会在启动时拉起屏幕录制授权；sink 回「直接本机预览」。
- 这样「界面能否点」=「原生是否真接」，不再出现「能用但按钮灰着」或「按钮亮着但一按就红」。

**测试**：`ds_protocol` 169、`ds_app` 274、`ds_ui` 70 全绿；`apps/mobile` / `apps/desktop`
/ `ds_app` analyze 0 issue；Android 与 Windows 侧车编译由 CI 兜底。

**边界**：`radio`（收音机）在两端都没有实现，仍如实 unsupported；声明角色不等于真机已验证，
仍需按下述清单做真机核对（`docs/21` 第 11 节 V 系列 + `docs/23`）。

### 64. 采集方也能看见自己推的画面（自预览）

**缺口**：`handleNativeVideoFrame` 只把采集帧往通道里塞，本机不留副本。于是摄像头 /
投屏的「采集方」卡片永远没有画面——用户无法判断到底是没采到、采到了但没推出去、还是
对端没收到，只能靠对面反馈猜。

**落地**：
- `handleNativeVideoFrame` 在为每个 source 会话发送帧的同时，把这一帧写进
  `_latestVideoFrames[key]`，并按 `_videoNotifyMinIntervalMs`（100ms）限流 `_notify()`；
  与 sink 侧共用同一份存储与 `videoFrameStaleMs`（3 秒）过期阈值，卡死时同样会自动
  停止显示，不会假装还在推。
- `latestVideoFrameOf` 的口径改为「视频会话最新一帧」：sink 是对端推来的，source 是
  本机正在推的，两侧 UI 复用同一个取帧入口，不用分叉。

**测试**：`ds_app` **275** 全绿（新增「采集方自预览：帧仍进通道 + 可取到最新帧 + 仍走
`startCameraCapture` 不走 `renderVideoFrame`」用例，含 mock 端 StandardMethodCodec
成功信封的正确构造）。

**边界**：自预览只是把同一份 JPEG 再解码一次显示，不额外增加编码开销；但 UI 上同时
显示两路 1080p 预览时会各占一份解码内存，低端机上会有掉帧。

### 65. 预览按真实画面比例：1080p 不留黑边，竖屏不撑破卡片

**缺口**：57 段为了先让画面出来，预览区写死 16:10。于是 16:9 的桌面投屏上下各留一条
黑边、竖屏手机投屏被压扁；更难受的是「原样按 9:16 铺」会把卡片撑出 800 多像素，
`Column` 直接 `RenderFlex overflowed`（widget test 里就复现了）。

**落地**：
- `PeripheralCard` 新增 `previewAspect`（可空，缺省仍 16:10 → 旧行为不变）；
  `overview_page` 用会话协商的 `videoSpec.width / height` 传下去，规格缺失才回落。
- 预览外面套 `ConstrainedBox(maxHeight: 260)` + `Center`：`AspectRatio` 在受
  maxHeight 约束时会**等比缩窄**，所以竖屏源变小而完整，既不留黑边也不撑破布局。

**测试**：`ds_ui` **71** 全绿（新增 1080p→16:9、竖屏→9:16 两条断言，同时验证极窄
比例不再溢出）；`ds_app` 275 全绿、analyze 0 issue。

**边界**：`maxHeight: 260` 是固定值，小屏手机上卡片会略高；要做更细需按可用高度
自适应，暂未做。

### 66. 会话停止就清最后一帧：不留 3 秒残影

**缺口**：视频预览靠 `_latestVideoFrames` 缓存最后一帧 + 3 秒过期兜底。可一旦用户
点了「停止」、或对端发来 `peripheralStop`，缓存并没有被清——卡片上画面还挂着最多
3 秒，看起来像「已经停了但还在推」，是误导性反馈。

**落地**：三处停止路径统一清 `_streamSamples` / `_latestVideoFrames` /
`_lastVideoNotifyAt`：本机 `stopPeripheral`、对端 `peripheralStop` 入站分支、
链路离线→恢复时的会话复位（第 65 段之前已有）。

**测试**：`ds_app` **276** 全绿（新增「停掉视频会话时立刻丢弃最后一帧，不留残影」，
断言 `stopPeripheral` 后 `latestVideoFrameOf` 当场为 null，不依赖 3 秒窗口）。

**边界**：只清帧不清状态——卡片仍停在「已停止」并在终止原因里写清是谁停的。

### 67. 「连上了但一片空白」→ 等待首帧提示

**缺口**：视频会话 `active` 但还没收到第一帧（对端授权慢、采集刚起来）时，卡片下方
什么都不画。用户看到状态是「健康」却没有画面，第一反应就是「没通」——这条反馈在
前几轮反复出现。

**落地**：`PeripheralCard` 新增 `awaitingFirstFrame`（默认 false），只在
`preview == null && awaitingFirstFrame` 时渲染一条 56px 高的浅色描边占位，文案
「已连上，等待首帧画面…」走 l10n（中英各一份）。`overview_page` 的口径是：
视频角色 + 会话 `active` + 当前无帧 → 置位；idle / 协商中 / 出错时不置位。

**测试**：`ds_ui` **72** 全绿（active 无帧出现提示、idle 不出现）；`ds_app` 276、
analyze 0 issue。

**边界**：提示只说明「已连上、等画面」，不代表采集成功；若超时仍无帧，状态机会把会话
落到 error 并显示具体原因。

### 68. 投屏预览触摸回传：看到哪点到哪

**缺口**：第 57/59 段把画面推到对端了，但预览是「只读」的——手机看着电脑屏幕，想点
哪个图标还是得让电脑那边动手。触摸回传从 15 段起一直标「待落地」。

**模型选择**：原有指针四件是相对位移（`dx/dy`），适合触控板但不适合「点画面上某个
位置」。新增绝对定位通道，不新增命令枚举：`pointerMove` 带 `x` / `y`（0–1 归一化）
时走绝对路径，只带 `dx` / `dy` 时保持相对；`pointerDrag` 同理，带坐标时先定位再按下
/ 抬起。这样老调用方零改动。

**落地**：
- Windows 侧车：新增 `MovePointerToUnit(ux, uy)`，按 `SM_XVIRTUALSCREEN` 等虚拟屏
  尺寸换算像素并 `SetCursorPos`，多屏合一的桌面也能落到副屏；坐标先钳位到 0–1，
  再按 `size - 1` 换算，1.0 不会越界到屏幕外。新增 `hasNumericArg`，缺参数时不再
  被 `numericArg` 的 -1 默认值带到屏幕外。
- Dart：`ds_ui` 新增 `PreviewTouchLayer`（点按 / 双击 / 拖拽三段 / 滚轮）+ 纯函数
  `unitPointIn`、`scrollUnitsOf`、`pixelPointIn`；`PeripheralCard` 预览挂这一层并显示
  「点按 / 拖动画面可直接操作对端指针」。回调全空时不挂手势，纯看画面不受影响。
- 仓库：`movePointerOnPreview` / `tapPointerOnPreview` / `dragPointerOnPreview` /
  `scrollPointerOnPreview`，统一走 `commandAvailable` 门控（通道 + 在线 + 权限 +
  能力声明缺一不下发），move 30ms 节流，start / end 不节流。
- 概览页只在「自己在看对端屏幕（sink）+ 有帧 + 对端声明 pointerMove」时挂手势。

**测试**：`ds_ui` **78** 全绿（纯函数 3 条 + 手势 3 条：点按归一化、拖拽三段、无回调
不吞手势）；`ds_app` **277** 全绿（节流合并、参数形状、权限门控、点按先落点再点击、
拖拽 start/move/end 齐发）。`flutter analyze` 七处 0 issue。

**边界**：反向（电脑操作手机屏幕）仍需 Android 无障碍注入服务，未实现，界面不挂手势；
双击暂未接线（单击 + 拖拽已覆盖主要场景，双挂在 Flutter 手势仲裁里会互相延迟）。

### 69. 投屏两处「看得见但缺一半」的补齐：多屏选择 + 光标合成

**缺口 1 — 只有一块屏**：59 段写死 `EnumOutputs(0)`，GDI 兜底抓整块虚拟屏。多屏用户想投
副屏没有办法，虚拟屏横拼后画面被压得更糊。

**缺口 2 — 画面里没有鼠标**：DXGI 桌面复制默认把指针位置放在 `DXGI_OUTDUPL_POINTER_SHAPE_INFO`
元数据里、不画进纹理；GDI `BitBlt` 也不含光标。结果手机上看得到桌面但看不到鼠标，
配合 68 段的触摸回传，用户仍然不知道自己点的是哪儿。

**落地**：
- `DesktopCaptureOptions` 增 `monitor_index`（-1 = 不限）与 `include_cursor`（默认 true）。
- DXGI：`EnumOutputs(monitor_index > 0 ? index : 0)`，并用 `DXGI_OUTPUT_DESC.DesktopCoordinates`
  记下采集原点（光标换算用）。
- GDI：`EnumerateMonitorRects()`（`EnumDisplayMonitors` + 按 `left` 排序）拿屏矩形，
  指定序号就只抓那一块，否则整块虚拟屏；序号越界时明确报「共 N 块」而不是静默抓错屏。
- 光标合成：新增 `cursor_dc_` + `CreateDIBSection`（32 位、负高度自上而下，内存自持），
  `DrawCursorOnSurface()` 用 `GetCursorInfo` + `GetIconInfo` 热点 + `DrawIconEx(DI_NORMAL)`
  画到合成面。GDI 直接把 BitBlt 目标换成合成面（省掉一次 `GetDIBits` 回读）；DXGI 在
  回读成 BGRA 之后 `memcpy` 进合成面、画光标、再拷回。
- 侧车 `startScreenCapture` 读 `monitorIndex` / `includeCursor`；Dart 侧新增
  `monitorIndexForCapture`（-1）与 `includeCursorInCapture`（true），只在
  `extendedScreen` source 时下发，Android 侧忽略这两个参数。
- 诊断暗门新增 `video.desktopOutputs`（`EnumDisplayMonitors` → N 块 + 每块 `1920x1080+x+y`）。

**测试**：`ds_app` **278** 全绿（新增「副屏采集参数带 monitorIndex / includeCursor」，
覆盖缺省值与改值后重新起会话）。C++ 侧靠 CI `build-desktop`（MSVC `/W4 /WX`）编译验收。

**边界**：光标只在采集帧率上更新（10fps），快速甩动会看到指针略微跳格；指针形状变化
（I 型 / 手型）能正确跟随，因为每帧都重新取 `GetCursorInfo`。多屏仍未做成 UI 下拉，
目前靠仓库字段切换，等真机确认序号顺序后再上控件。

### 70. 反向控制：电脑操作手机屏幕（Android 无障碍手势注入）

**缺口**：68 段让手机能点电脑屏幕，反过来仍不行——Android 侧车的 `executeCommand` 里
指针四件一律回 `unsupported`。15 段起的「触摸回传」在这一半一直空着。

**为什么不能照搬 Windows 那套**：Android 没有「系统指针」这种全局对象，没有
`SetCursorPos`，普通应用也不可能往别的应用里塞触摸事件。唯一合法通道是无障碍服务的
`dispatchGesture`（API 24+），它投的是**手势**（Path + 时长），不是光标。

**落地**：
- 新增 `MeshAccessibilityService`：`onServiceConnected` 持有单例，`tap(x,y)` 是 1ms 点按、
  `swipe(...)` 是带时长的划线；事件回调一律空实现、配置里 `canRetrieveWindowContent=false`，
  不读界面内容（隐私最小化）。`res/xml/mesh_accessibility_service.xml` 只开
  `canPerformGestures`；manifest 声明 `BIND_ACCESSIBILITY_SERVICE` + `exported=true`。
- `MainActivity`：新增 `handlePointerCommand`——`pointerMove` 只记落点（Android 无光标，
  回执直说「落点已记录」）；`pointerTap` 用落点或显式坐标注入 tap；`pointerScroll` 按
  `dy × 120px` 折算成竖向 swipe（正数向下翻，与桌面一致）；`pointerDrag` 记起点、`move`
  只更新终点、`end` 一次性划线（Android 无法在一次手势中途续接）。坐标一律从 0–1 归一化
  按 `WindowMetrics` / `DisplayMetrics` 换算像素，缺参数回 `invalid-arg`、绝不默认点 (0,0)。
- 服务未开启 → `denied` +「需在系统『无障碍』设置里开启 DeviceMesh 手势控制」；低于
  API 24 → `unsupported`。都不伪造成功回执。
- 设置页新增「手势控制」区块（仅 mobile 平台显示）：说明 + 一键跳转系统无障碍设置
  （原生 `openAccessibilitySettings` / `gestureControlReady`）。
- `mobileImplementedCommands` 增加指针四件；docs/19 §5 四行由「未落地」改为
  「已落地（无障碍 `dispatchGesture`；服务未开启回 denied）」，一致性测试期望同步。

**测试**：`ds_protocol` **169**（含目录-侧车-文档三方一致）、`ds_ui` 78、`ds_app` **278**、
mobile 4 全绿；`flutter analyze` 0 issue。Kotlin 编译由 CI `build-android` 验收。

**边界**：`pointerMove` 不产生可见反馈（没有光标可画），用户需要靠 tap 的效果判断位置；
一次拖拽只能「落笔—划线—抬笔」，做不了拖到一半停住再看。

### 71. 收尾「预留」：stopVideoRender 双端落地

**缺口**：468 段在 Dart 侧给视频 sink 预留了对称停止方法 `stopVideoRender`，但两侧车都
没有这条方法名——停止时原生返回 `notImplemented`，被 `catchError` 静默吞掉。功能上
不影响（帧本来就在 Dart 侧解码、没有原生渲染资源），但语义上是「假装调了一个不存在的
方法」，属于必须收口的模糊地带。

**落地**：Windows 侧车与 Android 侧车都新增 `stopVideoRender`，如实回
`{success: true, message: "视频预览已停止"}`，不再落进 unsupported 默认分支；
`_sinkStopNativeMethod` 的注释同步为「双端已实现」，不再写「预留 / 未实现」。

**测试**：`ds_app` **278** 全绿，用例名从「预留 stopVideoRender，原生未实现不伪造」
改为「调用 stopVideoRender，双端已实现为对称收尾」，断言不变（仍然检查调用发生）。

### 72. 音频重排等待不再写死：按缺口超时率自适应

**缺口**：507 段落的闸门参数是固定值——`maxFrames=12`、`maxWaitMs=240`。这个值在两种
网络下都不对：局域网本来抖动只有几毫秒，等 240ms 纯属「慢半拍」；4G / 弱 Wi-Fi 上
240ms 又不够，缺口频繁超时被放弃，听感就是破音。

**落地**：
- `ds_control` 新增 `AudioGateTuner`（纯逻辑、无定时器）：每 `window` 次交付事件结算
  一次，缺口超时率 > 20% 就 `+stepMs`（上限 600ms），连续 2 个「零超时 + 零乱序」
  窗口才 `-stepMs`（下限 60ms），避免来回抖；带 `reset()` 做上下限钳位。
- `JitterBuffer.maxWaitMs` 由 `final` 改为运行期可调，新增 `retune(waitMs)`,已缓存帧
  与其到达时间不受影响。
- 仓库在 `_deliverSinkAudio` 里用 `dropped` / `reordered` 的增量判断这一轮是否放弃了
  缺口，喂给每路会话的调节器；调节器说变了就 `gate.retune(tuner.waitMs)`。三个清理点
  （停止会话、对端喊停、dispose）同步移除调节器，不跨会话残留。

**测试**：`ds_control` **216** 全绿（新增 4 条：频繁超时加档封顶、干净窗口降档到底、
偶发超时不加档且乱序打断降档、reset 钳位）；`ds_app` **279** 全绿（新增「弱网下音频
重排等待自适应加档」，按 300ms 间隔 + 跳号制造真实超时，断言等待时长上抬）。

**边界**：调节粒度是 60ms 一档，切换瞬间会短暂改变延迟；只在 sink 播放侧调，上行采集
不受影响。

### 73. 敏感值原生加密存储：Windows DPAPI + Android Keystore

**问题**：设备 ID、中继令牌一直以明文躺在 `SharedPreferences` 里，Dart 侧的
`EncryptedSecretStore` 只是包装，密钥本身仍得存在某处——等于把明文挪了个位置。
应用自己保管密钥在端上不存在安全的存法。

**做法**：把「加密」这件事交给平台，应用不碰密钥。
- Windows：`protectSecret` / `unprotectSecret` 两个方法通道走 **DPAPI**
  （`CryptProtectData` / `CryptUnprotectData`，`CRYPTPROTECT_UI_FORBIDDEN`），
  密钥由当前用户账户派生；密文用 `CryptBinaryToStringA` 转 Base64 无换行再交回 Dart。
- Android：**AndroidKeyStore** 里生成 AES-256-GCM 对称密钥
  （`KeyGenParameterSpec` + `setBlockModes(GCM)` + `ENCRYPTION_PADDING_NONE`，
  密钥在 TEE / StrongBox，不导出），密文按 `base64(iv[12] || cipherText || tag)` 回传。
  低于 API 23 没有 Keystore 对称密钥，如实回失败。
- Dart：新增 `PlatformSecretStore`。加密成功的值带 `encv1:` 前缀落盘；原生不可用、
  加密失败、解密失败一律**回退明文或当作没有**，绝不因为「加密失败」把用户令牌弄丢；
  旧版本写下的无前缀明文照旧读得出来，完成无痛迁移。
- 两端 `main.dart` 从 `const SettingsStore()` 换成
  `SettingsStore(secretStore: PlatformSecretStore())`，上层模型零改动。
- 诊断暗门新增 `secret.dpapi` 自检项：加密一个探针串再解回来，往返成功记 `ok`，
  否则记 `error` + 原因，用户回传日志即可确认加密后端是否真的可用。

**测试**：`ds_app` 新增 3 条（加密可用时落盘带前缀、解密后读回明文；原生失败回退
明文且旧明文仍可读；解密失败返回 null 不抛异常）。

**边界**：DPAPI 是「当前用户 + 当前机器」作用域，换用户或重装系统后旧密文解不开，
此时按「没有值」处理（重新配对即可），不做假成功；Keystore 密钥随卸载清除，同理。

### 74. 视频画质自适应真正落地（接收端闭环下发，采集端热调生效）

**问题**：`recommendAdaptive` 只产出「建议档位」，档位里的码率 / 分辨率在 MJPEG 这条路
上没有可执行目标，等于一纸建议——弱网下画面照样糊、照样卡。缺的是「谁来判断、谁能执行」。

**做法**：把判断放在接收端、执行放在采集端，中间用一条新命令连起来。
- 新命令 `DeviceCommand.videoQualitySet`（`quality` 1–100、`maxFps` 1–60），
  权限位 `controlPeripheral`，参数校验进 `CommandDispatcher`，双侧车都在
  `executeCommand` 里真实分发（不是通道方法，避免两条入口打架）。
- `ds_control` 新增 `VideoQualityGovernor`：只调**JPEG 质量**和**帧率上限**这两个
  采集端能立刻兑现的旋钮。判定用相对值——实测帧率低于目标 60% 或缺帧率 ≥5% 记「坏」，
  几乎不缺帧且贴着上限记「好」；坏 3 次降一档（-10% / -2fps，地板 30% / 6fps），
  好 6 次升一档（+5% / +1fps，天花板 80% / 15fps），中间地带清零计数，避免来回抖。
- 仓库在视频 sink 收到帧时喂采样（`qualityOfKey` 的 fps / 缺帧率），调节器说变就
  `sendCommand(videoQualitySet)`；每秒最多一次（另有置信计数）。对端没声明这条命令
  直接跳过，省一次必然 unsupported 的往返。
- 采集端热调：Windows 把 `jpeg_quality` / `min_interval_ms` 提到 `DesktopCaptureState`
  与 `CameraState` 的原子量，采集循环每帧读；Android 把两个 `const val` 改成
  `@Volatile var`，MediaProjection 与摄像头两路压缩都读它。**不重启采集会话**，
  下一帧即生效——重启会有黑屏空档。
- UI：视频 sink 的卡片多一行 `JPEG 50% · 8fps`，用户能看到系统在自动降 / 升档，
  而不是画面莫名变糊。

**测试**：`ds_control` **224**（新增 8 条调节器用例：默认值、三次才降、地板不再下发、
两倍确认才升、中间地带清零、天花板、reset、label）；`ds_app` **284**（新增 2 条：
弱链路自动下发并把档位记到本地；对端未声明能力时不下发）；`ds_protocol` 一致性测试
同步（文档矩阵 §5 新增一行、能力目录与双侧车字符串三方对齐）。

**边界**：MJPEG 的质量旋钮只影响画质和体积，不影响编码耗时；带宽真正吃紧时靠降帧率
兜底，画面会更「跳」但不糊。H.264/H.265 仍未接入，接入后同一套调节器换成码率 / 分辨率
目标即可复用判定逻辑。

### 75. 音频压缩落地：IMA-ADPCM 4:1（Dart 侧纯算术，双端同构）

**问题**：音频一直走 PCM16 裸流。1 声道 44.1kHz 就是约 1.4Mbps——比投屏的 MJPEG
还占带宽，弱网下先断的永远是声音。Opus/AAC 要原生编码器（libopus / MediaCodec /
MF），云端拿不到、也不能交叉验证，写了就是没跑过的死代码。

**做法**：选一条**现在就能跑、且能验证**的压缩档——IMA-ADPCM（DVI4 同源）。
- 算法：每样本 16bit → 4bit，帧内自包含（帧头 `int16 预测值 + uint8 步长索引`，
  后接半字节序列，先高后低），样本数为奇数时补一个重复样本凑整；
  解码样本数 = `(长度 - 3) × 2`，不需要额外计数。
- 关键正确性：**编码器必须用与解码器完全相同的状态推进**（解码重建值回写预测值），
  否则误差会指数发散。实现里编码一个样本后就地调 `_decodeNibble` 取新状态。
- 位置：放在 Dart（`AdpcmFrameCodec`），因为原生只产 PCM16；这样两端同构、不改
  原生接口、也不需要平台编码器。上行 `handleNativeAudioFrame` 前压一遍，下行
  `_playSinkAudioFrame` 前解回 PCM16。
- **交给原生的规格必须写回 pcm16**：否则原生会把一段已经是 PCM 的数据当 ADPCM 解释，
  直接变噪声。`decodeSinkAudio` 返回解好的负载 + 改写后的 spec。
- 协商：`AudioEncoding.imaAdpcm` 进 `baselineAudioEncodings`，偏好顺序排在
  opus / aac 之后、pcm16 之前——能压就压，压不了退裸流；老版本对端不声明就自动走 PCM16。
- 解码失败（脏帧 / 长度不足）返回原始负载而不是静音：宁可听一段噪声，也别让整条
  声道变哑，用户至少知道「通着但质量差」。

**测试**：`ds_control` **232**（新增 9 条：空帧、压缩比与帧长、奇数补位、静音无损、
正弦波稳态误差 < 600 LSB、满幅方波不溢出、帧间自包含、坏帧步长钳位）；
`ds_app` **285**（新增 1 条：ADPCM 协商下上行压缩 4:1、下行解回字节数一致、
原生 spec 改写为 pcm16、PCM16 协商下原样透传）。

**边界**：ADPCM 是**有损**的，稳态误差约几百 LSB（人耳不可辨），起步阶段有一次
明显爬坡误差（初始步长只有 7，前几十个样本追不上满幅信号）；每帧重置状态，所以
丢帧只损失那一帧、不会污染后续。它是 Opus 落地前的实际可用档，不是 Opus 的替代品：
等原生编码器接入后，同一处 `encodeAudioPayload` / `decodeSinkAudio` 换成 Opus
即可，协商与降级逻辑不用动。

### 76. 麦克风回声消除 / 降噪（Android 真机落地，设备不支持则如实说明）

**问题**：手机当电脑麦克风时，对端放出来的声音会被手机自己再采一遍，形成啸叫 / 回声。
这是「手机当麦克风 / 音响」这条链路最刺耳的问题，一直没处理。

**做法**：在同一个 `audioSessionId` 上挂系统音频效果器。
- `AcousticEchoCanceler.create(sessionId)` + `enabled = true` 做回声消除；
- `NoiseSuppressor.create(sessionId)` 顺带降风扇 / 键盘底噪；
- 两者都用 `isAvailable()` 先探。很多机型「有 API 但 HAL 不支持」，这时 create 会返回
  对象但 `enabled` 仍为 false——所以回执按 **`enabled == true`** 判定，而不是「create 成功」。
- 启动回执直接写明状态：`麦克风采集已启动（回声消除已开启，降噪已开启）` /
  `（回声消除不可用，降噪不可用）`，用户不必猜。
- 停止时先关 effect 再释放录音，避免「释放后仍被 effect 持有」的残音与告警；
  释放顺序写死在 `stopMicCapture` 里。
- 诊断暗门新增 `audio.aec` / `audio.noiseSuppressor` 两项 `isAvailable` 自检，
  回传日志就能看出这台机器到底支不支持。

**边界**：Windows 侧的采集是 WASAPI loopback / 麦克风，系统级 AEC 需要
`IAudioCaptureClient` 之外的 Voice Capture DSP（要 `AEC` 需 MF Voice DSP 或
自定义），未接入，保持如实 unsupported；Android 侧也依赖厂商实现，不是软件算法，
所以效果因机而异——这一点在文档里写清楚，不承诺「一定没有回声」。

### 77. 入站外设授权弹窗（对端要征用本机外设时主动问一句）

**问题**：仓库层早就有 `acceptInboundPeripheral` / `rejectInboundPeripheral`，
但入口只挂在概览页的外设卡片上——对端发起串流时用户如果不在那一页，
**什么都不会弹**，会话就干等在那儿。用户提的「手机弹窗问我是否同意」
一直没能对着点。

**做法**：新增常驻闸门 `InboundConsentGate`，包在两端首页外层。
- 监听仓库变更，从 `pendingInboundPeripherals`（`consent == pending && peerId != null`）
  里挑第一条**还没问过**的会话，弹 `AlertDialog`：谁（对端显示名，取不到退化为 ID 前 8 位）
  想用哪个外设（`外置喇叭 / 外置麦克风 / 外接摄像头 / 收音机 / 扩展屏`）。
- 点「同意」→ `acceptInboundPeripheral`（激活采集 / 回放 + 挂码流通道）；
  点「拒绝」→ `rejectInboundPeripheral`（停侧车 + 回 `peripheralStop`，不留半开会话）。
- 已询问的会话 ID 记在 `_asked` 里，同一会话不重复弹；`_showing` 防重入，
  避免监听回调里连叠好几个对话框；一条处理完自动接着问下一条。
- 首帧后补扫一次：监听器只接后续变更，先进来的待决策会话靠
  `addPostFrameCallback` 捞出来，冷启动时不漏。
- 筛选逻辑抽成纯函数 `firstPendingInboundSession(sessions, asked)`，
  6 条用例覆盖空列表 / 多条取首 / 已同意已拒绝跳过 / 问过不重复 /
  无对端标识跳过 / 混合跳过。

**边界**：同意之后的实际采集与回放仍由原生侧车承接，闸门只负责「问一句 +
转发决策」；文案进 `AppStrings` + `AppLocalizations` 中英双语。

### 78. 声音落到哪台音响：输出端点清单 + 指定端点（ack 带 data）

**问题**：用户说「手机声音要出在电脑接的蓝牙音响上」，可代码里渲染端点永远是
`GetDefaultAudioEndpoint(eRender, eConsole)`——系统默认是显示器喇叭，就只能在
显示器喇叭响，选不了。而且**命令回执只能带 message，带不回清单**，UI 根本没法列。

**做法**：
1. **回执扩出 `data`**：`CommandReceipt` 新增 `Map<String, dynamic>? data`，
   `buildAckPayload` 有值才写 `receipt.data`，`parseAckPayload` 读回；两端旧版本
   看到多余键直接忽略，向后兼容。
2. **协议新增两条命令**：`audioOutputList`（列端点，结果随 ack.data 回）、
   `audioOutputSet`（指定端点；空串回系统默认）。权限都走 `controlPeripheral`，
   进双端落地目录，`docs/19 §5` 同步。
3. **Windows**：`ListRenderEndpoints()` 经 `IMMDeviceEnumerator::EnumAudioEndpoints(
   eRender, DEVICE_STATE_ACTIVE)` + `PKEY_Device_FriendlyName` 拿 ID / 友好名 /
   是否默认；`EnsureAudioRenderer` 若用户钉了端点就用 `GetDevice(id)`，端点已被
   拔掉则回落默认并写明原因。改选时 `ReleaseAudioRenderer()`，下一帧按新端点重建。
4. **Android**：`AudioManager.getDevices(GET_DEVICES_OUTPUTS)` 列端点（`productName`
   API 23 守卫）；选定后 `AudioTrack.setPreferredDevice(device)` 原地切，切不动就
   释放轨道让下一帧重建。
5. **Dart 层**：`AudioOutputEndpoint` 保留 ID 原类型（Windows 字符串 / Android 整数，
   不互转）；`refreshAudioOutputs` / `setAudioOutput` / `audioOutputsOf` /
   `selectedAudioOutputOf` 落在仓库；概览页外设分区多一个「声音输出」按钮，
   弹 `RadioListTile` 选择器，首项固定「跟随系统默认」。
6. **校验放宽**：`audioOutputSet` 的 `deviceId` 允许字符串或非负整数，
   Windows / Android 各取自己那一种，不再强行统一成字符串。

**测试**：`audio_output_test` 5 条（非法结构 / 字符串 ID / 整数 ID 不转型 /
名称缺失兜底 / 跳过缺 id 项）；`platform_capability_test` 双端目录期望同步；
`sidecar_source_consistency_test` 三向一致（文档 ↔ 目录 ↔ 侧车源码字符串）；
ds_protocol 169、ds_control 232、ds_app 296 全绿。

**边界**：Windows 只列 `DEVICE_STATE_ACTIVE` 的渲染端点，已禁用的设备不出现；
Android 侧「默认」标记按本机选定的端点算，没选过时全部不标默认（不猜系统默认是哪个）。

### 79. 后台加固：锁屏 / 熄屏 / 切后台不掉线

**问题**：只有「正在共享声音」时才跑前台服务，其它时候 App 退到后台就是普通进程，
系统按 LRU 一回收，中继轮询、局域网直连 TCP、配对心跳全断——用户看到的现象
就是「切个屏回来掉线了」。回到前台也没人把被掐掉的发现与监听补回来。

**做法（三层）**：
1. **原生常驻**：新增 `SessionKeepAliveService`，`foregroundServiceType="dataSync"`
   （Android 14+ 必须显式声明类型，权限 `FOREGROUND_SERVICE_DATA_SYNC` 同步进清单）。
   `START_STICKY` 让系统杀进程后重建；`onTaskRemoved` 不自杀（从最近任务划掉也不断）；
   持一把 `WIFI_MODE_FULL_HIGH_PERF` 的 Wi-Fi 锁，熄屏后射频不休眠、局域网直连不掉包。
   **刻意不持 `PARTIAL_WAKE_LOCK`**：整机 CPU 常醒的续航代价太大，前台服务的
   进程优先级已足够，深度保活该交给用户自己在系统里允许自启动。
2. **生命周期补齐**：两端 `HomePage` 挂 `WidgetsBindingObserver`，`resumed` 时调
   `repository.resumeFromBackground()`——发现定时器没了重开（`_lanTimer == null`）、
   直连监听没了重绑（`startDirectServer` 自身幂等）、再补一次中继心跳。
   心跳失败不回写链路状态，避免「抖动一次就显示离线」。
3. **用户可控**：设置项 `backgroundKeepAlive`（默认开，旧配置没这个键也按开处理），
   手机端设置页出现「后台常驻（锁屏不断连）」开关；关闭即停服务、撤通知，
   尊重「只在用的时候连」的场景。`dispose` 时收掉服务，不留幽灵通知。

**诊断**：新增探测 `keepalive.session`（`SessionKeepAliveService.running`），
回传日志里 `ok` 才算真在跑，`empty` 就说明这台机器上前台服务没起来
（常见于厂商后台限制），不是瞎猜。

**边界**：厂商 ROM（MIUI / EMUI / ColorOS 等）的「后台冻结 / 自启动管理」仍可能
杀掉服务，这不是代码能绕过的——`START_STICKY` + 前台通知已是应用侧上限；
用户需在系统设置里允许自启动与后台运行。桌面端无此语义，通道不注册该能力。

### 80. 电池优化白名单：把 Doze / 待机这一层也交代清楚

**问题**：§79 的前台服务能托住进程，但系统还有一层——Doze / App Standby 会**在熄屏后
直接冻结网络**，前台服务也拦不住。这一层只能在系统「不受电池优化限制」白名单里解决，
而应用**没有权限自行豁免**（`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 只允许申请）。

**做法**：
- 原生两条方法：`batteryOptimizationStatus`（`PowerManager.isIgnoringBatteryOptimizations`，
  API 23 以下按已豁免处理）与 `requestIgnoreBatteryOptimizations`
  （`ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` 直达本应用豁免弹窗，个别 ROM 缺这个
  Activity 时回落 `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` 列表页）。
- 设置页手机端多一格「后台不受电池优化限制」：显示当前状态（已加入 / 未加入 /
  本机无此机制）+「去授权」按钮；从系统页回来会延迟 400ms 重查一次，避免读到旧值。
- 同一格里写明厂商那一层：MIUI / EMUI / ColorOS / OriginOS 还要允许「自启动」与
  「后台运行」——不写清楚，用户会以为加了白名单就万事大吉。
- 诊断暗门补 `keepalive.batteryExempt`（`isIgnoringBatteryOptimizations` 真实读数 +
  厂商名），回传日志里能直接看出这台机器到底放行了没有。

**边界**：用户点「去授权」也可以拒绝，应用不会反复弹；厂商 ROM 的自启动管理不在
Android 标准 API 内，无法程序化设置，只能引导用户手动开。

### 81. Windows GPU 指标：占用/显存/温度/功耗四条键真正接上

**问题**：`gpu.usage` / `gpu.memory` / `gpu.temperature` / `gpu.power` 四个键在协议与
UI 里早就注册了，但 Windows 侧车**一条都没采集**——`grep gpu.*` 只有硬件快照里的
显卡名/驱动版本和 `gpu.name` 探针。用户在电脑上看不到 GPU，图表永远是空的。

**为什么难**：Windows 没有「一个 API 读全部显卡指标」这种东西；厂商 SDK 各管一段，
NVML 只管 NVIDIA，AMD 走 ADL，Intel 又是另一套，而且 SDK 头文件体积大、编译期
强依赖，装一台机器就得装一套 SDK——不符合「一份 exe 跑各种机器」的要求。

**做法（两条路互补，都不引入 SDK）**：
- **PDH GPU Engine 计数器**：`\GPU Engine(*)\Utilization Percentage` 由 WDDM 2.0+
  系统自己提供，NVIDIA / AMD / Intel 通用、不需要管理员权限。占用取**最忙引擎**
  （与任务管理器同口径，把各引擎相加会算出 >100%）；显存取
  `\GPU Adapter Memory(*)\Dedicated Usage` **按适配器求和**。Win7/8 没有这套计数器，
  读不到就留空。
- **NVML 动态加载**：`LoadLibraryW("nvml.dll")` → `GetProcAddress` 逐个取
  `nvmlInit` / `nvmlDeviceGetHandleByIndex` / `nvmlDeviceGetTemperature` /
  `nvmlDeviceGetPowerUsage` / `nvmlDeviceGetUtilizationRates` / `nvmlDeviceGetMemoryInfo`，
  自己声明最小结构体，**编译期零依赖**；非 NVIDIA 机器加载失败就跳过，不影响其他指标。
  PDH 拿不到占用/显存时由 NVML 兜底。
- 新增 `gpu_telemetry.h/.cpp`（只读、不改任何 GPU 状态），`CMakeLists.txt` 加源码与
  `pdh.lib`；`ReadTelemetry()` 里四条键**读到才写**，读不到不填 0。
- 诊断暗门补三项：`gpu.engine`（PDH 计数器可用性 + 首次数值）、`gpu.nvml`
  （库是否加载 + 温度）、`gpu.source`（本次数据来自 `pdh` / `nvml` / `pdh+nvml`）。
- 桌面能力声明 `supportedMetrics` 补四个键，手机端才敢显示这四格。

**边界**：AMD 卡的温度/功耗没有公开的免 SDK 接口（ADL 结构复杂、版本多），只有占用与
显存走通用 PDH；所以 AMD 机器上 `gpu.temperature` / `gpu.power` 会是空——这是事实，
不伪造。Win7/8 因无 WDDM2 计数器，四条键全空，等回传日志确认后按机型兜底。

**参考**：Windows 任务管理器的 GPU Engine 计数器口径；开源实现 ProjectPhysX/hw-smi、
JeremyMain/NVMLQuery-Windows 的动态 NVML 用法；citizenfx/fivem 的 PDH 计数器写法。

### 82. 文件传输：从「任务列表壳子」变成真引擎（分片 / 校验 / 断点续传）

**问题**：文件页的任务卡能显示方向、字节数、状态，但**一个字节都没真正传过**——
上一轮的实现只做了「收到 `fileTransfer` 信令就入队显示」，注释写着「分片收发/断点
续传由侧车承接」，而两端侧车里根本没有相关代码（`grep fileTransfer/sendFile` 在
Windows cpp、Android kt 里零命中）。用户以为在传文件，其实在等一张假进度条。

**为什么不能直接抄一个 TCP 拷文件**：这条链路有三件事必须自己做，否则等于又造一个
「看着能跑」的壳：
1. **跨通道**：二进制直连和「信令通道 + base64」两种承载都要能跑，片大小不同；
2. **断点续传**：断线后从已传偏移继续，而不是整文件重来（手机流量与时间都耗不起）；
3. **完整性**：坏一片只重传那一片，不能把错位数据写进目标文件。

**做法**：
- `packages/ds_control/lib/file_chunk_codec.dart`：分片帧格式
  `magic(DF) | version | flags | taskIdLen | taskId | offset(8) | totalSize(8) | crc32(4) | payload`。
  **偏移自带**（允许乱序/续传）、**总大小自带**（末片缺失能判定没传完）、
  **CRC32 自带**（片级校验）。CRC 用自实现查表法，不依赖 `dart:io` 的 gzip，
  保证 Android / Windows 结果一致。
- `FileChunkAssembler`：接收端状态机。只接受**连续**分片（`offset == receivedBytes`），
  跳跃/回退一律拒收并回报 `outOfOrder`，让对端按当前进度重发；首片重置进度支持
  整体重传；`resumeFrom(offset)` 用于重启后接上旧临时文件；进度只按「通过校验并
  写入」的字节累加，进度条不会虚高。
- `FileChunkSender` / `FileChunkReceiver`：把「切分→编码→发送」与
  「解码→校验→按偏移写盘」各自封装，通道与文件 API 全部注入（`reader` /
  `sink` / `write`），所以同一份逻辑既能跑二进制直连，也能跑信令通道。
  源读取字节数不足时**报错而不是发出错位分片**；`shouldCancel` 中断后返回当前偏移，
  下次用 `startOffset` 接续。
- 测试 33 条：CRC 标准向量（`123456789 → 0xCBF43926`）、帧往返（含中文任务 ID）、
  脏帧拒收（魔数/版本/长度/空 ID）、切分规划（空文件、恰一片、多片余量）、
  顺序装配、偏移跳跃、CRC 坏片重传、任务 ID 不匹配、重复片、末片总长不符、
  越界片、首片重置、断点续传、取消后接续、全量回环字节还原。

**下一步（未做，别当成已完成）**：把 `FileChunkSender/Receiver` 接到真实通道
（优先二进制直连，回退信令通道 8 KiB 片）+ 文件选择入口 + 接收目录与临时文件
重命名，这两步做完才算用户能点「发送文件」。

### 83. 文件传输接线：从引擎接到真实通道，用户能真的点「发送」

**问题**：§82 只做出了引擎，收发两端还挂在半空——没有通道接线、没有落盘、没有入口，
用户照样点不到。这一轮把三处补上。

**做法**：
- **出站**：`MeshRepository.sendFileToPeer(peerId, localPath)`
  - 前置校验：通道在、对端在线、源文件存在；任一不满足返回 `null` 且**不建任务卡**
    （不再出现「进度条挂着但什么都没发」）；
  - 每片 8 KiB（base64 后约 11 KiB，避开信令单帧 16 KiB 上限），走
    `MeshMessageKind.fileChunk`；
  - 进度每跨 256 KiB 才写一次 store，避免每片都触发整页重建；
  - `RandomAccessFile` 定位读，结束后一定关闭；异常一律落 `failed` + 原因。
- **入站**：`handleInboundFileChunk`
  - 先过 `fileCopy` 权限（未授权直接丢弃，不落盘不入队）；
  - 文件名经 `sanitizeIncomingName` 清洗（剥路径分隔符、去 `..`、剔控制字符、截断
    120 字符）——**对端无权决定写到哪里**，目录固定为本机收件箱；
  - 先写 `.part`，收齐再改名：中断时目录里不会出现「看着完整其实半截」的文件；
  - 写入用顺序追加（Dart 的 `RandomAccessFile` 没有稳定的按偏移原地写），
    并对偏移做防御性校验，一旦不连续就报失败而不是写花文件。
- **入口**：文件页「Transfers」分区标题右侧加「发送本机文件」，弹窗填本机路径即可发送。
  没接文件选择器之前这是最小可用入口（下一步换 `file_picker`）。
- **收件目录**：`configureTransferInbox(path)` 可配，默认系统临时目录下
  `devicemesh_inbox`；宿主应用启动时改成用户可见目录。
- 测试 11 条：40 KiB 文件经桩通道发出后**把每一片 base64 解回帧重新装配比对字节**、
  空文件、源缺失、对端离线、无通道、未授权不落盘、已授权收齐改名（含 `../../逃逸.bin`
  的清洗断言）、脏载荷丢弃、文件名清洗 3 条（路径/控制字符/超长、`prepare` 接续与
  脏 `.part` 清除）。

**边界**：现在传的是**路径手填 + 信令通道 + base64**，大文件吞吐受信令通道限制；
下一步做「二进制直连承载（64 KiB 片）+ 文件选择器 + 接收目录可配到下载目录」，
吞吐才算达标。

### 84. 传输体验收口：看得见收件目录，失败能重发

**问题**：§83 接通后有两个体验坑——用户不知道收下的文件去哪了；上行失败只能自己
重新去翻路径、重新填一遍。

**做法**：
- 文件页「Transfers」标题下多一行接收目录路径（`repository.transferInbox.path`，
  单行省略号截断），不再让人猜。
- 失败任务卡：当「方向 = 上传 + 有本机源路径」时给「重发」按钮，点开弹窗**预填原路径**，
  确认即重新发一次，不用重敲；下载方向不给重发（重发只对「本机有源文件」有意义）。
- 文案进双字典：`transferRetry`（重发 / Retry）。
- widget 测试补一条：断言接收目录路径上屏、上传失败任务出现「重发」、下载失败任务不出现。

**边界**：重发是「重新发一遍」（新任务 ID），不是从上次中断的偏移续传——跨进程续传
需要把 `.part` 与任务元数据持久化，留到二进制直连那一轮一起做。

### 85. 断点续传真正落地：传输前先问「你收到哪了」

**问题**：§84 结尾写明的边界——「重发」其实是重新发一遍，对端已有的 `.part` 被从
头覆盖或直接撞乱序报错，大文件一断就白传。根因是**发送端不知道对端收到哪了**。

**做法**：
- 新增两条信令：`fileProbe`（发送前问「这个任务你收了多少字节」）、
  `fileProgress`（对端答「已收 N 字节」）。`MeshMessageKind` 里成对注册。
- 发送侧 `_probeResumeOffset(peerId, taskId, name, total)`：登记一个 `Completer<int>`
  以 `taskId` 为键，发探测帧，**400 ms 超时兜底**（旧版本对端不回、通道忙都不会
  把传输卡死），拿到的偏移夹到 `[0, total]` 后作为 `FileChunkSender.startOffset`。
  于是首片偏移直接从中断处开始，前面的字节一个都不重发。
- 偏移 ≥ 总长时不再发任何分片，直接把任务判 `done`：对端已经收全了，只是还没改名。
- 接收侧 `handleFileProbe`：按本机 `.part` 长度作答；若 `.part` 已等于总长，
  当场改名成正式文件、写一条 `done` 任务、回报「收满」，让对端别再发一遍。
- 接收侧建新 sink 时先 `prepare(totalSize:)` 接上已有 `.part` 长度（`resumeFrom`），
  **避免探测超时那一路把半截数据覆盖掉**。
- 乱序分支不再只是报错：把 `receivedBytes` 用 `fileProgress` 回给对端，下次重发
  就能接上真实进度。
- 权限：探测与应答都过 `fileCopy` 权限，未授权不回话、不暴露目录状态。
- 测试 6 条：对端报 8 KiB → 首片偏移 8192 且覆盖字节数正好等于 `total - 8192`；
  对端不回话 → 超时后从 0 发；对端报满 → 判完成且零分片；`.part` 有 16 KiB 时回报
  真实长度；`.part` 等于总长 → 改名并回报收满；无权限 → 谢绝且不泄露。

**边界**：续传仍以「任务 ID 相同」为前提——同一文件重新选一次会生成新 ID、新 `.part`，
不复用旧进度；跨进程续传（杀进程重启后接着收）要等任务元数据落盘那一轮。

### 86. UI 全面自查：不许「大容器装少内容」

**问题**：用户点出三类具体病灶——卡片被固定宽高比拉平成大空盒、浮动面板拉满整屏却没内容、
弹窗/占位用固定宽高导致窄屏溢出或长文案截断。

**全项目扫描口径**：`grep` 全部 `height:` / `width:` / `minHeight` / `maxHeight` /
`ConstrainedBox` / `AspectRatio` / `childAspectRatio` / `GridView` / `Spacer` / `Expanded`，
逐条判定「这是画布、图标盒，还是单纯在填屏」。结论：绝大多数 `SizedBox(width/height: 6–14)`
是间距（保留），真正需要改的是六处。

**改动**：
- 新增 `ds_ui/lib/adaptive_grid.dart`：`AdaptiveGrid` + 纯函数 `columnsFor`。
  `Wrap` 布局、按可用宽度算格宽、**高度取内容**；宽度不足时逐列下调，最少一列；
  宽度未知（无界）时退纵排且不 `stretch`（避免无界宽下断言）。导出进 `ds_ui.dart`。
- 概览指标区：`GridView.count` + `childAspectRatio: info.tightHeight ? 1.15 : 1.3` →
  `AdaptiveGrid(columns: mainColumns)`。矮卡不再被拉成大方块，多行卡也不会溢出。
- 触控板右侧动作抽屉：去掉 `bottom: 80` 拉满，改 `top + width` + `maxHeight` 上限，
  内容少时面板就矮。
- 声音输出弹窗：`SizedBox(width: 360)` → `ConstrainedBox(maxWidth: 360)`。
- 外设「等待首帧」占位：固定 56 高 → `minHeight: 56` + 内边距 + 居中换行。
- 概览侧栏：`300` → `(窗口宽 × 0.34).clamp(280, 380)`。
- 复核保留项：`ds_toggle` 30、`display_tile`/`process_tile` 38 图标盒、`media_control_bar`
  22 转圈、`trend_chart` 64 画布、`peripheral_card` 预览 `ConstrainedBox(maxHeight: 260)`
  + `AspectRatio`——都是内容本身决定或物理固定，不动。

**测试**：`adaptive_grid_test.dart` 8 条（列数纯函数 4 组边界、格宽均分、
矮格不被高格拉满、换行总高、无界宽退纵排、空列表）；
概览页新增 1 条（断言 `AdaptiveGrid` 在场、`GridView` 不在场、同排卡片高度各不相同）；
触控板新增 2 条（横屏动作抽屉展开后高度 < 360 且宽 280、竖屏可滚不溢出）。

### 87. 文件选择器落地：不再手填路径

**问题**：§83–85 的发送入口一直是「手填完整路径」——路径靠背、打错就发不出去，
本质上是开发自测入口，不是给用户用的。

**做法**：
- 依赖 `file_selector ^1.1.0`（Flutter 官方多端实现：Android / Windows 都有），
  加在 `ds_app`，由端壳继承；`flutter pub get` 后 Windows 侧
  `generated_plugin_registrant.cc` / `generated_plugins.cmake` 自动补上注册。
- 新增 `packages/ds_app/lib/files/local_file_picker.dart`：`LocalFilePicker.pick()`
  包一层 `selector.openFile()`，加 `override` 静态接缝供测试与无实现端替换；
  平台缺实现端时**原样抛出**，由界面决定退化，不在这一层偷偷吞掉。
- 文件页「发送本机文件」改为：先弹系统选择器 → 选中即发；用户取消就静默返回；
  抛异常（缺插件 / 平台不支持）则退化成原来的「填路径」弹窗。
- 发送逻辑抽成 `_sendPath(context, path)`，与「重发」（预填路径）共用一条链路。
- 加 `FilesPage.sendFile` 注入点（默认 `repository.sendFileToPeer`）：widget 测试
  不必碰真实磁盘 I/O——`testWidgets` 跑在 fake-async 里，真实 `RandomAccessFile`
  的完成回调不会被泵出去，会把测试挂死。**这是本轮踩到并绕开的坑。**

**测试** 4 条：选中后直接发且不弹路径框；取消则不发不提示；缺实现端退化成填路径
且填完照常发；未选对端先提示选设备、且不调用选择器。

**边界**：选择器只选"一个文件"，多选与整目录发送未做；选中的是内容 URI 的平台
（Android SAF 的 `content://`）目前拿到的是 `file_selector` 给的缓存路径，超大文件
会被拷一份到缓存目录——这一点在台账里如实记着，后续要改成流式读取。

### 89. 文件传输走独立 TCP 直连：64 KiB 一片，不再挤信令通道

**问题**：§83–87 的分片一直搭在信令通道上——base64 之后单片只能给 8 KiB，
每片还要走一遍 JSON 信封，传一个 100 MB 的文件要切一万多片，速度被信令通道
的往返节奏锁死。播放/控制信令也会被文件流量挤在后面。

**做法**（新链路只换"运载"，分片语义与校验完全不动）：
- 新增 `packages/ds_control/lib/file_tcp_link.dart`：`FileTcpLink` 用「4 字节大端长度
  前缀 + 原始分片帧」的定界协议，`connect` / `fromSocket` / `frames` / `sendFrame` /
  `close`；半包留缓冲、粘包按边界拆；空帧与超长帧在发送侧直接拒绝；`maxFrameBytes`
  默认 4 MiB，防止伪造长度前缀把内存吃掉；`close()` 先 flush 再 destroy，避免末尾
  分片丢在发送缓冲里。
- 仓库侧新增 `fileTcpPort = 37024`、`fileServerBinder` 注入点（真机 `ServerSocket.bind`
  `anyIPv4` + `shared: true`，与媒体端口同样的复用姿势，测试注入随机端口）。
- **受理声明**：`fileProbe` 应答时把 `tcpPort` 一起回给对端，同时在 `_fileClaims` 里
  登记 `taskId → {peerId, name, totalBytes}`（TTL 10 分钟）。入站连接只有读到已声明
  的 `taskId` 才落盘；没声明过的连接不建任务卡、不写一个字节，直接断开。
- 发送侧：探测拿到端口就直连（3 s 超时），成功则 `chunkBytes = 64 KiB` 走
  `sendFrame`；连不上就**回落**信令 base64 分片，任务不判死。发完先 `close()` 再等
  对端 `fileProgress{done: true}` 回执（6 s），回执到了才算 `done`，超时如实标
  `failed` + 「对端未确认收齐，可重发续传」——不伪造成功。
- 接收侧：`handleInboundFileChunk` 与 TCP 路共用一套 `_ingestChunkFrame`，校验、
  `.part` 落盘、`fileProgress` 回执只有一份实现，两条路不会走偏。

**踩到的坑（值得记）**：
- **入站分片必须串行落盘**。第一版直接在 `listen` 里 `await _ingestChunkFrame`，
  Dart 的异步回调是并发执行的：600 KiB 的第 3 片还没写完，第 4 片就进来了，
  追加写偏移对不上 → `StateError`，接收端只落了 2 片（131072 字节）就作废，
  发送端等 6 s 回执超时判失败。改成一条 `Future` 链把每帧排队（帧序即落盘序），
  `onDone` 也排在同一条链后面再收尾，问题消失。
- **测试桥接里的 `from` 必须是发送方自己**。第一版把 `sendTo(peerId)` 的**目标**
  当成 `from` 转发，接收端查权限时找不到这个 ID，`handleFileProbe` 静默返回，
  探测 400 ms 超时后回落信令——现象是"文件传完了但收件箱是空的"。桥接改成
  「每侧持有对端仓库引用，投递时 `from` 用自己的 ID」后正常。
- `PeerDevice` 的可达地址在 `PeerDevice.address`（`DeviceInfo` 没有这个字段），
  端到端测试里给对端指定地址要写在 `PeerSession.device` 那一层。

**测试**：`file_tcp_link_test.dart` 5 条（70000 字节单帧往返、连续 5 帧粘包顺序、
超长/空帧被挡、已关闭拒发、连不上抛 `SocketException`）；`file_tcp_e2e_test.dart`
2 条端到端——①600 KiB + 7 字节走 TCP：信令通道里**没有**任何 `fileChunk`，
收件箱拿到逐字节一致的文件且无 `.part` 残留；②对端监听起不来时回落信令分片，
文件照样落到收件箱。原有断点续传 6 条 + 传输接线 11 条回归全绿。

**仍欠**：多选与整目录发送、Android SAF `content://` 流式读取、接收目录配到用户
可见的下载目录，以及真机（同网段 Windows ↔ Android）实测吞吐。

### 90. 文件多选：一次挑几个，按顺序全发出去

**问题**：§87 的文件选择器只支持单选。要传三张截图就得点三次按钮、走三次选择器，
每一轮都要重新选目录。

**做法**：
- `LocalFilePicker` 增加 `overrideMany` 接缝与 `pickMany()`：内部走 `selector.openFiles()`
  （官方多选入口，Android/Windows 原生对话框都支持）；单选接缝存在时把它当
  "只选了一个"用，老调用方与老测试不用改。
- 文件页 `_pickLocalFile` 改为拿列表：空列表＝用户取消，静默返回；一个文件走原
  单选链路；多个文件进 `_sendPaths`。
- `_sendPaths` **串行**逐个发同一套分片 + CRC + 续传链路，而不是并发：并发的多份
  文件会在接收侧抢同一个装配偏移，任务卡金额也难对齐；串行还能让进度一项一项往
  前走。结束后按结果提示：全部发出 → 「已开始发送（N 个文件）」；有读不到的 →
  「已开始发送 N 个，M 个读取失败」——不把部分失败说成全部成功。

**测试** 3 条：多选两个文件按序发出且提示带数量；多选里混了读不到的路径时如实报
失败个数；多选取消（空列表）什么都不发。原有 4 条单选用例不变，仍在绿。

**仍欠**：整目录批量发送（要处理子目录结构与同名冲突）、Android SAF `content://`
流式读取、接收目录配到用户可见的下载目录。

### 91. 传输卡说清「走的哪条链路、跑多快」

**问题**：§89 之后同一份文件可能走 TCP 直连，也可能回落信令分片，界面上看不出
区别；用户只能凭"快 / 慢"猜，出了问题也无法判断是不是回落导致的。

**做法**：
- `ds_protocol` 给 `FileTransferTask` 增 `TransferCarrier`（`unknown` / `directTcp` /
  `signaling`）与 `averageBytesPerSecond`：承载方式序列化进 JSON，未知名与旧版
  本对端一律回落 `unknown`（不抛、不瞎猜）；平均速率只在"有起止时间 + 有字节数"
  时给出，运行中与零字节返回 `null`。
- 仓库发送侧在确定链路后立刻把 `carrier` 落到任务上；接收侧 `_ingestChunkFrame`
  按来源标注（TCP accept 传 `directTcp`，信令 base64 路是 `signaling`），完成/失败
  的卡片也保留这个标注。
- 文件页任务卡：文件名右侧一个圆角小标（直连 TCP / 信令分片，`unknown` 不显示），
  元信息行末尾补平均速率 `x MB/s`。用平均而不是瞬时：卡片是静态渲染，跳动的数字
  反而更容易让人误判卡住。

**测试**：协议侧 2 条（承载方式三态往返 + 旧 JSON / 脏枚举回落；平均速率四组边界：
正常、运行中、零字节、耗时为零）；界面侧 1 条（直连任务显示「直连 TCP」与
「2.0 MB/s」，未知链路不显示标）。

### 92. 接收目录可选：文件落到用户自己认得的文件夹

**问题**：收件箱一直挂在系统临时目录（`devicemesh_inbox`）下，文件页虽然把路径
印出来了，但用户从"资源管理器 / 文件管理"里根本找过去；临时目录还可能被系统
清理，传完过几天就没了。

**做法**：
- `AppSettings` 增 `transferInboxPath`（绝对路径，空串＝系统默认收件箱），进
  `copyWith` / `toJson` / `fromJson`；旧配置没有这个键回落空串，脏值（非字符串）
  同样回落空串，不抛。
- 仓库在构造时与 `updateSettings` 时都调一次 `configureTransferInbox`——改设置
  当场生效，不用重启。
- 设置页新增「接收文件保存到」面板：显示当前目录（空则写明"默认收件箱（系统
  临时目录下）"）；「选择目录」调系统目录选择器（`file_selector` 的
  `getDirectoryPath`，包在新增的 `LocalFolderPicker` 里，带 `override` 接缝）；
  已设过目录时给「恢复默认」把它清回空串。平台打不开选择器时提示
  「当前平台打不开目录选择器」，不改设置、不假装成功。

**测试**：协议 1 条（设置往返带上新字段、旧 JSON 与脏值回落空串、`copyWith` 生效）；
设置页 2 条（选目录 → 设置与 `transferInbox.path` 同时立刻变；平台无实现端 →
提示且设置不变）。两条都按真机结构用 `ListenableBuilder` 包住页面，验证"改完
立刻重建"，而不是只看内存值。

**仍欠**：Android 上 SAF 目录（`content://`）不能直接当 `Directory` 用，选到这类
目录需要走 DocumentsContract 建树；「打开所在文件夹」按钮在两端也还没有。

### 93. 剪贴板双向同步真落地：两端自动上行 + 对端内容真写进本机

**问题**：`clipboardSync` 开关此前只做了两件半事——手动「推送本机剪贴板」能发出去，
收到对端的内容只进收件箱列表里躺着；本机复制的东西不会自动同步，收件箱里的文本
也没法直接粘。开关挂在界面上，但真正"两边剪贴板一样"这件事没发生。

**做法**（Windows C++ 侧车 / Android Kotlin / Dart 三层各补一半）：

- Windows 侧车：`WriteClipboard`（`OpenClipboard` 失败重试 5×20 ms，
  `EmptyClipboard` + `GlobalAlloc(GMEM_MOVEABLE)` + `SetClipboardData(CF_UNICODETEXT)`，
  handle 交出所有权后置空防重复释放）与 `StartClipboardWatch`/`ClipboardLoop`——
  每 400 ms 比对 `GetClipboardSequenceNumber`，变了就读文本经 `onClipboardChanged`
  上行；只推文本，图片 / 文件丢弃（协议没有二进制剪贴板）。写成功后把序列号同步成
  自己写的那一版，避免"自己写的被当成用户刚复制"弹回对端。监听用序列号轮询而不是
  `WM_CLIPBOARDUPDATE`：侧车没有自己的窗口，挂个隐藏窗口只为一条通知不值当。
- Android：`setClipboard` / `clipboardWatch` 两个方法，监听走
  `ClipboardManager.addPrimaryClipChangedListener`，回调在 UI 线程
  `channel.invokeMethod("onClipboardChanged", ...)`。Android 10+ 后台读剪贴板受限，
  代码注释与文档都写明"后台期间可能收不到变化，属系统限制，不做绕过"。
- Dart 仓库：`writeLocalClipboard`（空文本直接 false，不清剪贴板）、
  `bootstrapClipboardSync`（启动挂一次）、`_applyClipboardWatch`（设置变更当场生效）、
  `handleNativeClipboardChanged`（开关关 / 空白 / 与上次相同都不推，对端没授
  `clipboardSync` 也不推）、`_handleClipboard` 收到即 `writeLocalClipboard` 落本机。
  两端共用一个 `_lastClipboardText` 做回声抑制：不抑制的话两端会来回把同一条内容
  推给对方，剪贴板一直跳。
- 顺带修 bug：`readDiagnosticEnv()` 在拿到原生返回值后紧跟一句 `return null;`，
  导致诊断日志里的「原生环境」永远为空——现在按 `Map<Object?, Object?> → Map<String, dynamic>`
  真实返回。
- 诊断暗门补两条探针：`clipboard.text`（读过文本 ok 并给字节数 / empty + 原因）、
  `clipboard.watch`（监听线程跑着 ok / 未启动 empty + 「同步开关关闭」）。

**测试**：新增 `clipboard_sync_test.dart` 6 条——写入成功 / 原生拒绝 / 无回值都不假报；
原生上行去重、无权限对端不推、开关关闭不推；入站内容真调 `setClipboard` 且随后
同文本不再反弹；开关关闭只入库不写本机；启动与设置变更都调 `clipboardWatch`
且参数跟开关走。

**仍欠**：剪贴板图片 / 富文本（协议只有纯文本）；Android 后台剪贴板变化（系统限制）；
iOS / macOS 端。

### 94. 发送整个文件夹：递归展开 + 拍平命名，不动一条协议字段

**问题**：文件发送只能一个文件一个文件挑；用户想把「手机里某次拍摄的整个目录」
发到电脑，得手动选几十次。

**做法**：
- 新增 `FolderSendPlan`（`packages/ds_app/lib/files/folder_send_plan.dart`）：
  `build(rootPath)` 递归列目录，符号链接一律不跟（防指回父目录死循环），读不到
  的项计入 `skippedCount`，默认上限 500 个 / 1 GiB，超出置 `truncated` 而不是
  静默截短。
- 名字拍平：`photos` + `2024/a.jpg` → `photos_2024_a.jpg`。为什么必须自己拍平：
  接收端 `sanitizeIncomingName` 只取最后一段文件名（对端名字不允许决定落哪个
  目录），若保留 `/` 前缀反而会被砍掉、不同子目录的同名文件互相覆盖。超长名
  截中段、保留扩展名。
- 仓库 `sendFileToPeer` 增可选 `remoteName`，目录发送把拍平后的名字传下去，单文件
  发送行为不变。
- 文件页「传输」标题右侧加「发送文件夹」（与「发送本机文件」并排成 `Wrap`，
  窄屏自动换行，不挤成一行小字）；空目录 / 取消 / 平台无选择器三种情况分别给
  「里没有可发送的文件」/ 静默 / 「当前平台打不开目录选择器」，发送结果提示
  带上跳过数与是否达上限。

**测试**：`folder_send_plan_test.dart` 8 条（递归展开与拍平、目录不存在与空目录、
符号链接跳过计数、数量上限、体积上限、拍平名经接收端清洗后不被改变、超长名截断、
`remoteName` 语义）；`folder_send_page_test.dart` 5 条（逐个发出且名字用 remoteName、
空目录提示、取消静默、跳过与截断如实提示、选择器不可用提示）。

**坑**：widget 测试跑在 fake-async 下，测试体内真实磁盘 I/O 的完成回调不会被 pump
推出去，会挂死。因此目录扫描与发送在页面里都留了注入接缝（`scanFolder` /
`sendNamed`），真实递归行为放到纯 Dart 测试里跑。

**仍欠**：接收端保留目录层级（要在收件箱里建子目录，涉及路径穿越防护重做）；
目录内按大小排序 / 分批并发。

### 95. 收到的文件一键「打开」：Windows 定位、Android 走 FileProvider 授权

**问题**：文件页只把收件箱路径印在标题上，收完一个文件想去看看，得自己按路径
翻文件夹；Android 上应用私有目录别的应用根本读不到，翻也翻不到。

**做法**：
- 仓库 `openLocalPath(path)` → 原生 `openPath`；空路径不进原生，原生不回值当失败。
- Windows：`OpenInExplorer`（`GetFileAttributesW` 判断是文件还是目录）——文件走
  `explorer.exe /select,"路径"` 定位并选中，目录直接进；`ShellExecuteW` 返回值 ≤ 32
  视为失败（`shell32.lib` 已加进 `CMakeLists.txt`）。
- Android：收到的文件在应用私有 cache 里，先把 `File` 换成
  `FileProvider.getUriForFile(...,"${packageName}.meshfiles",...)`，再
  `ACTION_VIEW` + `FLAG_GRANT_READ_URI_PERMISSION` 起 chooser；MIME 按扩展名常见几类
  映射，其余 `*/*`。manifest 新增 `androidx.core.content.FileProvider` 与
  `res/xml/mesh_file_paths.xml`（只开 cache / files / external-files，不放全盘）。
- 文件夹在 Android 上没有「用别的应用打开某个私有目录」的通用入口，如实返回
  false；界面收到失败就提示「这台设备上没有能打开它的应用」，不假装打开了。
- 文件页：下载完成且有本地路径的任务卡新增「打开」按钮（只在 done 且方向为
  download 时出现，避免给上传任务一个点了没用处的按钮）。

**测试**：`open_path_test.dart` 2 条（路径原样透传、true/false 如实透出、空路径与
无桥不进原生）；`open_path_page_test.dart` 2 条（点「打开」发出正确方法名与路径且
不弹提示；原生回 false 时弹「没有能打开它的应用」）。

**仍欠**：Android 「打开所在文件夹」——需要 DocumentsContract 建树 URI，等接收目录
支持 SAF 后一起做；macOS/Linux 端 `openPath`。

### 96. 文件夹发送保留目录层级：`relPath` 字段 + 收件箱内建子目录

**问题**：第 94 段把目录拍平成 `photos_2024_b.jpg`，不丢文件但丢结构；用户收到
一堆带前缀的文件，还得自己重排。

**做法**：
- 协议层加可选字段 `relPath`（`fileProbe` 与 `fileChunk` 都带），值形如
  `photos/2024/b.jpg`。**`name` 仍然发拍平名**——旧版本对端忽略 `relPath`，
  靠拍平名也不会互相覆盖；新版本优先按 `relPath` 落盘。这样升级是单向兼容的。
- `InboundFileSink` 增 `relativePath`：逐段清洗（`..`、空段、含 `:` 的盘符 / ADS
  全丢）、限深 4 层目录 + 文件名，实际落点 = 收件箱根 + `safeDirs` + `safeName`；
  `safeName` 取相对路径最后一段，于是得到「收件箱/photos/2024/b.jpg」，而不是
  把拍平长名再塞进子目录。相对路径为空时行为与旧版完全一致（平铺）。
- `prepare()` 改成在 `targetDirectory` 上建目录（含子目录），`.part` 与续传逻辑
  不变：仍然按 `finalPath + ".part"` 找半截文件。
- 仓库两侧都接线：发送侧 `sendFileToPeer(..., remoteRelPath:)` 把 `relPath` 放进
  probe 与分片；接收侧 `handleFileProbe` / `handleInboundFileChunk` 解析它，
  `_InboundFileClaim` 记住它，TCP 直连受理时用同一份落盘计划。
- 文件页发送目录时同时给 `remoteName`（拍平名）与 `relativePath`（保留层级），
  两个字段各服务新旧对端。

**测试**：`relative_path_sink_test.dart` 7 条（子目录落盘与 `safeName` 取末段、路径
穿越段丢弃、`C:\...` 盘符削成相对段、限深 4 层保留文件名、空相对路径回落平铺、
仓库入站保留层级并写进任务 `remotePath`、probe 帧带 `relPath` 且不传时不含该键）。
全部 359 条 ds_app 测试与七处 analyze 仍为绿。

**仍欠**：`relPath` 里目录名重名时的合并策略（目前直接复用同名目录，符合直觉）；
Android SAF 接收目录（`content://`）下的子目录创建。

### 97. 传输可取消 + 已完成记录可清理

**问题**：传大文件时点错了、或对面不接，只能眼巴巴看它跑完；跑完的几十条历史
记录也只能一条条挂着，把列表越撑越长。

**做法**：
- 仓库层加 `Set<String> _cancelRequested`，`cancelTransfer(taskId)` 只在任务处于
  `transferring` / `queued` 时把 id 记进去并返回 true（已结束、不存在返回 false，
  界面据此区分「真的取消了」和「已经来不及了」）。
- `FileChunkSender.send` 的 `shouldCancel` 回调接上这个集合：**只在分片边界生效**，
  半片不切，已落盘的字节全部保留——所以取消后再发一次，`probe` 拿到的偏移就是
  断点，天然续传。
- 取消标记是**一次性**的：`finally` 里 `_cancelRequested.remove(taskId)`。否则同一个
  taskId 重发会在开局第一片就被取消（这个坑实测踩到过）。
- 收尾状态按 `canceledEarly = sent < total` 判断：发完了才是 `done`，中途停的就是
  `canceled`——避免「取消晚了一拍，其实已经传完」却报成取消。
- 两处信令路径（TCP 直连与信令分片）共用同一套收尾逻辑。
- `FileTransferStore.clearFinishedTransfers()` 只删 `done` / `failed` / `canceled`，
  返回删掉的条数；仓库转发并在 `removed > 0` 时 `notifyListeners()`（漏了这个通知，
  界面就看不到列表变短）。
- 界面：传输卡在「正在传 + 上传」时给「取消」按钮，顶部在存在已结束任务时给
  「清理已完成」，都用 SnackBar 回执条数。

**测试**：`transfer_cancel_test.dart` 5 条（取消停在分片边界且已发字节保留、取消后
重发能接上、已结束不可取消、清理只删结束项、清理不动收件箱文件），
`transfer_cancel_page_test.dart` 3 条（按钮出现条件与点击回执）。ds_app 367 条、
ds_control 270、ds_protocol 172、ds_ui 86 全绿，七处 analyze 0 issue。

**测试踩坑（写下来免得再踩）**：`FileChunkSender` 的进度回调按 256 KiB 节流，小文件
只有最后一帧才有 `transferredBytes > 0`——「等进度再取消」实际等到了任务结束。
可靠信号是自建慢速通道并数 `sent` 里 `fileChunk` 的条数。

**仍欠**：下载侧（接收中）不提供取消（取消需要通知对端停发，协议还缺一个
`fileCancel` 帧）；断点续传的偏移校验只有长度与 mtime，没有内容摘要。

### 98. 下载方向也能取消：新增 `fileCancel` 帧

**问题**：第 97 段只让「正在发」的那条能取消。对方发来 3 GB、你不想要了，只能
眼睁睁看它把空间占完——因为本地停手没用，对端还会一直发。

**做法**：
- 新消息种类 `MeshMessageKind.fileCancel`（载荷 `{taskId}`），接收端发给发送端。
  发送端收到就把它记进 `_cancelRequested`，发送循环在下一个分片边界停手，
  和「本机点取消」走完全同一条路径，不复制两套停止逻辑。
- 接收端取消：`cancelTransfer` 按 `direction` 分流。下载方向做的事是
  「记 `_canceledInbound`（丢弃后续飘来的分片，别把任务从 canceled 复活）→
  关写句柄保留 `.part`（`sink.abort()` 本身就不删半截文件，正好复用）→
  本地落 `canceled` → 回发 `fileCancel`」。
- 记住「这条任务是谁发来的」用一个 `taskId → peerId` 表（`_inboundPeer`），
  收齐时清掉；不认识来源就不发帧（例如本地自建的桩任务），不会朝错的人发。
- `_canceledInbound` 用插入序裁剪到 256 条，长跑的进程也不会无限涨；重发是
  新 taskId，所以旧 id 留不发霉。
- 界面那条「取消」按钮从「正在传 + 上传」放宽到「正在传」，两个方向都能点。

**测试**：`transfer_cancel_download_test.dart` 4 条（下载中取消：状态落 canceled、
回发的帧带对端 id 与 taskId、已收字节保留、晚到的分片不复活任务且 `.part` 在；
对端叫停后发送侧停在边界；已结束的下载不可取消；不存在的任务返回 false），
`transfer_cancel_page_test.dart` 新增 1 条（下载中的任务也有「取消」且点了真落
canceled）。ds_app 372 条、ds_control 270 全绿。

**仍欠**：取消不代表对端一定收到（帧丢了它就继续发到收齐，本地丢弃、不会写坏
文件）；TCP 直连链路上的取消要等当前帧发完才生效，没有做「立即断链」。

### 99. 传输历史落盘：重启后还记得上次传了什么

**问题**：任务列表只在内存里，关掉软件就一片空白。用户传完 200 MB 想确认「到底
发出去没有」，得靠记忆。

**做法**：
- `TransferHistoryStore`（`file_transfer/transfer_history.dart`）：读写口子做成
  两个闭包，默认落 SharedPreferences（键 `transfer_history`），测试里换成内存
  实现——不新增依赖、不引入 path_provider。
- **只存已结束的任务**（done / failed / canceled）。正在传的那半截靠的是内存里的
  写句柄与对端会话，重启后早已失效；把它当「正在传」摆出来只会骗人。`.part` 还在
  磁盘上，重发时 `fileProbe` 照样续传。
- 写入规格：同 `taskId` 去重、按结束时间倒序、截到 50 条；脏条目（缺 taskId、
  状态非法）逐条跳过；JSON 坏掉、不是列表、空串统统回落空列表，绝不把异常抛给
  启动流程。
- 仓库侧：构造时 `_restoreTransferHistory()` 把历史读回内存，**只补「还没有同 id
  任务」的条目**，不覆盖本次会话的实时状态（同一任务刚好在传，以实时为准）；
  之后每次 `upsertTransfer` 攒 600 ms 落一次盘（传输收尾会连发好几条 upsert，
  不防抖就是每帧写磁盘）；`clearFinishedTransfers` 立刻写空，因为清理是用户明确
  的动作，进程随时可能被杀。
- 两个 App 入口都注入了 `TransferHistoryStore()`；不注入时完全退回纯内存（测试与
  轻量宿主不该被强制写盘）。

**测试**：`transfer_history_test.dart` 9 条（只存结束项、倒序去重截断、损坏内容
回落空表、脏条目跳过、写失败不冒泡、启动读回不重复、防抖落盘不含未结束项、
清理立刻落盘、未注入时不排定时器）。ds_app 389 条全绿，七处 analyze 0 issue。

**仍欠**：历史目前只有任务条目本身（不含速率曲线）；跨设备「两边历史互相同步」
没做——各存各的，避免互相污染。

### 100. 取消立刻生效：直连 TCP 上传直接断链

**问题**：第 97 段的取消只在「分片边界」生效。可直连 TCP 上一次写可能要等好几秒
（对端读得慢、链路拥塞、缓冲灌满），用户点了取消，界面还停在「正在传」——
看起来像没反应。

**做法**：
- `FileTcpLink.abort()`：**不刷缓冲**直接 `destroy`，阻塞中的 `sendFrame` 立刻抛错。
  与 `close()` 分开是有意的——`close()` 要先把缓冲刷给对端（正常收尾不能丢尾片），
  取消则相反，越快越好，反正这一趟已经作废。
- 仓库维护 `taskId → 出站链路` 表：取消时把它摘出来 `abort()`，`finally` 与
  `dispose` 兜底清理，不留悬挂 socket。
- 收尾判断区分「用户取消」与「真的出错」：`catch` 里看 `_cancelRequested`，
  命中就落 `canceled` 且 `error` 留空——取消不是故障，不该给用户看红字报错。
- 断链后已发字节照旧保留，重发仍是续传（`fileProbe` 走同一套）。

**测试**：`transfer_cancel_tcp_test.dart` 1 条真实回环 socket 用例（8 MiB 源文件、
假对端只接受连接不读数据、缓冲区灌满后取消），断言：任务落 `canceled`、
`error` 为空、从点取消到任务收尾 < 2 秒（连跑三遍稳定通过）。
ds_app 390 条、ds_control 270 条全绿，七处 analyze 0 issue。

**仍欠**：接收侧取消时若正卡在 `.part` 的磁盘写上，收尾要等那次写返回（秒级）。

### 101. 接收端写不进去时如实报失败，并把「写不进去」告诉发送端

**问题**：分片落盘只有一个 `on StateError`（偏移不连续）。磁盘写满、`.part` 被占、
权限不足这类 `FileSystemException` 会**直接冒成未处理异步异常**——用户看不到任何
任务状态变化，发送端还在一路白发，收件箱里只剩一个半截 `.part`。

**做法**：
- 落盘分支的 catch 从 `on StateError` 放宽到全捕获：偏移不连续、IO 失败都按
  「本次传输作废」处理——关句柄（关不掉也不阻塞状态）、任务落 `failed` 并带
  真实错误文案，**不再往上层抛未处理异常**。
- 同一条任务不再重建会话：把 taskId 记进 `_canceledInbound`，后续分片直接丢弃，
  免得在坏状态上反复重试、把磁盘问题放大成刷屏。
- 回发 `fileCancel` 带 `reason: 'writeFailed'`：发送端在下一个分片边界收手，
  并把**本机**任务落 `failed`（文案「对端写入失败（磁盘满或权限不足），可重发续传」）
  而不是「已取消」——取消是用户意愿，写失败是要用户去清空间的故障，两者不能混。
- 普通取消（无 `reason`）仍落 `canceled` 且不带错误文案。

**测试**：`transfer_write_failure_test.dart` 3 条（把 `.part` 位置占成目录制造写失败：
任务落 failed 且错误不为空、回发的帧带 `reason=writeFailed`、后续分片不重建会话、
不抛异常；发送端收到 writeFailed 时落 failed 且文案含「对端写入失败」；无 reason 的
取消仍落 canceled 且无错误文案）。ds_app 393 条全绿，七处 analyze 0 issue。

**仍欠**：失败原因目前只有一句通用文案，没有区分 `ENOSPC` 与 `EACCES`。

### 102. 写入失败细分原因 + 取消期间的落盘竞态

**问题**：第 101 段只会报一句「对端写入失败（磁盘满或权限不足）」。用户不知道该清
空间还是该换目录。另有一个竞态：某片正在 `sink.accept` 时用户点了取消，那片写完
之后仍会 `upsertTransfer(transferring)`，把 `canceled` 又改回去。

**做法**：
- `classifyWriteFailure`（`file_transfer/transfer_failure.dart`）只看
  `FileSystemException.osError.errorCode`，不猜文案：POSIX `ENOSPC=28`、
  Windows `ERROR_DISK_FULL=112` / `ERROR_HANDLE_DISK_FULL=39` 归「空间不足」；
  POSIX `EACCES=13` / `EPERM=1`、Windows `ERROR_ACCESS_DENIED=5` 归「没权限」；
  其余归「未知」。
- 两套文案分开：本机任务写「磁盘空间不足，写入失败（清出空间后可重发续传）」；
  发送端看到的是「对端磁盘空间不足…」，因为它看到的是别人的故障。
- `fileCancel` 载荷加 `detail`（`noSpace` / `noPermission` / `writeFailed`）；
  发送端按 `reason + detail` 翻译成本机文案，**旧对端只带 reason 也能读**。
- 竞态修法：`await sink.accept(frame)` 之后再判一次 `_canceledInbound`，
  命中就 return，不再写状态——取消是终态，不能被一次在途的落盘改回去。

**测试**：`transfer_failure_reason_test.dart` 5 条（三类错误码归类、未知回落、
文案与协议码对应、旧版本兼容），`transfer_write_failure_test.dart` 加 1 条真权限
用例（`chmod 500` 收件目录 → 报「没权限」且回传 `detail=noPermission`；若容器以
root 运行则跳过断言不硬判）。ds_app 399 条全绿，七处 analyze 0 issue。

**仍欠**：磁盘满只在单测层面覆盖（造不出真满盘的容器盘）。

### 103. 安装包分发落地：`release` 流水线 + v0.3.0 正式发版

**问题**：一直只有「Actions 里的 artifact」，90 天后过期，用户还得登录 GitHub 翻
流水线页面下载。这一步之前被记成「安装包签名分发未落地」。

**做法**：
- 新增 `.github/workflows/release.yml`，三个 job：
  - `android`：`flutter build apk --release --split-per-abi --build-name=<tag>`
    （版本号取自 tag，产物名与 Release 里显示的版本一致，不再是 pubspec 里那个
    固定值）；
  - `windows`：手动解压 Flutter SDK 构建 Release，再 `Compress-Archive` 成
    `device-mesh-windows-<ver>.zip`（绿色版，解压即跑）；
  - `publish`：`needs: [android, windows]`，`if: startsWith(github.ref, 'refs/tags/')`
  - `softprops/action-gh-release@v2` 挂四个文件（3 个 ABI APK + 1 个 Windows zip）。
- 触发面收窄：**只有打 tag 才发版**，`workflow_dispatch` 是干跑（构建验收、不发布），
  main 上的日常提交不会堆出一堆 Release。
- `permissions: contents: write` 只给这个文件，其余流水线保持默认最小权限。
- README 顶部加「下载安装」表，直接给四个 download 链接；正文写明 APK 用 Flutter
  默认调试签名、上架需换 keystore，Windows 版要求 Win10 1809+。

**验证**：
- 手动 dispatch 干跑一次 → `release` run `#53070469270` **success**（两个包都构建出来）。
- `git tag v0.3.0 && git push origin v0.3.0` → run `#53071012764` **success**，
  Release `v0.3.0` 已发布，附件实测大小：
  `app-arm64-v8a-release.apk` 18.5 MB、`app-armeabi-v7a-release.apk` 16.4 MB、
  `app-x86_64-release.apk` 19.7 MB、`device-mesh-windows-0.3.0.zip` 12.3 MB。
- 同期 main 的三条流水线（analyze / build-android / build-desktop）在 `b8444c0`
  上仍全 success。

**仍欠**：真 release 签名（keystore 属于私钥，不进仓库也不进 CI 变量由我代持）；
Windows 安装器（NSIS/MSIX）没做，现在是绿色 zip；没有自动更新通道。

### 104. H.264 上行与入站解码：原生编解码在自己这边落地（不推给用户）

**问题（用户原话）**：「你一直说的原生，你直接就在 github 上完成编译，这些都是你
自己能够做到的，你不需要把问题丢给我」。之前每次提到 H.264 都把「装 VS / 回传
日志」推回给用户，属于把本该我做的基础工作外包。这一轮把整条链路写完：

- **Windows 编码（我做）**：`h264_encoder.{h,cpp}` 走 Media Foundation
  `CLSID_CMSH264EncoderMFT`：NV12 输入、CBR + 低延迟 + 无 B 帧、GOP 可配、
  `MF_MT_MPEG_SEQUENCE_HEADER` 的 SPS/PPS 拼到首个 IDR 前（否则 Android 端
  拿不到参数集只能黑屏）。非 Windows 平台保留桩实现，云端 g++ 也能编。
- **像素转换（云端可验证）**：`h264_pixel_convert.h` 提供 BGRA→NV12、
  NV12→BGRA 与「面积平均缩放后转 NV12」三件套，`tools/native/h264_pixel_convert_test.cpp`
  挂进 analyze 流水线用 g++ 真跑 14 条断言（纯黑 16 / 纯白 235 / 三原色分量方向 /
  行 padding / 奇数尺寸拒绝 / 往返误差 ≤8）。
- **Android 解码（我做）**：`H264FrameDecoder.kt`（MediaCodec + ImageReader
  YUV_420_888 → NV21 → JPEG）+ `H264ParameterSets.kt`（自带 SPS 解析出宽高，
  含防竞争字节剥离与裁剪计算），解出的 JPEG 交回 Dart 走原 `Image.memory` 渲染，
  渲染层零改动、不需要 Flutter Texture。
- **能力声明拆方向**：协议新增 `supportedVideoDecodeEncodings`（缺省回落
  `supportedVideoEncodings`，兼容旧版本），语义变成「能编」与「能解」分开声明。
  协商按方向取交集：source 看「本机能编 ∩ 对端能解」，sink 看「本机能解 ∩ 对端能编」。
- **逐帧编码标签**：`onVideoFrame` 升级为 `{data, codec, keyframe}`（旧裸字节仍
  按 MJPEG 兼容）。编码器运行中失灵时那一帧已经是 JPEG，Dart 立刻把通道出站标签
  改回 mjpeg——不会出现「会话说 h264、实际发 JPEG」的错解。
- **兜底与诚实**：编码器建不起来 / 中途失败 → 采集侧逐帧回落 JPEG 并写进
  `DesktopCaptureLastError` 与诊断探针 `video.h264.encode` / `video.h264.capture`；
  接收端连续 5 帧解码失败 → 停止尝试并落一条审计（`decodeUnsupported`），
  不再每帧抛异常刷屏，也不假装在放画面。

**测试**：`h264_pixel_convert_test`（g++ 14 条）、`video_h264_pipeline_test.dart` 13 条
（能力回落 / 双向声明 / 三个方向的协商 / 入站解码成功与阈值放弃 / 失败计数清零 /
出站标签改写 / H.264 不覆盖自预览）。ds_app 412、ds_protocol 172、ds_control 270、
ds_ui 86、ds_sensor 18、desktop 9、mobile 4、relay 42 全绿，七处 analyze 0 issue。

**仍欠**：Windows 侧 H.264 **解码**未接（`decodeH264` 探针如实报 false，Windows
收 H.264 仍走 MJPEG，等 Android 侧编码器落地后再补 MF `CLSID_CMSH264DecoderMFT`）；
Android 侧 H.264 **编码**未接（`encodeH264` 如实报 false）；摄像头通道仍走 JPEG
（编码器只接在桌面采集上）；Opus/AAC 仍未动。

### 105. H.264 补成四象限：手机上行编码 + 电脑入站解码，双向都不再只有 MJPEG

**问题**：第 104 段只通了「电脑编 → 手机解」。「手机推屏给电脑」和「电脑收 H.264」
两头还是空的，所以整条视频链路实际只能一个方向吃压缩，另一个方向回到 JPEG
（1080p 下每帧两三百 KB，无线扛不住）。

**做法**：
- **手机上行编码**（新 `H264FrameEncoder.kt`）：`MediaProjection → ImageReader
  (RGBA_8888)` 的画面在本机转 NV12 后喂硬编 `video/avc`。色度取 2×2 平均，
  系数与桌面侧 `BgraToNv12` 同一套 BT.601 limited range，两端颜色才对得上。
  优先 `COLOR_FormatYUV420SemiPlanar`（一次线性写），拿不到就退
  `COLOR_FormatYUV420Flexible`（按 `Image` 的 plane 跨距写）。
  参数集从 `outputFormat` 的 `csd-0/csd-1` 读；如果某个输出块里没有 SPS，
  就把参数集补在前面——否则对端 Media Foundation 拿不到参数集只能黑屏。
- **电脑入站解码**（新 `h264_decoder.{h,cpp}`）：`CLSID_CMSH264DecoderMFT`
  + `MF_TRANSFORM_ASYNC_UNLOCK`（硬解 MFT 多是异步的）+ `MF_LOW_LATENCY`
  + 真实时间戳（按发送端采集时间换算 REFERENCE_TIME，同毫秒多帧给最小步进，
  避免被当重复帧丢掉）。输出只接 NV12 / YV12，NV12 → BGRA → WIC JPEG，
  重压上限 1280 长边 / q65：手机预览区就这么大，再大是白烧带宽。
- **Annex-B 解析独立成可测件**（新 `h264_annexb.h`）：拆 NAL（3 / 4 字节起始码
  混用都认）、判 IDR、抽 SPS+PPS 并统一成 4 字节起始码。这段决定解码器建不建
  得起来，所以放进云端 g++ 测试（`tools/native/h264_annexb_test.cpp` 23 条断言），
  不靠「Windows 编过了」当结论。
- **解不出画面时主动求关键帧**：连续 2 帧解不出来就让对端立刻编一个 IDR，
  复用 `videoQualitySet` 的 `forceKeyFrame` 参数（不新增命令；老版本忽略多余
  参数，不会整条拒收）。每段失败最多求两次，连续失败到 5 帧才放弃并落审计——
  放弃之前先把「补关键帧能不能救」试完，而不是一断就黑屏。
- **按方向的能力声明继续生效**：现在 Windows 两份都声明（能编 + 能解），
  Android 也两份都声明，四个方向组合都自然落到 H.264；任一端探测不到就只声明
  MJPEG，界面上的开关跟着真实能力走，没有假开关。

**验证**：`h264_annexb_test` 23 条；`video_h264_pipeline_test.dart` 17 条
（新增：接收方向协商、失败求关键帧且最多两次、对端没声明命令时不发无谓往返、
成功一次后重新获得求关键帧机会）。ds_app 416、ds_protocol 172、ds_control 270、
ds_ui 86、ds_sensor 18、desktop 9、mobile 4、relay 42 全绿，七处 analyze 0 issue。

**仍欠**：Kotlin 编码器与 MSVC 解码器只在 CI 编译过，**真机观感（颜色、延迟、
CPU 占用）要用户实测**；摄像头通道仍固定 JPEG；Opus/AAC 未动；`video.h264`
在 Vulkan/D3D 硬解不可用的老机器上会落到软解，性能未做基准测试。

### 106. 摄像头通道接 H.264，与屏幕同一套编解码基建

屏幕那条线通了 H.264 之后，摄像头还死守 JPEG（1080p 一张 q60 大概 150~250KB，
10fps 就是 1.5~2.5MB/s），在 Wi-Fi 上会和屏幕抢带宽。这一轮把摄像头也接到同一套
编解码基建上，两端各自按协商结果选路：

- **桌面（C++ `camera_capture.cpp`）**：`CameraCaptureOptions` 新增
  `prefer_h264` / `h264_bitrate` / `h264_keyframe_interval`；采集线程内
  `EnsureEncoder()` 用 `mesh_video::FitWithin` 定目标尺寸（长边 ≤960 且偶数）
  后起 `H264Encoder`。`CopyAndEncode` 先试编码——**空包表示编码器还在攒延迟，
  不算失败**；真失败就 `DropEncoder` 掉并让这一帧走 JPEG 发出去，下一帧再尝试
  重建（MFT 偶发一次失败不该让画面永久掉成低清）。分辨率变化时重置编码器，
  否则画面会被拉花。
- **新增可热调的三个入口**：`SetCameraCaptureBitrate`（码率改了不硬改 MFT，
  改成「检测到不一致就重建编码器」，只丢一帧）、`RequestCameraKeyFrame`
  （编码器句柄只活在采集线程里，外部置位、线程在下一帧前落地）、
  `CameraCaptureH264Active`（诊断与回执读它，如实说「在用 / 回落原因」）。
- **手机（Kotlin `MainActivity.kt`）**：协商成 `h264` 且硬编可用 → 会话开
  `ImageFormat.YUV_420_888`（`pickYuvSize` 挑档并对齐偶数），帧交
  `H264FrameEncoder.encodeYuv420`（按 plane 的 `rowStride`/`pixelStride` 逐行取，
  越界回落中性 128）。否则沿用 `ImageFormat.JPEG` 由 HAL 直出。
- **编码器中途失灵必须重开会话**：摄像头会话的图像格式在 `ImageReader` 的
  Surface 上就定死了，改编码没法热切。`onFailure` 里把标签改成 `mjpeg`、
  `restartCameraInJpeg(spec)` 重开一次 JPEG 会话（`cameraFallbackRestart` 防重入），
  宁可变低清也不黑屏。配置阶段就失败的更直接——按 JPEG 会话启动，回执里写明原因。
- **桌面侧车回调换签名**：`onVideoFrame` 从裸 `vector<uint8_t>` 改成
  `{data, codec, keyframe}` map，`startCameraCapture` 读 `codec` / `bitrate`。
  Dart 侧入站分派本来就只看 `packet.videoCodec`，所以渲染层零改动。

**验证**：七处 analyze 0 issue、五包 + 双端 + relay 测试全绿、原生四套断言照跑；
CI 三流水线（analyze / build-android / build-desktop）真编译 Kotlin 与 MSVC 侧。

**仍欠**：摄像头 H.264 的**画质与 CPU 占用要真机实测**（手机端 NV12 逐行拷贝在
低端机可能比 HAL 直出 JPEG 更费电，实测不行就退回 JPEG 路线只保留桌面侧）；
桌面摄像头的开摄回执目前只在 `codecNote` 里写字面编码，等用户拿到真机截图再决定
要不要把「H.264 ↔ JPEG」做成可手选的开关（现在完全按协商走，不给假开关）。

### 107. Windows 安装器：从「解压 zip」到「下一步装完」

绿色 zip 对愿意解压的人够用，但对「下载了软件」这条最常见的路径不友好：没有
开始菜单入口、没有卸载入口、装完了不知道自己装在哪。这一轮补上 NSIS 安装器，
并且**把它的编译验证纳入日常 CI**——安装器脚本属于「一年只跑几次」的代码，
最容易被写坏而无人发现。

- **脚本** `installer/windows/device-mesh.nsi`：`RequestExecutionLevel user` +
  装到 `$LOCALAPPDATA\Programs\DeviceMesh`，全程不弹 UAC（公司电脑常见不给管理员）；
  版本 / 源目录 / 输出名全部由命令行 `define` 传入，脚本里不写死任何版本号。
  开始菜单组 + 卸载快捷方式 + 控制面板「应用和功能」注册项（含 `EstimatedSize`）。
- **刻意不做的事**：安装时顺手写开机自启。自启归应用内「设置 → 开机自启」管，
  安装器再写一遍就成了两个主子，用户关一个还剩一个。卸载时反而要把它摘掉，
  否则会留下指向空路径的启动项。
- **卸载边界**：删程序目录、快捷方式、注册表项；**保留** `%LOCALAPPDATA%\DeviceMesh`
  （配对记录 / 设置 / 日志）。删配对记录等于逼用户重新配一次，这个决定留给用户。
- **CI 双保险**：`build-desktop.yml` 新增 `installer` 任务，用一棵假产物树
  （`device_mesh.exe` + `data/flutter_assets/...` + `flutter_windows.dll`）跑一遍
  `makensis`，并断言产物体积；`release.yml` 在真产物上再打一次并挂进 Release。
  这样脚本里的拼写错误在普通 push 上就红，不用等发版。

**验证**：`analyze` / `build-android` / `build-desktop`（含 `installer` 任务）三绿；
安装器实机安装 / 卸载流程待用户双击验证（云端无法执行 Windows 安装程序）。

**仍欠**：正式签名与自动更新（更新器要签名校验才能防中间人，私钥只能用户持有）；
macOS / iOS 端仍未开工。

### 108. 外设卡片写清「这一路到底走的什么编码」

H.264 双端都通了之后出现一个新问题：卡片上只有画质档位和控制开关，用户看不出
当前这路是真的在走 H.264，还是已经回落到逐帧 JPEG。回落是设计好的兜底，但**兜底
不该无声发生**——画面变糊时用户会以为是 Wi-Fi 差，实际是编码器没起来。

- `PeripheralCard` 新增 `codecLabel` 一行，与画质档位并列、同色系弱化呈现，
  不占额外高度也不抢状态行的注意力。
- `overview_page` 只从**会话真的协商成的规格**取编码：视频看 `videoSpec.encoding`，
  音频看 `spec.encoding`；没有会话就不渲染这行，不猜、不占位。
- 文案走字典：`VideoEncoding` / `AudioEncoding` 四档各自有中文与英文标签，
  H.264 / Opus / IMA-ADPCM 这类技术名词两种语言都写原样，不译成「先进视频编码」。
- 判据仍是「真实状态」：编码器中途失灵时 Dart 侧会把会话编码标回 `mjpeg`，
  卡片这行字随之变，用户看到「逐帧 JPEG」就知道发生了什么。

**验证**：ds_ui 88 条（新增编码行渲染 / 回落改字 / 无会话不占位、编码标签唯一性）、
ds_app 416 条、其余包与双端、relay 42 条不变，七处 analyze 0 issue。

**仍欠**：编码行目前只写编码名，没写「硬编 / 软编」与实测码率；等真机跑出数据再补，
免得先摆一个总是空着的字段。

### 109. AAC-LC 音频压缩：双端都落到原生编解码器

IMA-ADPCM 4:1 之后音频还有一截没走完：350kbps 在蜂窝 / 弱 Wi-Fi 上依旧偏重，
而 Opus 两端都没有现成原生编码器（Windows 要装 Media Foundation 之外的组件）。
这一轮选 AAC-LC——Windows 自带 `CLSID_CMSAACEncoderMFT` / `CLSID_CMSAACDecMFT`，
Android 自带 MediaCodec `audio/mp4a-latm`，零第三方依赖。

- **线上只跑一种形态：ADTS**。Windows 编码器把 `MF_MT_AAC_PAYLOAD_TYPE` 设成 1
  让 MFT 自己加头；Android 编码器只吐裸帧 + ASC，头由 `Adts`（Kotlin）与
  `audio_adts.h`（C++）各自拼装，两端口径逐字节对齐。
- **解码器由收到的那一帧建起来**：比较 ADTS 头里的 profile / 采样率索引 / 声道，
  参数一变就重建，避免换设备后一直吃第一段会话的采样率。
- **MF 的两态坑**：`provides_samples` 为真时 MFT 给样本（要 Release），为假时我们
  供缓冲（不能 Attach，否则 double free）；写成一份 `Drain()` 两处共用。
- **Dart 侧只负责调度**：上行按帧调 `audioAacEncode` 拿 ADTS 再发，下行先
  `audioAacDecode` 换回 PCM 再走原来的回放方法；两方向都有**串行链**，否则并发
  会把帧序打乱，听感就是「忽前忽后」。空结果表示「还没凑满一帧」，不算失败。
- **能力声明守门**：`audioAacSupport` 要「能编且能解」才回 true，Dart 才把
  `aac` 放进 `supportedAudioEncodings`；半边能力会让对端选到本机放不出来的编码，
  用户听到的就是静音。
- **收尾复位**：`_detachStreamChannel` 里调 `audioAacEncodeReset` /
  `audioAacDecodeReset`，把编码器里攒的半帧和上一段的采样率清掉。
- 诊断探针新增 `audio.aac.encode` / `audio.aac.decode`（MFT 建不建得起来、失败原因）。

**验证**：`audio_adts_test`（g++，ADTS 头逐字节 + 解析回环）挂进 `analyze.yml`；
ds_app 新增 13 条（`audio_aac_pipeline_test.dart`：探测解析、能编能解守门、协商选档、
上行编码参数与空结果、失败只留一条审计、ADPCM 不受影响、会话停止复位）→ ds_app 429。

**仍欠**：真机听感验收（Windows 出声 / 手机出声、延迟与断续）；Opus 仍未做（缺原生编码器）。

### 110. 接收文件同名不覆盖 + 安卓 SAF 接收目录（落地）

**问题**：同名文件重复接收时，后到的会把先到的顶掉——用户丢了原文件还以为「收到了」。
另一个老问题是安卓内部收件箱在 App 私有目录，用户拿别的应用找不到。

- **落盘前先避让**：`resolveUniqueFileName(name, existing, {caseInsensitive})`
  纯函数负责改名（撞名变 `报告 (1).pdf`，按最后一个点拆主干/后缀；
  上千条同名用时间戳兜底），Windows / Android 按不区分大小写口径比较，
  免得 `A.jpg` 与 `a.jpg` 互相顶掉。
- **续传不被自己搅乱**：目录里已经有同名 `.part` 时沿用原名继续写，
  不换成 `(1)`，否则断点续传永远拼不上。
- **收尾再确认一次**：`_finish()` 改名落盘时再查一遍，防并发两路同时收完。
- **安卓 SAF 接收目录**：`IncomingDirSaf.kt` 用
  `ACTION_OPEN_DOCUMENT_TREE` + 持久化授权，把用户挑的文件夹记进
  `devicemesh_prefs/incoming_saf_uri`；导出时按相对路径逐级建目录
  （最多 4 层，文件名同口径清洗），用系统 `createDocument` 写入——
  系统自己加序号，天然不覆盖。整套只用框架 API，没引第三方库。
- **自动 + 手动两条路**：收完自动导一份到所选文件夹（`_exportToSafInbox`，
  成功失败各留一条 `fileExportSaf` 审计）；文件页已收项也给了「存到文件夹」按钮。
- **设置页一张卡**：只在安卓且有原生桥时出现，显示目录名 / 未设置 / 授权失效，
  带「选择文件夹」「取消授权」；没配置就不渲染，不留空壳。

**验证**：ds_app 新增 `saf_incoming_dir_test.dart` 9 条（信息解析、无通道回落、
选目录回传、平台异常回落、relPath 换算、任务不存在不发调用、失败留痕）+
`relative_path_sink_test.dart` 加「同名不互相覆盖」4 条 → ds_app 429 → 442。

**仍欠**：真机验收（选目录后实际落盘位置、二次同名是否真出 `(1)`）。

### 111. 自动更新（检查 → 下载 → SHA-256 校验 → 交给系统安装器）

**问题**：发版只能靠用户自己去 Releases 页找包、下载、双击；装完还不知道自己是不是
旧版。这一步不补，前面所有功能更新都到不了用户手上。

- **不引第三方依赖**：SHA-256 自己写（`update/sha256.dart`，增量式，公开测试向量
  逐字节对过）。多一个包就多一份「哪天它换了实现」的风险，而这段是安全链路上的一环。
- **只看 GitHub 的发布列表**（`update/release_feed.dart`）：跳过 draft 与 prerelease；
  版本必须严格高于本机；坏 JSON 一律当「没有发布」，不让一段 500 页面把设置页卡住。
- **按平台挑包**：Windows 优先 `*-setup.exe`（有开始菜单与卸载入口），安卓优先
  `*-arm64-v8a*.apk`；挑不到就当作没有更新，不给一个点不动的按钮。
- **下载先校验再落盘**：大小必须等于 asset 声明值，有 `digest` 就必须对上
  SHA-256，任何一项不符都判失败且**不写文件**；文件名只取最后一段，防止远端用
  `../../x.exe` 把文件写到别的目录。
- **装由系统来做**：Windows 走 `ShellExecuteW("open", setup.exe)`（等于用户双击），
  安卓走 `ACTION_VIEW` + FileProvider 交给系统安装器；安卓 8+ 没开「安装未知应用」
  时原生直接回 false，UI 给一句能照做的提示，而不是转圈。
- **版本号不许漂**：两端各有一个 `kAppVersion` 常量，`test/app_version_test.dart`
  拿 pubspec 的 `version:` 做一致性断言 —— 改了 pubspec 忘了改常量，CI 直接红。
- **审计留痕**：`update.check` / `update.download` / `update.install` 三条审计，
  摘要里写明「发现 v9.9.9」「SHA-256 校验通过」「起安装器失败」这类实情。

**验证**：`update_service_test.dart` 28 条（向量、版本比较、发布解析、选包、
检查更新四种结果、下载的摘要/大小/空包/穿越/超限分支、安装失败回落）+
`update_repository_test.dart` 7 条（三条审计、桥接成功与失败、无桥回落、版本透出）
→ ds_app 442 → 477。

**仍欠**：正式签名（安装包的签名校验要私钥，只能用户持有）；真机验收（Windows
装一次 setup.exe、安卓 8+ 授权后能否装上）。

### 112. Wake-on-LAN（手机唤醒关机电脑）

**问题**：电脑关机后，前面做的所有监控/互控都失效——用户想在外面把家里电脑拉起来
（远程桌面、取文件）没有入口。文档里 WoL 一直挂在路线上，代码里一行都没有。

- **魔术包自己拼**（`power/wake_on_lan.dart`）：6 个 `0xFF` + MAC 重复 16 次 = 102 字节，
  SecureOn 密码长度不对就不拼（固件不认半截密码）。纯函数，测试逐字节对。
- **MAC 归一到一个类型**：认冒号/横线/无分隔/点分/带空格；长度不对、非十六进制、
  全 0、组播位为 1 一律拒绝——这些地址发出去只会白费一次广播。
- **从对端的硬件快照里取 MAC**，先认 `ethernet`/`wifi` 且 `connected != false` 的，
  再退一步排除 `WAN Miniport` / `virtual` / `bluetooth` 这类系统编出来的假地址。
  拿不到就整行不渲染，不做点了没反应的按钮。
- **发到哪**：全局广播 `255.255.255.255` + 用对端上次直连地址推出来的 /24 定向广播；
  同一地址连发 3 次（间隔 60ms）——UDP 广播没回执，丢一次就白唤醒。
- **审计如实**：`power.wake` 一条，成功写「已发送 3 次魔术包（MAC → 地址）」，
  没有 MAC 写「等它上报一次硬件快照」，而不是假装唤醒成功。

**验证**：`wake_on_lan_test.dart` 18 条（MAC 五种写法/四类拒绝、包长与分段、SecureOn、
定向广播推导、多次发送与去重、全失败/部分失败、仓库取 MAC 优先级、无 MAC 失败留痕、
成功路径发到两个地址并写 success 审计）→ ds_app 477 → 495。

**仍欠**：真机验收（目标机 BIOS/网卡要开 WoL + 关快速启动）；跨网段唤醒需要同网段
常开节点代发（文档 §03 的 Wake Relay 仍未实现）。

### 113. WoL 中继：请仍在局域网里的在线节点代发魔术包

**问题**：魔术包是二层广播，只在同一子网有效。手机用流量、人在外面时，本机发的包
到不了家里那台关机的电脑——文档 §03 里的 Wake Relay 一直是虚线。

- **复用已有命令位**：`DeviceCommand.systemWake`（权限 `Permission.powerWake`，只在
  完整档放行）本来就登记在目录和权限映射里，只是没人实现；现在被控端收到它就
  由 Dart 侧（不是原生）发魔术包 —— 被唤醒的机器已经关机，代发的必须是别人。
- **参数**：`{ mac, addresses? }`；地址不给就本机全局广播，给了就照请求方算出来的
  /24 定向广播发，两端对「往哪发」的理解一致。
- **谁可以代发**：在线 + 有局域网直连地址 + 不是目标自己；电脑排前面（常开概率与
  WoL 打开概率都更高）。挑不到就不显示「通过 X 唤醒」，不给空按钮。
- **回执如实**：代发成功把次数回给请求方；MAC 非法回 `wol-bad-mac`，包没发出去回
  `wol-send`，请求方把失败原因写进 `power.wake` 审计，而不是显示「已唤醒」。

**验证**：`wake_on_lan_test.dart` 追加 5 条（可代发节点筛选与排序、代发参数与审计、
无 MAC 不发命令、网关回执失败、被控端执行 systemWake 成功与坏 MAC）→ 18 → 23 条，
ds_app 495 → 500。

**仍欠**：真机验收（两台电脑同网段 + 手机在外面经中继唤醒）；路由器需允许定向广播。

### 114. Windows 会话 / 电源命令与亮熄屏：原生落地 + 高危档隔离

**问题**：矩阵 §5 里「桌面其余 Win32 会话命令」长期是空集合，锁屏 / 休眠 / 重启 /
注销、亮熄屏全部回 `unsupported`，手机端连入口都没有。

- **原生落地**（`mesh_platform_handler.cpp`）：`EnableShutdownPrivilege`
  （`OpenProcessToken` + `SE_SHUTDOWN_NAME` + `AdjustTokenPrivileges`，认
  `ERROR_NOT_ALL_ASSIGNED`）、`SuspendWorkstation`（`SetSuspendState`，
  `CMakeLists.txt` 补链 `powrprof.lib`）、`RestartWorkstation` /
  `LogoffWorkstation`（`ExitWindowsEx` + 挂起即失败标志 + 计划性重启原因码）、
  `LockWorkstationSession`（`LockWorkStation`）、`SetMonitorPowerState`
  （`SendMessageTimeoutW(HWND_BROADCAST, WM_SYSCOMMAND, SC_MONITORPOWER, -1/2)`，
  `SMTO_ABORTIFHUNG` + 1.5s 超时，广播没人响应不算失败）。
- **分派**：`systemLock|systemSleep|systemRestart|systemLogoff` 合并分支，失败回
  `native-failed` + 中文原因（特权申请失败 / 系统拒绝）；`displayPower` 用
  `on` 布尔（缺省 false = 熄屏，避免误点亮）。
- **高危档隔离**：这四条会话命令都在 `dangerousCommands` 里，按 §19「高危命令不得
  混入落地目录」的红线**不写进 `desktopImplementedCommands`**——原生已实现，但对端
  面板不暴露，提档要专项审批 + 真机验收。`displayPower` 不在高危集合，登记进
  desktop 目录，对端立刻能看到「亮屏 / 熄屏」。
- **一致性校验放宽**：`sidecar_source_consistency_test.dart` 反向检查
  「侧车有分发就必须登记目录」原本会把高危命令判成漏登，现改为对
  `dangerousCommands` 成员放行（理由写进注释），其余命令仍严格双向一致。
- **文档矩阵**：§5 加 `displayPower` 行（Android 需 DevicePolicyManager，普通应用
  无权限）、把「桌面其余 Win32 会话命令」拆成「四条会话命令（已实现 / 未提档）」+
  「启动应用 / 脚本（未落地）」。

**验证**：ds_protocol 169 → 172（目录集合断言补 `displayPower`、文档矩阵一致性
转绿）；ds_control 270、ds_app 500 全绿；三包 `flutter analyze` 无问题。

**仍欠**：真机验收（锁屏 / 休眠 / 重启 / 注销各一次，确认特权申请与回执）；四条
会话命令的 UI 入口待验收后开；Android 侧同名命令要设备管理员授权，暂不做。

### 115. 亮度第三条路：显卡伽马表兜底（直接治「这台机器亮度读不到」）

**问题**：用户的诊断日志里 `display.brightness` 是 `empty`、`display.brightness.ddc`
也没出现——B85 台式机 + 外接屏，内置面板 WMI 不适用、显示器不应答 DDC/CI。结果
是「远程调亮度」在这台机器上彻底无效，只能调音量。

- **纯算术部分**（新 `apps/desktop/windows/runner/gamma_ramp.h`，header-only）：
  恒等表按 `(i * 65535 + 127) / 255` 四舍五入；单项 / 整表按系数线性缩放并截断在
  65535；系数下限 0.15（再低等于黑屏，部分驱动还会直接拒绝全 0 表）；百分比 → 系数、
  整表 → 百分比双向可逆（取三通道末项最大值，避免受 gamma 曲线中段影响）。
- **侧车接线**（`mesh_platform_handler.cpp`）：首次用时 `GetDeviceGammaRamp` 取原始
  表作基准（取不到就按恒等表），`SetDeviceGammaRamp` 写缩放后的表；`SetScreenBrightness`
  改成三级：WMI → DDC/CI → 伽马表，三条失败原因全部拼进回执，不再只回一句「设置失败」。
- **不叠加**：只要 WMI 或 DDC/CI 成功，立刻 `ResetGammaCompensation()` 把伽马表写回
  基准，否则会出现「DDC 调亮了但画面还是暗的」。回读也按同一顺序：两条硬件路径都读不到
  才回自己写过的值（实设值，不估算）。
- **诊断暗门**：探针加 `display.brightness.gamma`（GDI / `SetDeviceGammaRamp`）：
  正在用伽马表就报当前值 + 说明；可写但没调过报 `empty`；取不到设备上下文报 `error`。
- **CI**：`tools/native/gamma_ramp_test.cpp`（恒等表取值、缩放边界与 NaN、双向可逆、
  原地缩放、全黑表、通道常量）纳入 `analyze.yml` 的 g++ 断言段——伽马算错的表现是
  「设 50% 变全黑」，云端必须提前算准。

**验证**：本地 g++ 六套原生断言全过（含新增 `gamma_ramp`）；选择在真机确认
（这台机器上 WMI/DDC 都空，正好能验第三条）。

### 116. 副屏投屏选屏 + 鼠标指针合成：把死字段接上 UI

**问题**：Windows 侧车的 `monitorIndex` / `includeCursor` 与仓库里的
`monitorIndexForCapture` / `includeCursorInCapture` 早就写好了，但**没有任何界面
能改它们**——多显示器用户永远只能看主屏，鼠标移到副屏上时手机画面里既没有指针
也没有反应。这是"实现了却没有入口"的典型缺口。

- **仓库公开入口**：`sessionOf(peerId)`（UI 判平台用）、`peerMonitors(peerId)`
  （取对端自己上报的显示器清单，没上报就空表，不编造屏数）、
  `setMonitorIndexForCapture`（负数归一化成 -1 = 自动）、`setIncludeCursorInCapture`，
  两者都写审计（`capture.monitor` / `capture.cursor`），同值重复设置不写第二条。
- **UI**（新 `packages/ds_app/lib/widgets/capture_target_picker.dart`）：
  `CaptureTargetEntry` = 一个「投屏画面：#N 型号 宽×高 · 主屏」按钮 + 一个「合成鼠标
  指针」筛选 chip，`Wrap` 布局、内容定宽，不塞大容器；点按钮弹 `SimpleDialog`，
  选项是「自动 + 每块屏」，当前项打勾。记住的序号超出当前清单（拔了一块屏）时
  如实标「（不在当前清单）」，不静默改值。
- **露不露**：`captureTargetAvailable` 要求对端是 `DeviceType.windows` 且声明了
  `peripheralStart`——手机对端没有这两个参数，不显示。
- **生效时机**：只影响下一次 `startPeripheral`；已在推流的会话要重开才换屏，
  不偷偷重启别人正在看的画面。

**验证**：新 `capture_target_test.dart` 11 条（清单空 / 有值、序号归一化、审计去重、
光标开关、非电脑对端不露、卡片三种标签、对话框选项与选回写、chip 改状态）
→ ds_app 500 → 511。

### 117. 摄像头前后置：把 `facing` 从「原生认、Dart 不传」接成可用开关

**问题**：Android 侧车 `startCameraCapture` 里早有
`if (specArgs?.get("facing") == "front")`，但从没有 Dart 侧代码设置过这个键——
"手机当电脑摄像头"永远只能用后置，想用前置（自拍机位 / 拍桌面上的东西）无解。

- **原生**（`MainActivity.kt`）：`startCameraCapture` 增第 5 个参数 `facingArg`，
  顶层参数优先、兼容塞在 `spec` 里的旧写法；朝向记进成员 `cameraFacingArg`，
  H.264 失灵后 JPEG 回落重开时**沿用同一颗摄像头**（不会悄悄换到另一面）。
- **Dart**：`MeshRepository.cameraFacing`（`front` / `back`）+ `setCameraFacing`
  （非法值按后置、同值不写第二条审计、审计 `capture.facing`）；采集启动参数
  在摄像头角色时补 `args['facing']`。
- **UI**：`CameraFacingEntry`（「摄像头」+ 前置 / 后置两个 `ChoiceChip`，`Wrap`
  自适应），只在**本机是 Android**（只有采集端认这个参数）且摄像头角色可用时显示。
- **为什么 Windows 不显示**：桌面按设备枚举摄像头，没有前后之分，硬塞一个开关
  会让用户以为切了却有变化——宁可不露。

**验证**：`capture_target_test.dart` 增至 14 条（朝向归一化与审计去重、
`startCameraCapture` 真带 `facing:back`、改朝向后重开变 `facing:front`、
非 Android 场景不露入口）。

### 118. 通知使用权状态卡：把「读不到通知」的真实原因摆到设置页

**问题**：Android 侧车早有 `isNotificationAccessEnabled` / `openNotificationSettings`
两条桥方法，但没有任何 Dart 代码调用它们。而「通知使用权」（
`Settings.Secure.enabled_notification_listeners`）是独立于运行时权限的另一档系统授权：
没它时原生 `getActiveNotifications` 永远回空表。于是用户打开 `notifySync` 开关后
什么都不会发生，也不知道该去哪授权——功能等于没通。

- **仓库**：`notificationAccessEnabled()`（认 `bool` 与 `{enabled: bool}` 两种返回；
  桥不可用 / 抛异常一律回 true，避免在桌面或测试环境把功能误判成坏）、
  `openNotificationSettings()`（桥回 false / 抛异常如实回 false）。
- **UI**（`_NotificationAccessCard`，仅手机端渲染）：标题「通知使用权」+ 一行真实状态
  （已授权 / 未授权 / 查询中），未授权时给「去系统设置开启」按钮；从系统设置返回时按
  生命周期 `resumed` 重新查询，不停留在旧状态；已授权时不摆空按钮（不留半个空容器）。
- **文案**：两条分支都写明白后果——「未授权：系统里没给通知使用权，开关打开也读不到
  任何通知」，避免用户以为是连接问题。

**验证**：新 `notification_access_test.dart` 9 条（true/false 转达、map 形态、抛异常回落、
无桥回落、跳转成功 / 失败 / 系统拒绝、卡片两种状态、按钮真调原生）。

### 119. 亮屏 / 熄屏进系统控制面板（命令落地了，界面还是空的）

**问题**：`displayPower` 上一批已经进了 desktop 落地目录（Windows 侧车真实现
`SC_MONITORPOWER`），但系统控制面板只有音量 / 亮度 / 闪光灯 / 响铃 / 媒体停止五个
入口——用户在手机上根本找不到"熄电脑屏"的按钮，等于这条能力只存在于目录里。

- **ds_ui**（`system_control_panel.dart`）：加 `canDisplayPower` + `onDisplayPower`，
  按钮做成一键两态：亮着时写「熄屏」，点完变「亮屏」，图标同步从
  `brightness_5` 换 `brightness_2_outlined`，回传 `on = !next`（熄屏发 false）。
  本地初始态按「亮着」，避免一进页面就误以为已经把对端屏关了。
- **字典**：`sysDisplayOff` / `sysDisplayOn` / `sysDisplayPowerNote`（含中英），
  说明文案写明「只关显示器，系统与下载照常运行」——这是和休眠最关键的区别。
- **ds_app**（概览页）：`canDisplayPower: canRun(DeviceCommand.displayPower)`，
  `onDisplayPower` 走 `_dispatch` 下发 `{'on': bool}`。对端没声明时按钮置灰。

**验证**：`system_control_panel_test.dart` 补 2 条（点一下切换文案与回传 false/true；
未声明能力时点了不发命令）→ ds_ui 4 → 6 条。

### 120. 跨设备通知只进应用内列表，本机一句提示都没有

**问题**：`_handleNotification` 只做 `addNotification(...)` 入库——用户正开着别的应用
写文档时，另一台手机的消息到了也毫无感知。"通知流转"的全部价值就在「能看见」，只进
列表等于没流转。双端都没有"收到对端通知 → 弹本机通知"的落地：Windows 侧车 grep
`notification` 无任何原生实现，Android 侧三个 `NotificationManager` 全是前台服务的
常驻静默通知，与消息提醒无关。

- **Windows（`mesh_platform_handler.cpp`）**：新增 `showLocalNotification` 桥，用
  `Shell_NotifyIconW` 的 `NIF_INFO` 气泡实现（隐藏窗口 `DeviceMeshTrayWindow` +
  托盘项 + `NIIF_INFO`）；析构里 `NIM_DELETE` 清掉托盘图标，不留死图标。
  **为什么不用 WinRT Toast**：`Windows.UI.Notifications` 要求已注册的 AUMID（快捷方式
  + `AppUserModelID`），Flutter runner 默认没有，没注册时 toast 静默失败——比不弹更糟。
  点气泡（`NIN_BALLOONUSERCLICK`）按进程 ID `EnumWindows` 找到自己的可见主窗口
  `SW_RESTORE` + `SetForegroundWindow` 拉到前台——不用 `ShellExecute` 起新实例，
  避免出现第二个主界面。气泡仍归属「DeviceMesh」托盘项，不冒用被同步应用的名字。
- **Android（`MainActivity.kt`）**：`showLocalNotification` 走独立渠道
  `devicemesh_remote_notify`（`IMPORTANCE_HIGH`，与前台服务的低优先级常驻通知分开，
  用户可单独静音）；Android 13+ 未授予 `POST_NOTIFICATIONS` 时如实 `false` 而不是
  静默失败。manifest 补 `POST_NOTIFICATIONS`，`activeRuntimePermissions()` 在 API33+
  一并请求——**注意这是与「通知使用权」完全不同的第二档授权**：那个是"能读别人的通知"，
  这个是"能往通知栏发自己的通知"，两者都到位跨设备通知才真的看得见。
- **Dart（`MeshRepository`）**：`showLocalNotification({title, body})`；入站通知在
  `addNotification` 之后调 `_popLocalNotification`——受 `settings.notifySync` 开关
  （默认关，隐私优先）与 5 秒同键去重（`localNotificationMinIntervalMs`）双重收敛，
  标题拼成「应用名 · 来源设备」、正文拼「标题\n正文」，空正文只显示标题不留空行。

**验证**：新 `local_notification_test.dart` 8 条（桥回 true/null/无桥三态、空标题不打扰
原生、标题含应用名与设备名、同键 5 秒只弹一次且换应用重新弹、开关关闭只入库不弹窗、
空正文回退标题、权限不足时既不入库也不弹窗）→ ds_app 531 条。

### 121. Windows 关窗口就退进程，与「后台常驻不掉线」直接冲突

**问题**：桌面 runner 的 `WM_CLOSE` 走默认路径 → `DestroyWindow` → `PostQuitMessage`，
用户顺手关个窗口，会话、正在传的文件、投屏全断。手机端花了几批做锁屏 / 熄屏 / 切屏
常驻，桌面端反而是一关就没。

- **`tray_bridge.h`**（新，header-only）：只放两个进程级旗标——`tray_available()`
  （`NIM_ADD` 真回 true 才置位）与 `close_to_tray()`。分文件的原因是托盘图标住在原生
  桥（WMI/WASAPI 那一大坨），而 `WM_CLOSE` 由 `win32_window.cpp` 决定，两边不能互相
  include。
- **`win32_window.cpp`**：`case WM_CLOSE` 在 `close_to_tray() && tray_available()` 时
  `ShowWindow(SW_HIDE)` 并 `return 0`，否则 `break` 落回 `DefWindowProc` 正常退出。
  **关键闸门是 `tray_available`**：托盘没加上就绝不隐藏，否则窗口关掉后既没图标也没
  界面，进程变关不掉的幽灵。
- **`mesh_platform_handler.cpp`**：构造函数末尾 `EnsureTrayIcon()`——托盘从启动就挂上，
  不必等第一条通知行为才变；`FindRunnerWindow()` 按**窗口类名
  `FLUTTER_RUNNER_WIN32_WINDOW` + 进程 ID** 定位主窗口（**不能按可见性过滤**：隐藏后
  `IsWindowVisible` 就是 false，「显示主界面」会永远找不到窗口）；右键托盘出菜单
  「显示主界面 / 退出 DeviceMesh」，退出 = `close_to_tray()=false` + `PostMessage(WM_CLOSE)`，
  复用同一条退出路径不引入跨文件回调；双击托盘图标唤回窗口。

**验证**：桌面端行为需 CI `build-desktop` 编译通过 + 真机点一遍（关窗口 → 托盘双击唤回
→ 右键退出进程消失）。纯算术断言六套不受影响。

### 122. 「关闭即收起」写死成常开，用户改不了

**问题**：上一段把 `WM_CLOSE` 改成隐藏到托盘，但没有任何开关——有人就是想关窗口即退出，
也只能绕道托盘菜单，行为不由自己定。设置页里也没有任何地方说明「关窗口不等于退出」。

- **ds_protocol（`AppSettings`）**：加 `closeToTray`（默认 `true`）并进 `copyWith` /
  `toJson` / `fromJson`；脏值（非布尔）回落 `true`——默认行为保持「不退出」，
  与后台常驻的用户预期一致，缺键的老配置也按开处理。
- **ds_app（`MeshRepository`）**：`updateSettings` 里 `_applyCloseToTray` 下发
  `setCloseToTray {enabled}`（桥缺失 / 非 Windows 静默忽略，与 `setAutoStart` 同风格）；
  新增 `bootstrapCloseToTray()`，桌面 `main.dart` 启动时调一次，避免落盘设置与运行期不一致。
- **Windows**：`mesh_platform_handler.cpp` 加 `setCloseToTray` 分支，直接置
  `mesh_tray::close_to_tray()`。
- **设置页**：仅在非移动端渲染 `SettingsTile` + 一句说明（写明「关闭只是收起界面，
  要彻底退出请右键托盘图标选退出」），不摆空按钮、不留大块空白。

**验证**：`protocol_test.dart` 加 1 条（默认 true / 缺键 true / 显式 false / 脏值 true /
copyWith），`close_to_tray_test.dart` 新 4 条（改设置 true/false 都下发、bootstrap 默认开、
落盘关时下发 false、无桥不抛）→ ds_app 535 条、ds_protocol 173 条。

### 123. 通知弹窗没有总量闸门，多应用连推会刷屏

**问题**：上一段只做了「同一条 5 秒内不重复弹」。对端被十几个应用连着推时，每条 key
都不同、去重全放行，本机通知中心会被刷成一堵墙——用户反而会关掉整个通知开关。

- **`MeshRepository`**：加 60 秒滑动窗口（`localNotificationWindowMs`）内最多
  `localNotificationWindowMax = 6` 条弹窗；超出的只入库不弹，但**条数不丢**——
  累到 `_suppressedNotifyCount`，下次真正放行时在正文前补一句「另有 N 条通知」，
  既不刷屏也不静默吞消息。
- 限流窗口用**可写实例字段**而非 `static const`：测试把窗口缩成 0（所有已记录时刻
  都算过期）就能验证「压制后放开」，不必等真实时间，并行跑也不抖。

**验证**：`local_notification_test.dart` 加 2 条（10 个应用连推只弹 6 条但全部入库；
窗口过期后放开且正文以「另有 1 条通知」开头）→ 该文件 10 条、ds_app 537 条。

### 124. 快捷动作是空壳：协议 / 调度 / 界面都有，两端侧车一行没有

**问题**：`QuickAction` 模型（shortcut / launchApp / openUrl / runCommand）、
`QuickActionPanel`、`CommandDispatcher` 的入参校验全都在，但 `runQuickAction` 在
Windows cpp 与 Android Kotlin 里**连分发分支都没有**——用户配好动作点下去必然
`unsupported`。更隐蔽的一层：界面只发 `{actionId, target}`，**没发 `kind`**，侧车
即使有分支也无从判断该走哪条路。

- **下发参数补全**（`overview_page.dart` / `touchpad_screen.dart`）：改发
  `{actionId, target, kind, shortcut}`，侧车才能按类型分派。
- **Windows（`mesh_platform_handler.cpp`）**：`runQuickAction` 按 kind 分派——
  `shortcut` 复用 `SendShortcut`（同一条 SendInput 注入，不另写一套）；
  `launchApp` / `openUrl` 走新 helper `OpenByShell`（`ShellExecuteW`，与
  `LaunchInstaller` 的区别是**不要求目标存在于文件系统**，网址 / URI 也能开）；
  `runCommand` **如实回 `unsupported`**——命令白名单没做，绝不把任意字符串丢给
  `CreateProcess`。
- **Android（`MainActivity.kt`）**：`launchApp` 走 `getLaunchIntentForPackage`，
  `openUrl` 走 `ACTION_VIEW` 且**只收 http(s)**（挡住 `file://` 与自定义 scheme 被
  当任意组件拉起）；`shortcut` / `runCommand` 回 `unsupported`（无免无障碍注入通道）。
  manifest 补 `<queries>` 声明 MAIN/LAUNCHER 与 https VIEW——没有它 Android 11+ 的
  包可见性会让 `getLaunchIntentForPackage` 永远回 null。
- **目录登记**：`runQuickAction` 进 desktop / mobile 落地目录（不在高危集合，
  但单条命令本身受 `controlProcess` / `controlInput` 权限约束）。

**验证**：`platform_capability_test` 两处期望集合补 `runQuickAction`；
`docs/19` §5 加 `runQuickAction` 行（两端能力如实分列）；新
`quick_action_dispatch_source_test.dart` 1 条源码契约（每个下发点必须带
`kind` 与 `shortcut`）→ ds_app 538、ds_protocol 173。

## §125 命令白名单 `runCommand` 落地（对端只能按 ID 触发本机登记过的程序）

**问题**：`runQuickAction` 的 `runCommand` 分支一直是 `unsupported`——两端侧车都不敢
把对端传来的字符串丢给 `CreateProcess`，那等于把 shell 交出去。要让「运行命令」真能用，
安全边界必须换一种设计：**允许执行什么由接收端自己写死**。

**设计（边界先说清）**
- 白名单存在**接收端本机设置**里（`AppSettings.commandWhitelist`，类型
  `List<CommandWhitelistEntry>`），对端只传条目的 `id`——路径与参数它既看不到也改不了。
- 只允许 `.exe`（`CommandWhitelistEntry.isExecutablePath`）：`.bat / .cmd / .ps1 / .sh /
  .vbs` 一律拒，否则等于把解释器交出去。
- `id` 必须是「一个词」（≤32、无空格与控制字符），因为它会出现在对端输入框里。
- 原生只保留**运行期副本**（不自己读配置文件），启动与设置变更时由 Dart 通过
  `setCommandWhitelist` 桥下发——两处存储必然漂移，所以只认一处。

**落地**
- **协议层** `packages/ds_protocol/lib/command_whitelist.dart`（新）：`CommandWhitelistEntry`
  + `isValidId` / `isExecutablePath` / `isUsable` + `copyWith` / `toJson` / `fromJson`。
- **设置层**：`AppSettings.commandWhitelist`（默认空），`fromJson` 用 `.where(isUsable)`
  过滤坏条目——手工改坏的配置不会变成可执行权限。
- **Windows（`mesh_platform_handler.cpp`）**：新 `CommandWhitelistEntry` / `g_whitelist_mutex` /
  `g_command_whitelist` / `QuoteArg`（按 Windows 命令行规则转义反斜杠与引号）/
  `RunWhitelistedCommand`（查 id → 校验 `.exe` 与文件存在 → `CreateProcessW(...,
  CREATE_NO_WINDOW)`）+ 桥 `setCommandWhitelist`；`runCommand` 分支改调它，
  回执带真实错误原因。**任何情况下都不会使用对端传来的路径或参数拼命令行**。
- **Android**：`runCommand` 仍回 `unsupported`——没有沙箱也不该让远端拉起本机程序。
- **Dart 仓库**：`_applyCommandWhitelist`（`updateSettings` 里自动下发）、
  `bootstrapCommandWhitelist`（`apps/desktop/lib/main.dart` 启动时调，否则重启后白名单为空、
  命令全被拒）、`upsertCommandWhitelistEntry`（同 id 覆盖，非法条目直接拒）、
  `removeCommandWhitelistEntry`。
- **UI**：设置页新增「命令白名单」卡（列表 + 登记 / 编辑 / 删除，弹窗按内容定宽、
  窄屏可滚）；快捷动作编辑器在 `kind == runCommand` 时不再让用户手填命令，改成
  **下拉选本机白名单条目**，白名单为空时直接提示去设置页登记，且保存按钮置灰。

**验证**：新 `packages/ds_protocol/test/command_whitelist_test.dart` 17 条（id 规则、
后缀白名单、可用性、脏 JSON、设置往返与坏条目过滤）；新
`packages/ds_app/test/command_whitelist_sync_test.dart` 7 条（下发内容、非法条目拒写、
同 id 覆盖、删除后重新下发空列表、bootstrap、无桥静默）→ ds_protocol 190、ds_app 545。
`docs/19` §5 `runQuickAction` 行同步改成「已落地」。

## §126 回放时钟对齐：用采集时间戳丢迟到帧，别让声音越播越晚

**问题（真机长用才会暴露）**：重排闸门只解决「乱序」，不解决「整体越来越晚」。音频帧
是**采集时刻**的产物，而 Dart 侧收到就立刻交给原生 `playAudioFrame`——实际播的是
「到达时刻」。两机时钟不同步、链路时延还会持续变化，于是抖动被原样搬进扬声器；
一旦出现一段拥塞，迟到帧会在原生播放队列里越堆越多，声音越播越晚且**永远不回落**。

**做法**：新类 `PlaybackClockAligner`（`packages/ds_control/lib/playback_clock_aligner.dart`）
纯逻辑、无定时器、时间与帧都由调用方注入：
1. **锚定**：首帧用 `本地到达时刻 − 采集时刻` 作为链路偏移初值。
2. **平滑**：偏差超容差（默认 40ms）才用 EWMA（默认 α=0.1）修偏移——每帧都修会把
   抖动平均成慢性漂移。
3. **丢弃真迟到帧**：修正后仍落后超过 `maxLatenessMs`（默认 1500ms，语音里这个延迟
   已无法交流）直接丢，宁可少一帧也不让队列失控。
4. **重锚**：采集时间戳单步跳变 > 5s（时钟被改 / 重连换锚点），或连续丢 4 帧，
   立即用当前帧重锚，避免「一直丢」把音频整段吞掉。
5. **无时间戳不猜**：`timestampMs` 为 null / 非正时一律放行，不做任何推断。

**接线（`packages/ds_app/lib/mesh_repository.dart`）**：
- 每路音频一个对齐器（`_playbackAligners`），`_admitByPlaybackClock` 在**进原生播放前**
  判一次；序号直通分支与闸门交付分支都过同一道判定。
- 丢弃数按通路累计（`lateAudioDropsOf`），供诊断 / 遥测读取；`playbackAlignerFactory`
  可注入，测试能用更严格上限而不用真等一秒半。
- 会话停止、对端离线、`dispose` 三处清理点与闸门 / 调节器同步清理，重连重新锚定。

**验证**：新 `packages/ds_control/test/playback_clock_aligner_test.dart` 11 条（锚定、准时、
缺时间戳、迟到丢弃、容差内不漂移、EWMA 快慢档、偏早、跳变重锚、连续迟到重锚、准时打断
计数、takeLateDrops、reset）；新 `packages/ds_app/test/playback_clock_test.dart` 4 条
（准时照播、迟到丢弃且计数、缺时间戳放行、停止会话清理）→ ds_control 281、ds_app 549；§127 再补 1 条时延取值用例后 ds_app 550、ds_ui 91。

## §127 音频链路时延上屏：把「能不能当音响」的第一判据摆出来

**问题**：§126 已经能算出「采集时刻 → 本机交付时刻」的偏移，但这个数只活在代码里。
真机验收时用户只能凭感觉说「有点慢 / 好像还行」，出问题也没法定位是网络还是本机。

**做法**
- `MeshRepository.audioLinkLatencyMsOf(peerId, role)`：直接取该路对齐器当前的偏移估计；
  **没收到过带时间戳的帧时返回 null**，绝不拿 `0ms` 冒充「测出来的值」。
- `lateAudioDropsOf` 去掉 `@visibleForTesting`：它是正常运行期观测值，外设卡片要用。
- `PeripheralCard` 新增 `latencyLabel`（可有可无的一行小字，无值不占位）；概览页在
  **音频 sink 会话**上拼出文案：有丢帧写「链路延迟 ~120 ms · 已丢 2 帧迟到帧」，
  没丢帧只写时延。视频会话不显示——延迟判据对它们是画质而不是听感。
- 文案进 l10n（`audioLatencyLabel` / `audioLatencyWithDropsLabel`，中英双份）。

**验证**：`packages/ds_ui/test/widget_test.dart` 加 1 条（有采样才出现、无采样不占位）；
`packages/ds_app/test/playback_clock_test.dart` 加 1 条（无帧为 null、有帧后落在合理区间）
→ ds_ui 91、ds_app 550。

## §128 诊断暗门补「流媒体运行时」：把听感问题变成可回传的数字

**问题**：诊断日志早就有「外设串流会话」段，但那段写的是**协商结果**（编码 / 方向 / 状态）。
真机反馈「听着有延迟 / 偶尔卡一下」时，日志里没有任何「跑起来之后」的证据——
用户只能描述感觉，排查只能靠猜。

**做法**
- `DiagnosticSnapshot` 新增 `streamRuntime`（默认空列表，进 `toJson` / `fromJson`）；
  文本导出多一段「流媒体运行时（N）」，每路一行：
  `speaker / sink（active）· 闸门等待 180ms · 链路时延 96ms · 迟到丢帧 3`。
- `DiagnosticCollector` 按本机在册外设会话逐条填：
  `gateWaitMs`（自适应重排等待）、`linkDelayMs`（§126 的偏移估计）、`lateDrops`（迟到丢弃数）。
- **没有采样就写 null**：会话刚建、还没收到带时间戳的帧时，闸门调节器与偏移都还不存在，
  这时如实写 `null`，不拿「默认 240ms / 0ms」冒充正在生效的读数。
- 同时把 `audioGateWaitMsOf` 的 `@visibleForTesting` 去掉：诊断与真机排查也在读它，
  它本来就是运行期观测值。

**验证**：`diagnostic_snapshot_test.dart` +3（结构化往返、文本段渲染、空态写「无」）；
`diagnostic_collector_test.dart` +2（有会话时带出运行时段且无采样为 null、无会话时为空）
→ ds_protocol 193、ds_app 552。

## §129 快捷动作可用性校验：命令条目被删了就别让按钮假装能点

**问题**：§125 的白名单可以在设置页随时删除，但**已存在的快捷动作还指着那条 id**。
之前这些按钮照常可点、点下发出一条必然被拒的命令——用户看到的是「点了没反应」，
而且不给任何理由，这是最难受的一种失败。

**做法**
- `QuickActionPanel` 增加 `isActionRunnable`（判定回调）与 `unavailableHint`（原因文案）。
  判定为不可运行的按钮**置灰 + 包 `Tooltip` 说明原因**，点击不触发回调；
  不提供判定时行为与以前完全一致（不破坏既有用法）。
- 概览页接上判定：`runCommand` 类动作要求本机 `settings.commandWhitelist` 里存在同 id 条目，
  其它类型动作（组合键 / 启动应用 / 打开网址）不受影响。
- 文案 `quickActionCommandMissing` 进 l10n，说清两条出路：去设置里登记同名条目，或删掉重建动作。

**验证**：`ds_ui/test/widget_test.dart` +1（不可运行置灰、点击不触发、Tooltip 给出原因、
同面板里可运行的动作照常触发）；`ds_app/test/overview_settings_page_test.dart` +1
（命令动作指向已删条目时概览页出现该提示）→ ds_ui 92、ds_app 553。

## §130 命令回执带回真实读数：音量 / 亮度改完立刻对齐，不等 5s 轮询

**问题**：此前「设置音量 / 亮度」成功后，对端要等下一帧 5s 遥测才把新值推回来。
用户在这几秒里看到的是**旧值**：滑块还停在 40%，其实电脑已经是 42% 了。
一来会怀疑「没生效」，二来会手贱再拖一次，反而把值弄乱。

**做法**
- 回执协议早就留了 `data` 字段（`CommandReceipt.data`，`parseAckPayload` 已解析），
  只是没人填。这次让两侧原生在**真正落值之后回读**，把读数塞进 `data`：
  - Windows：`volumeSet` 回 `GetMasterVolumeScalar()*100`；`displayBrightnessSet`
    回 `GetCurrentBrightnessPercent()`（WMI / DDC-CI / 伽马三档兜底后的真实落点）。
  - Android：`volumeSet` 回 `roundToInt` 后的**实际档位**折百分比
    （音量是离散 15 档，请求 45 可能落到 46.7）；`displayBrightnessSet` 回
    `screenBrightness * 100`。侧车新增 `okWithData(message, data)` 统一出口。
- Dart 侧 `MeshRepository._applyReceiptMetrics`：仅对 `volumeSet` /
  `displayBrightnessSet` 两条命令、且回执 `success == true` 时，把 `data.volume` /
  `data.brightness` 合进遥测缓存；`TelemetryStore.mergeMetric` 就地替换同键读数
  （保留原有 `unit` / `label`）并追加一条历史，趋势图不断点。
- 口径统一 0-100 百分比，与遥测 `audio.volume` / `display.brightness` 和
  面板滑块完全一致，不做二次换算。
- **绝不拿请求值冒充结果**：回执没带读数、读数不是数字、命令失败，一律不写缓存。

**踩坑**：`pushTelemetry` 存的是上报帧里的列表，可能是不可修改视图，
原地 `list[index] = ...` 会抛 `Cannot modify an unmodifiable list`——
`mergeMetric` 改为先复制再替换。

**验证**：`volume_brightness_receipt_sync_test.dart` +8（音量回执立即生效、亮度回执、
无读数不改动、失败回执 data 不采信、其它命令不写、非数字忽略、`mergeMetric` 替换与追加、
历史缓冲补点）→ ds_app 561。

## §131 诊断暗门补「最近下发命令」：是慢、是被拒、还是值不对，一眼分清

**问题**：用户说得最多的一句是「点了没生效 / 调了没变化」。这一句背后至少三种情况：
回执压根没回来（链路 / 超时）、回执回来了但被拒（denied / unsupported）、
回执成功但读数和对端真实状态不一致（对齐没生效）。之前在诊断日志里查不出来，
只能靠复述操作过程猜。

**做法**
- `MeshRepository` 对每次 `sendCommand` 起 `Stopwatch`，在 `whenComplete` 停表，
  成功后落 `_commandTraces[peerId]`：命令名、`success`、`errorCode`、`latencyMs`、
  回执里的回读值 `report`、`requestId`、发生时间 `at`。每个对端只留最近一条
  （用户关注意的是「我刚才那一下」），对端解绑 / 仓库销毁一并清空，不留孤儿。
- 链没通时也留一条失败记录（`failed`）：用户确实点了，日志就该解释为什么没到。
- `DiagnosticSnapshot` 新增 `commandTraces` 段，进 `toJson` / `fromJson`，
  旧日志缺该段回落空列表（向后兼容）；文本段「最近下发命令（N）」逐行写
  `对端 · 命令 → 成功/失败（错误码）· 往返 Xms · 回读 k=v`，没回读写「无回读」。
- `DiagnosticCollector` 按在册对端逐个取，不再册的不带出。

**边界**：只记耗时，不做统计聚合（那是趋势图的事）；`report` 只做浅拷贝，
不追加深层结构，避免诊断日志膨胀。

**验证**：`ds_protocol/test/command_trace_snapshot_test.dart` +4（结构化往返、
旧日志兼容、成功/失败文本行、空态）、`ds_app/test/command_trace_test.dart` +6
（耗时与回读落库、失败带错误码、后一次覆盖、解绑清空、诊断带出、链未通仍留痕）
→ ds_protocol 197、ds_app 567。

## §132 串流健康自检：状态是绿的，数据是断的——这种「看着通」要当场说破

**问题**：用户最火的一句是「他看着是通啊」。卡片绿了、写着 connected，但没声音 / 没画面。
真实原因通常在**对端采集侧**：没给麦克风或录屏权限、被系统静音、被别的应用占着。
以前这一层完全没有观测，用户只能对着一片绿猜，或者来问「到底通没通」。

**做法**
- `ds_control/stream_health.dart`：纯时间判定 `evaluateStreamHealth`
  （会话未激活返回 null；从未来帧且激活超 3s 宽限期 → 沉默；
  距上一帧超 4s → 沉默），阈值常量可注入，按角色可调。不含定时器、不碰原生。
- `_FrameSample` 新增 `lastFrameAtMs`：**不随 5s 统计窗被裁掉**，
  否则「沉默多久」会被窗口长度吃掉。
- `MeshRepository.streamHealthOf(peerId, role)`：把会话激活态、激活时长、
  距上一帧时长合成一条判定，供 UI 与诊断共用。
- 秒级心跳：仅当存在 active 外设会话时每秒 `_notify()` 一次，
  会话全停自动退出（`_healthTicker`）。没有它，静默这种「状态随时间变」的事实
  永远刷不出来——因为**没有新帧就没有 notify**。
- UI：`PeripheralCard.silenceLabel` 用警示色写一行；
  音频等首帧写「已连上，等待首帧音频…」（视频沿用原占位），
  沉默写「已 N 秒没收到数据：链路是通的，问题在对端采集（权限 / 被静音 / 被占用）」。
- 诊断暗门「流媒体运行时」段补 `silentMs` / `fps`，文本行加「静默 Xms」——
  真机出问题时，日志能证明到底是没数据还是音画参数不对。

**边界**：只做判定与提示，不自动重连、不替用户改权限（那是下一步的事）。

**验证**：`ds_control/test/stream_health_test.dart` +8（未激活、宽限期、超宽限转沉默、
在流、超阈值沉默、阈值边界、负值归零、自定义阈值）、
`ds_app/test/stream_health_repository_test.dart` +6（无会话、等首帧、首帧后转在流、
停会话回 null、诊断段带 silentMs/fps、dispose 后无挂起定时器）、
`ds_ui` +1（沉默行出现与不占位）→ ds_control 289、ds_app 573、ds_ui 93。

## 133. Windows 软件回声消除（AEC）与双端开关

**起因**：双向同时出声的真实场景是「电脑外放 + 手机当麦」或反过来。
Android 早就有系统级 `AcousticEchoCanceler`，Windows 侧 WASAPI **没有任何系统级 AEC 标志**
（只有通信级 ducking），于是电脑当麦时会把本机扬声器漏回去的对端声音又送回对端，
用户听到的就是自己的回声。这块此前一直是空的。

**做法（算法）**：新增纯头文件 `apps/desktop/windows/runner/aec_core.h`，
`mesh_aec::EchoCanceller`：512 阶 NLMS（48kHz 下约 10.6ms 尾长）、步长 mu=0.25、
双讲保护、ERLE 与残差比统计、`Reset/Process/erle_db/residual_ratio/pending_reference`。
**对齐责任放在调用方**：`Process(const float* ref, float* io, int n)` 要求 ref 与 mic
第 i 个样本严格对应同一时刻，侧车从渲染历史按 `aec_delay_ms_`（默认 30ms）取窗完成配对。

**算法上踩的两个坑（保留记录，别再重犯）**：
1. 先做过「内部延迟线 + 块内超前」的自适应版本，实测只有 2.5dB 消除，等于没消——
   原因是 NLMS 的收敛依赖样本级精确对齐，块级近似会把相关性抹平。改为调用方对齐后到 19.9dB。
2. 双讲判据最初写成「回声估计能量为 0 且 mic 明显大 → 判双讲」，
   但滤波器权重初始为零、回声估计恒为 0，于是**每个样本都被判成双讲**，滤波器永远学不动
   （47k 次触发、0 增益）。改成用**参考能量**判据 `ref_energy>0 && mic_energy > 4*ref_energy`
   才收敛正常——回声不可能长期比参考更响，只有本机人说话才会。

**接线**：`CaptureLoop` 每块转换完调 `ApplyEchoCancellationIfDue`；
`PlayAudioFrame` 在写入渲染缓冲时同步 `AppendAecReference` 记参考历史；
`StopAudioCapture` 清历史。新桥 `setEchoCancellation`（`AppSettings.echoCancellation`，
默认开），desktop / mobile `main` 启动各同步一次（`bootstrapEchoCancellation`）。
Android 侧 `echoCancellationEnabled` 门控 `startMicCapture`，回执三态：
「回声消除已开启」/「回声消除已被设置关闭」/「回声消除不可用」——**关掉也不假装开了**。
诊断暗门新增探针 `audio.echoCancel`（算法、阶数、延迟窗、启用态）。

**验证**：`tools/native/aec_core_test.cpp` 21 条断言全过（`ALL AEC CHECKS PASSED`）：
纯回声 ERLE 19.9dB、参考未对齐仅 1.5dB（反证必须对齐）、双讲后残差/近端 0.87（语音留住）、
无参考/参考不足时原样通过、空指针安全、`Reset` 后计数归零。
Dart：`ds_app/test/echo_cancellation_test.dart` +4（启动默认下发开、落盘为关时下发关、
切换立刻下发、`AppSettings` 缺字段回落开且往返保持）→ ds_app 577。

**边界（如实）**：ECNR 只做回声消除，不做降噪与增益（Android 仍有系统降噪）；
参数固定 48k / 512 阶，非 48k 采样会按比例缩短尾长（侧车取窗已按采样率换算）；
**听感需真机验证**（云端 Linux 不能跑 Windows 音频栈），属于待真机确认 G 项。

## 134. 断链恢复真重连 + 掉线后心跳恢复被状态机卡死的真 bug

**起因**：链路在线态翻转时，仓库只把外设会话标成「重连中 / 恢复」，
**从不真的重新下发 `peripheralStart`**。对端侧车在断链时往往已经把采集 / 渲染停掉，
本地却写回 active —— 卡片一片绿、实际没声音没画面（与「他看着是通啊」同一类假绿）。
第 15 批刚加的 AEC 也救不了这种「链路层已死」的场面。

**做法**：
- 纯算术策略 `packages/ds_control/lib/session_recovery.dart`：
  `RecoveryPolicy(maxAttempts / baseDelayMs / backoffFactor / maxDelayMs)`、
  `planRecovery(policy, failures)` → `RecoveryDecision.retry(delayMs, nextAttempt)`
  或 `giveUp`。不含定时器、不碰网络，退避与封顶都可单测。
- 仓库 `_peripheralLaunches`：记录每次启动的 role / direction / spec / videoSpec /
  sessionId，恢复时**原样重发**，不重新协商、不改规格。
- 掉线：`reconnect()` 状态 + 排恢复定时器；
  上线：**先真发 `peripheralStart`，回执成功才 `restore()`**，失败退避再试，
  到上限落 `error` 并写「已重试 N 次仍连不上对端采集，停止自动恢复」（同时落审计）。
- **掉线期间不消耗重试次数**：链路断着发任何命令都必然失败，把它当「重连失败」
  会把一场短暂断网直接升级成判死。离线时只按首档延时轮询等待对端回来。
- `PeripheralStreamController.reviveForRetry()`：`error → reconnecting` 的唯一合法回路。
  error 是终态（不能被自动翻回去骗人），但用户点「立即重试」必须真能重试，
  否则按钮就是摆设。仓库 `retryPeripheralNow()` 清零计数并立刻重发。
- 清理：用户 `stopPeripheral`、`removePeer`、`dispose` 都会取消定时器、丢弃入参快照，
  避免对着已删除的对端一直重发。
- UI：`PeripheralCard.recoveryLabel` + 「立即重试」按钮（Wrap 自适应，不占位不空盒），
  概览卡按 `peripheralRecoveryLabelOf` 显示「第 N 次重连失败，约 X 秒后再试」。

**顺带挖出并修掉一个真 bug（本轮最有价值的一处）**：
`upsertPeer` 用 `ConnectionStateMachine.transition(old.status, new.status)` 合并状态，
而状态机**不认 `disconnected → connected`**（要求经 `connecting`）。
于是对端掉线一次后再心跳回来，状态永远停在 `disconnected`：
界面一直显离线，`PeerSession.online` 恒为 false，连带的断链恢复也因为
「对端不在线」永远发不出 `peripheralStart` —— 表面现象就是「必须重启 App 才能连上」。
修法：当心跳证明可达（`device.online == true` 且目标态是 connected/relay）时，
经 `connecting` 中转过一次再转移。这不破坏状态机约束语义，只是补齐了缺失的中间态。

**验证**：`ds_control/test/session_recovery_test.dart` +9（首次延时、退避翻倍、封顶、
attempt≤0 归一到首次、倍数 1 恒定、到上限放弃、计划给出序号与延时、放弃不给延时、
负数按 0）；`peripheral_stream_test.dart` +2（判死后 revive 回重连并归零计数、
非 error 态调用不改变状态）；`ds_app/test/peripheral_recovery_test.dart` +6
（掉线不白发不判死、上线先重发再 active、在线失败退避到上限落 error、
手动重试从 error 拉回并再发、主动停止不自动爬起、移出对端作废定时器）；
`ds_ui` +1（恢复行与重试按钮出现/不占位、点击回调）。
另修既有 2 条用例（恢复改为等一次事件循环，因为现在必须真发命令才恢复）。
→ ds_control 300、ds_ui 94、ds_app 583、ds_protocol 197；desktop 11、mobile 6。

**边界（如实）**：只恢复「本机发起的外设会话」，入站会话（对端推给我）仍由对端决定；
自动恢复不重置视频画质档位（下一段会话重新自适应）；
弱网抖动会触发多次重连，退避上限 8s 封顶，避免刷屏。

## 135. 修 CI 抓到的 AEC 编译错（第 15 批 build-desktop 红）

**现象**：第 15 批 `5e57db5` 的 `build-desktop` 失败，`analyze` / `build-android` 绿。
MSVC 报一类 `C2065 undeclared identifier`（`aec_mutex_` / `aec_` / `aec_enabled_` /
`aec_skip_reason_` / `aec_last_erle_db_` / `aec_delay_ms_`）+ 一类 `C2039 SetDelayMs
is not a member of mesh_aec::EchoCanceller`。云端 Linux 编不了 Windows 侧车，
这类错只有 CI 能抓到——这正是「原生编译由 CI 兜底」的价值。

**根因（两条，都不是笔误而是设计错位）**：
1. 诊断探针 `BuildDiagnosticProbes(...)` 是**文件级自由函数**，不是
   `MeshPlatformHandler` 的成员，却直接读了 handler 的成员 `aec_*`。
   对照旁边 `audio.selfMute` 的做法（`g_self_output_muted` 全局原子）就能看出：
   自由函数只能读全局快照。→ 新增 `AecProbeSnapshot` + `g_aec_probe_mutex` +
   `UpdateAecProbe/ReadAecProbe`，采集路径写、诊断路径读；探针只读快照，不碰成员。
2. `aec_core.h` 里根本没有 `SetDelayMs`，而侧车在两处调用了它。
   → 补 `SetDelayMs(delay_ms, sample_rate)` 与 `delay_ms()` / `delay_samples()`：
   **对齐仍由调用方按样本取窗**（第 15 批确定的设计），这里只保存配置并换算样本数，
   供诊断与自检；并在自检里加 4 条断言（保存值 / 换算 1440@48k / 负值归零 / 未知采样率给 0）。

**顺手加固**：`aec_enabled_` / `aec_delay_ms_` / `aec_last_erle_db_` 改成 `std::atomic`
（设置页写、采集线程读，普通 int 是数据竞争）；`setEchoCancellation` 收到关时
立刻把探针写成 `disabled` 并带原因，不留「已关还显示 ok」。

**验证**：`g++ -std=c++17 -O2 -I apps/desktop/windows/runner tools/native/aec_core_test.cpp`
→ 22 条断言全过 `ALL AEC CHECKS PASSED`（含新增 4 条）。
Dart/Android/UI 侧零改动，故 ds 各包测试结果不变。

**教训**：给侧车加只在 CI 才编的代码时，**先确认这段代码所在函数的种类**
（成员函数 / 自由函数 / lambda），成员变量只能在成员函数里直接访问；
新写的算法头文件接口，要回去逐行核对调用点的每个方法名都真的存在。

## 136. 版本 0.4.2：把 AEC + 断链恢复这两批装进可安装包

`apps/desktop|mobile/pubspec.yaml` 与两端 `lib/app_version.dart` 一并升到 `0.4.2`
（版本号三处必须同步，否则「装了新版还提示更新」）。0.4.2 内容即 §133–§135：
双端回声消除开关 + Windows 软件 AEC、断链恢复真重连、掉线后心跳恢复的状态机修复。
打 tag `v0.4.2` 由 `release.yml` 产出 3 个 ABI APK + Windows zip + setup.exe。

## 137. 摄像头按设备选择（双端）+ 诊断清单

**问题**：多摄机器（笔记本自带 + 外接 USB + 手机多镜头）以前只能按序号 / 前后置
盲选；Windows 序号随插拔漂移，Android 干脆只看 `LENS_FACING`，外接 USB 摄像头
点不到。用户在设置里根本无法"指定那颗摄像头"。

**做法（Dart）**
- `packages/ds_protocol/lib/camera_device.dart`：`CameraDeviceInfo{id,label,facing,active}`
  + `parseList`（接受 `{devices:[...]}` 与裸列表，无 id 的脏条目丢弃）+ `displayName`。
- `AppSettings.cameraDevice`（空串 = 跟随默认）：三处版本同口径，进 copyWith/toJson/fromJson。
- `MeshRepository`：`cameraDevices` / `cameraDeviceHint` / `refreshCameraDevices()` /
  `setCameraDevice(id)`（写设置 + `capture.cameraDevice` 审计，重复设置不重复记）；
  启动摄像头时把选定的 id 同时以 `cameraId`（Android 认）和 `deviceName`（Windows 认）
  下发，另一端不认识就忽略，不影响回落。
- UI：`widgets/camera_device_picker.dart` 的 `CameraDeviceEntry`（Wrap 自适应一行：
  标题 + 当前选择 + 「选择摄像头」按钮），弹窗 `maxWidth 420 / maxHeight 320`
  条目多则滚动，空态显示原生给的原因；挂在设置页回声消除之后、审计段之前。

**做法（Windows）**：`camera_capture.h` 新增 `ListCameraDevices()`；`CameraCaptureOptions.device_name`
按 friendly name 匹配，**匹配不到直接 Fail**（不悄悄换默认设备——用户选了 A 却上行 B
属于假成功）；桥新增 `listCameras`，`startCameraCapture` 读 `deviceName`。诊断新增
`video.camera.devices` 探针（几颗 + 各自名字）。

**做法（Android）**：`listCameraDevices()` 只读 `CameraCharacteristics` 不占摄像头，
返回 id / label / facing（含 `LENS_FACING_EXTERNAL`）/ active；`startCameraCapture`
新增 `cameraIdArg`，id 不在 `cameraIdList` 里就如实回 `unsupported`（同一原则），
JPEG 回落重开沿用 `cameraSelectedId` 不换镜头。

**测试**：`packages/ds_protocol/test/camera_device_test.dart`(4)、
`packages/ds_app/test/camera_device_selection_test.dart`(7：解析 / 标记 active /
桥缺失置空留原因 / 选定记审计 / 设置往返)。ds_protocol 201、ds_app 590 全绿。

## 138. 版本 0.4.3：摄像头按设备选择进可安装包

三处版本同步升到 `0.4.3`（两端 pubspec + 两端 `lib/app_version.dart`）。内容即 §137。
补记一条 CI 教训：`camera_capture.cpp` 开头有 `#ifndef _WIN32` 的非 Windows 桩分支，
`ListCameraDevices` 首次被插进那个分支 → Windows 侧根本没编进目标文件，链路报
`LNK2019: unresolved external symbol ... ListCameraDevices`（编译无错、只有链接错，
最容易误判成"声明缺失"）。此后改这类文件先看 `#if`/`#else` 分界，实现必须落在
`#else`（Windows）分支内，桩分支只留空实现。

## 139. 摄像头手动曝光 / 对焦（Android 落地，Windows 如实标注未接入）

**动机**：逆光窗户、拍纸面、夜里拍屏幕时，自动曝光会持续「呼吸」——对端看到的
画面一直在明暗跳。自动对焦同样会在近距离拍纸面时来回拉风箱。

**Android（真落地）**
- 新增成员 `cameraAutoExposure` / `cameraExposureNs` / `cameraAutoFocus` /
  `cameraFocusDistance`，与 `cameraSelectedId` 并列。
- 抽出 `buildCameraPreviewRequest(device, surface)`：手动曝光时**必须同时**把
  `CONTROL_AE_MODE` 置 `OFF`（只写 `SENSOR_EXPOSURE_TIME` 而不改 AE 模式是不生效的，
  这是 Camera2 最容易踩的坑）；手动对焦置 `CONTROL_AF_MODE_OFF` +
  `LENS_FOCUS_DISTANCE`，**且焦距写入仅 API 28+**，低版本只能锁焦，回执里如实说明。
- 新桥 `setCameraControls`：改参数后对现役 session 直接 `setRepeatingRequest`
  换请求（不重建 session，避免黑一下）；没在采集时只记参数，回执带 `applied=false`。
- 原 `onConfigured` 里的 builder 内联代码改为调用该函数，避免两处参数不一致。

**Windows（如实标注，不假装）**：`setCameraControls` 回
`{success:false, errorCode:unsupported, message:"Windows 端手动曝光/对焦尚未接入
（需 IAMCameraControl）；参数已记录，接入后生效"}`；诊断新增
`video.camera.controls` 探针写「未接入」，让日志能区分「坏了」和「没做」。

**Dart / UI**：`AppSettings` 新增 `cameraAutoExposure`(默认 true) /
`cameraExposureMs`(默认 15，夹 1–200) / `cameraAutoFocus`(默认 true) /
`cameraFocusDip`(默认 0，夹 0–10)；仓库 `applyCameraControls()` 把毫秒换算成纳秒下发，
回执原文透出到 `cameraControlHint`（unsupported 不会被显示成成功）；
`widgets/camera_device_picker.dart` 新增 `CameraExposureFocusEntry`——两个
「自动/手动」chip + 手动时才出现的滑杆（Wrap 自适应，不占空高），仅在 Android 显示。

**测试**：`packages/ds_app/test/camera_exposure_focus_test.dart`(5)。ds_app 595 全绿，
四包 analyze 无 issue。G-08 已进真机待验收矩阵。

## 140. E2EE 密钥协商真实落地（pointycastle 纯 Dart，控制面接线）

**动机**：`docs/18` D-04 与 `docs/16` SEC-02 长期挂着「端到端加密是透传占位」。
本轮把它从「信令骨架 + 不能用」推到「两端真的能算出同一把钥匙」。

**上一轮的死路（必须先记下来，避免再踩）**：`cryptography` 2.9 的
`Ecdh.p256()` 返回 `DartEcdh`，而 `newKeyPair` / `sharedSecretKey` 全部
`throw UnimplementedError()`——它把曲线运算甩给平台插件，VM 与单测环境根本跑不了。
所以「纯 Dart 兜底用 cryptography」这条路是不通的。

**本轮做法（`packages/ds_control/lib/e2ee_session.dart`）**
- 曲线运算改用 `pointycastle`（4.0.0）：`ECCurve_prime256v1()` +
  `ECKeyGenerator`（`FortunaRandom` 播种自 `Random.secure()`）生成临时密钥对；
  `ECDHBasicAgreement.calculateAgreement` 取共享 x 坐标（BigInt → 32 字节大端）。
- 密钥派生 `HKDFKeyDerivator(SHA256Digest())`：salt = offer 的 16 字节随机
  commit，info = `device-mesh/e2ee/1|b64(排序前公钥)|b64(排序后公钥)`。
  info 里绑死两端公钥，谁换公钥两边 info 就不一致、密钥直接对不上。
- AEAD 沿用既有 `AesGcmSessionCipher`（AES-256-GCM，`nonce||ct||mac`）。
- 公钥编码固定 64 字节（未压缩点去首字节），解码时**手算 P-256 方程**
  `y² = x³ - 3x + b (mod p)` 校验点在曲线上，杜绝「随便 64 字节也能算出一把钥匙」。

**校验闭环（三条，缺一条都不算通）**
1. 应答方在 reply 里带自己算出的指纹；发起方比对，不一致即判「可能有中间人」并失败。
2. 发起方建好会话后，用会话密钥 `sealJson` 一条确认帧发给应答方；
   应答方解开（含指纹比对）才算双向验证通过。
3. 应答回的 salt 必须与 offer 承诺逐字节一致，否则判「握手被篡改」。

**通道接线（`packages/ds_app/lib/mesh_repository.dart`）**
- 新增 `MeshMessageKind.e2eeOffer` / `e2eeReply` / `e2eeConfirm` 三种帧，走既有
  `sendTo`，入站分派进 `_handleInboxMessage`。
- 自动发起规则：**只在两端 id 较小的一侧**、且只尝试一次（失败留给用户手动重试），
  避免双方同时发 offer 抢同一会话；收到 offer 时若本机也在 pending 则让路。
- 对外 getter：`e2eeState` / `e2eeFingerprint` / `e2eeError` / `e2eePeerId` /
  `e2eePeerConfirmed` / `e2eeSession`；方法：`startE2eeHandshake(peerId, manual:)`、
  `sealE2eeJson` / `openE2eeJson`、`setE2eeEnabled`。
- 每一步都落审计（`e2ee.offer` / `e2ee.accept` / `e2ee.reply` / `e2ee.confirm`），
  拒绝分支写 denied，失败分支写原文原因。

**设置项**：`AppSettings.e2eeEnabled`（默认 true）。关闭时清空会话、回明文控制面并记审计。

**UI**：`packages/ds_app/lib/widgets/e2ee_entry.dart` 的 `E2eeEntry`——开关 +
状态胶囊（未协商 / 协商中 / 已建立待确认 / 已建立双向校验通过 / 协商失败）+
等宽指纹 + 失败原文 + 「开始协商 / 重新协商」按钮；无在线对端时按钮置灰并说明。
放在设置页采集设置之后、审计段之前；高度随内容走，没有固定尺寸容器。

**测试**：`packages/ds_control/test/e2ee_session_test.dart`(10)、
`packages/ds_app/test/e2ee_handshake_test.dart`(6，两个真实仓库经通道桩互投，
覆盖自动发起 / 跨端加解密 / 对端关闭加密 / 关开重协商换新密钥 / salt 篡改 / 指纹伪造)。
ds_control 310、ds_app 601、ds_protocol 201、ds_ui 94 全绿，四包 analyze 无 issue。

**如实标注的边界**：本轮只加密**控制面**（命令、回执、剪贴板、名单等信令），
媒体面（音频 / 视频 / 文件分片）仍走各自裸流通道，未套会话密钥；跨 Android 与
Windows 的真机指纹一致性未验（G-09）。

## 141. 版本 0.4.5（E2EE 控制面）

`apps/{desktop,mobile}/pubspec.yaml` 与两端 `lib/app_version.dart` 同步到 0.4.5，
tag `v0.4.5` 触发 `release.yml` 产出 5 个资产（3 个 ABI 的 APK + setup.exe + zip）。
本版唯一功能增量即 §140 的控制面端到端加密；真机验收项 G-09 需要两端都升到本版再比对指纹。

## 142. Windows 摄像头手动曝光 / 对焦（IAMCameraControl 真接入）

**动机**：§139 里 Windows 侧是硬编码 `unsupported`——G-08 只有 Android 半边。
这回把 Windows 也接上，填掉另外半边。

**接口选择**：Media Foundation 的采集源（`IMFMediaSource`）通常同时实现 DirectShow
的 `IAMCameraControl`（`PROPSETID_VIDCAP_CAMERACONTROL`）。所以不必另起一套
DirectShow 采集，只要在 `CameraWorker::OpenReader` 激活出 source 后
`QueryInterface` 拿接口、存进全局状态，之后平台线程随时可下发。

**声明方式（避免 include 地狱）**：不 `#include <dshow.h>`——把整个 DirectShow 头
拖进 MF 编译单元会带进重定义与宏。只声明用到的三个方法（`GetRange` / `Set` /
`Get`），GUID 用 `__declspec(uuid("C6E13370-30AC-11d0-A18C-00A0C9118956"))`，
`__uuidof` 查。属性号 `CameraControl_Exposure=4` / `Focus=6`，`Flags_Auto=0x1` /
`Flags_Manual=0x2`。

**单位换算（这是最容易错的一步）**
- 曝光：DirectShow 的值是 **log2(秒)**，例如 -6 ≈ 1/64 s ≈ 15.6 ms。所以
  `value = lround(log2(ms / 1000))`，再用 `GetRange` 拿到的 `[min, max]` 夹住。
- 对焦：`Focus` 的整数是**设备量程**内的值（多数驱动 0 = 无限远）。屈光度无法
  反推米制焦距（每颗镜头标定不同），所以按量程归一
  `value = min + round(dip/10 * (max-min))`，拿不到量程就按常见 `0..250` 归一；
  回执里明确写「按设备量程归一，未做米制标定」，不冒称精确。

**失败路径（不许假装成功）**
- 摄像头 / 驱动没实现 `IAMCameraControl` → `SetCameraControls` 返回 false，
  bridge 回 `{success:false, errorCode:'unsupported', message:'当前摄像头 / 驱动未提供
  IAMCameraControl 接口…'}`，界面把原文显示出来。
- 只支持自动、`Set(..., Manual)` 失败 → 该项列进失败清单，仍然返回 false + HRESULT 描述。
- 停止采集时在 `Cleanup()` 里释放接口（锁保护），不残留指针。

**诊断**：`video.camera.controls` 探针改为三态如实标注——`ok`（可手动控制）/
`empty`（采集在跑但摄像头不提供）/ `empty`（未启动采集），并写明「曝光按 log2(秒)
下发，对焦按量程归一」。

**Dart / UI**：设置页曝光 / 对焦卡片从「仅 Android」放开到 **Android + Windows**
（其它平台没有采集端，仍不显示）；`applyCameraControls()` 本来就是通用参数
（`autoExposure` / `exposureNs` / `autoFocus` / `focusDistance`），Windows 侧现在真的消费它。

**测试**：`camera_exposure_focus_test.dart` 新增 1 条 widget 用例——Windows 平台下
设置页确实摆出「曝光自动 / 对焦自动」，证明门控放开生效（云端没有摄像头硬件，
真实下发效果进 G-08 真机项）。

## 143. 版本 0.4.6（Windows 摄像头手动曝光 / 对焦）

四端版本号同步 0.4.6，tag `v0.4.6` 出 5 个资产。功能增量：§142 的
IAMCameraControl 真接入 + 设置页曝光对焦卡片放开到 Windows。
CI 新增 `camera_control_test`（14 条换算断言）与 `aec_core_test`（22 条）两步
g++ 严格编译断言——这两段算法以前只在本地跑过，现在每次 CI 都验。

## 144. 触控板双击端到端落地

以前只在代码里留了 `doubleTap` 参数，三层没接上，等于「看起来有、按下去没有」：

- **UI**：`PeripheralCard` 早就透传 `onPreviewDoubleTap` → `PreviewTouchLayer`，
  但概览页从不传，用户双指点预览区只会走单击分支。
- **Dart**：`tapPointerOnPreview(doubleTap:)` 参数一直在，没有调用方传 true。
- **Android**：`pointerTap` 分支直接忽略 `doubleTap`，双击退化成「两次独立单击」。
- **Windows**：`ClickPointer(button, doubleTap)` 会连发两次 `SendInput`，但中间零间隔，
  部分驱动/窗口会把它合成一次单击。

本批收口：

- 概览页给 `onPreviewDoubleTap` 接线（`canRemoteTouch` 门控，与单击同一入口），
  双击 = 一次 `pointerMove` 落点 + 一次带 `doubleTap:true` 的 `pointerTap`。
- Android：第一下照旧同步注入并回执，第二下用主线程 `postDelayed(80ms)` 排队补发
  （`dispatchGesture` 本身异步，不 sleep 阻塞通道线程；80ms 远小于系统 ~300ms 判窗），
  回执文案如实写「第二次点击异步补发」。
- Windows：两次点击之间 `Sleep(60)`，落在系统双击判窗内，肉眼无感但不会合成单击。

**测试**：`mesh_repository_test.dart` 指针段新增断言——双击必须带 `doubleTap:true`
且顺序仍是 `pointerMove → pointerTap`；ds_app 602 / ds_ui 94 全绿。
双击在真机上的识别效果（Android 无障碍注入两次 tap 是否被识别为双击、
Windows 60ms 间隔是否够）进 G-10 真机项。

## 145. 系统音量变化即时同步（Windows Core Audio 回调）

用户最早的原话是「电脑自己调，手机也要同步更新」。此前这条靠 5s 周期采集兜着，
拖着音量条时手机上的数字要等下一轮才动，观感是「不同步」。

本批把 Windows 侧改成事件驱动：

- 新增 `VolumeCallbackSink : IAudioEndpointVolumeCallback`，`OnNotify` 只把标量
  转给持有者，不在回调线程里读设备。
- `MeshPlatformHandler` 新增 `EnsureVolumeWatch()`（构造时注册默认渲染端点的
  音量回调，`RegisterControlChangeNotify`）+ `StopVolumeWatch()`（析构先
  `UnregisterControlChangeNotify` 再释放，引用计数正确）。**只尝试一次**：
  无声卡 / 音频服务被禁的机器重试也拿不到，不做每轮空转。
- `OnSystemVolumeChanged` 做 **120ms 节流**（拖音量条会连发几十次回调），再把
  `0–100` 百分比经 `onSystemVolumeChanged` 回传 Dart。
- Dart 新增 `pushLocalMetricPatch(key, value, {unit})` 与新消息类型
  `MeshMessageKind.telemetryPatch`：**单键差量**，接收端逐个 `mergeMetric`，
  不整表替换（整表 `telemetry` 是替换语义，只带一条会把对端其它读数抹掉）。
  发送受「遥测共享」开关门控，与既有上报口径一致。
- 本机读数同样先 `mergeMetric(localDeviceId, …)`，界面立即一致，不用等回读。

**已知边界（如实写）**：Android 没有公开的「系统音量变化」回调
（`VOLUME_CHANGED_ACTION` 是受保护广播，普通应用收不到），手机侧仍靠 5s 周期
采集 + 命令回执回读；Windows 侧被对端设音量时也会触发一次回调，会向对端回推
同值一次（幂等，仅多一条小包）。

**测试**：`mesh_repository_test.dart` 新增 2 条——补丁只合并单键（另一键 `cpu.usage`
保持不动）、本机音量补丁先更新本机读数再按 `telemetryPatch` 出站；ds_app 151 条
文件内用例全绿。真机项见 G-11。
