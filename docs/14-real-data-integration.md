# 14 · 真实数据源接入与真实性收口

> 原则：不编造接口与字段；读不到 / 未授权的指标不填假数；界面覆盖加载、空、错误、成功、禁用五种状态；命令处理失败、超时、无权限与重复提交。
>
> 外设串流（摄像头 / 麦克风 / 喇叭 / 副屏）的端到端落地阶段分解、验收标准与环境依赖，见 [15 · 外设串流端到端落地计划](15-peripheral-rollout-plan.md)。

## 1. 数据源边界

当前真实数据源分三类，接入状态如下：

| 数据源类型 | 来源 | 状态 | 落点 |
|---|---|---|---|
| 本机系统 API（Android） | `BatteryManager` / `ActivityManager` 原生读数 | 已接入：电量、电池温度、已用 / 可用内存、进程列表 | `apps/mobile/lib/android_sensor_collector.dart`、`MainActivity.kt` |
| 自建中继（relay） | `apps/relay` 零依赖 Node 服务 | 已接入：注册、心跳、在线列表、信令收发 | `packages/ds_control/lib/relay_client.dart`、`MeshRepository` |
| 外部后端 / 第三方服务 | 未提供接口文档、鉴权、库表、字段映射 | **未接入**：仅保留抽象，不编造 endpoint 与字段 | `ControlChannel` / `SensorCollector` 抽象位 |

桌面（Windows）本机采集走原生侧车，当前尚未实现，本机分区为真实空态；不回填演示读数。

## 2. 本轮已删除的假数据 / 假功能

| 位置 | 删除内容 | 处理方式 |
|---|---|---|
| `apps/mobile/lib/main.dart` `_seedDemoData()` | 假对端「家用电脑」、CPU 34% / 温度 62℃ / GPU 18% / 内存 9.6GB / 风扇 1420rpm / 功耗 68W、假进程「浏览器 2871」、假蓝牙音箱、假目录、假媒体「夜曲」、假通知、假剪贴板、假延迟 23ms | 方法与调用整体删除；初始为无对端空态 |
| `apps/desktop/lib/main.dart` `_seedDemoData()` | 假对端「我的手机」、电量 78% / 温度 31.5℃ / 内存 4.2GB / 存储 58GB、假进程、假降噪耳机、假目录、假剪贴板 / 来电通知、假延迟 18ms | 同上，整体删除 |
| `MeshRepository.sendCommand` | 通道未接入时返回 `CommandReceipt.ok('通道未接入（占位回执）')` 的假成功 | 改为 `failed(CommandError.failed)`，审计记失败；补 10s 超时与在途请求去重 |
| 设置页卸载入口 | 「清理注册表…占位入口」「此为占位流程，真机在桌面集成中落地」占位文案 | Android 调起系统卸载 Intent；桌面未实现时按钮禁用并说明；回执失败弹 SnackBar |
| 陈旧注释 | 看板组件「数据当前为占位回填位」等误导注释 | 改为「数据由调用方映射注入，未接入分区传空列表」 |

> 测试文件中的固定样本（时间戳、示例进程名、示例媒体标题）为测试夹具，不属于运行时假数据，保留。

## 3. 已接入的真实数据源与实现要点

### 3.1 Android 本机采集（`AndroidSensorCollector`）

- 经 MethodChannel `com.devicemesh/control` 调原生 `getTelemetry`。
- 字段映射：
  - `battery.level`（%）→ 指标键 `battery.level`
  - `battery.temperature`（°C）→ 指标键 `battery.temperature`
  - `memory.total` / `memory.available`（字节）→ `memory.used`、`memory.available`（GB）
- 进程：`{name, pid, foreground}` → `ProcessEntry`；本进程 PSS 经 `Debug.getPss` 取真实内存，其余进程无逐进程 PSS 接口，`memoryMb` 置 0；`cpuPercent` 无两次采样读数时置 0，不估算。
- 蓝牙：原生侧尚未枚举已连接蓝牙，返回空列表，不编造条目。
- 通知：`NotificationListenerService` 读取活跃通知；未授予通知使用权或服务未连接时返回空列表。
- 剪贴板：`ClipboardManager` 主动读取主剪贴板文本 / 链接；Android 12+ 后台读取受限，读不到返回空，不编造内容。
- 媒体：`MediaSessionManager` 读取当前活跃会话的播放状态、标题、作者、位置与时长；无会话返回空。
- 权限：`requestRuntimePermissions` 拉起系统危险权限弹窗并回传授权结果；`getPermissionStatus` 查询当前授权；通知使用权走系统设置查询与跳转。
- 通道缺失 / 平台异常（`MissingPluginException`、`PlatformException`）时返回空快照，不抛崩。

### 3.2 Windows 本机采集（`DesktopSensorCollector` / `mesh_platform_handler`）

- 经同一 MethodChannel `com.devicemesh/control` 接 Win32 侧车（`windows/runner/mesh_platform_handler.cpp`）。
- 已落地真实读数：电池 `GetSystemPowerStatus`、内存 `GlobalMemoryStatusEx`、存储 `GetDiskFreeSpaceEx`、CPU 占用 `GetSystemTimes` 两次采样、进程列表 `ToolHelp32` 快照（`szExeFile` / `th32ProcessID`；前台归属快照不可靠，`foreground` 置 false，不估算）。
- 蓝牙枚举仍待 WinRT / WMI 实现，未接入前返回空列表，不编造条目；侧车命令分发预留命令名骨架，未落地命令回 `unsupported`，不返回假成功。
- 该侧车为 Win32 C++，需在 Windows 机器编译运行；云端 Linux 无法编译验证。

### 3.3 relay 中继客户端（`RelayClient`）

- 零依赖 `dart:io HttpClient`，与服务端契约对称：`/register`、`/heartbeat`、`/peers`、`/signal`、`/signal`（长轮询收件箱）。
- 普通请求 8s 超时；收件箱长轮询放宽到 28s，避免在服务端 25s 窗口内被本地中断。
- 网络不可达 / 非 2xx / 解析失败统一抛 `RelayException`，由仓库落错误态。
- 在线列表解析为 `PeerDevice`；新配对默认仅 `viewTelemetry` 权限，不臆造扩展授权。
- 周期心跳 / 发现 / 收件箱轮询；心跳超时落 `offline`，连接 / 采集失败落 `error` 并保留错误文案。

### 3.4 命令真实失败与防护

- 未连接通道：返回失败回执，不再报成功。
- 执行超时（10s）：错误码 `timeout`。
- 在途去重：同一「对端 + 命令 + 参数」的请求合并，避免重复点击重复下发。
- 通道异常：捕获并记失败，写入审计。
- 界面禁用：非在线状态下媒体控制条与快捷动作按钮置灰、回调置空。

## 4. 外部后端待补清单（拿到前不接入）

以下信息目前为空。补齐后再按真实接口对接，当前不新增任何后端 endpoint、请求体或字段：

1. **接口文档**：base URL、各接口路径、请求方法、请求 / 响应 JSON 结构、分页与错误结构。
2. **鉴权方式**：配对密钥 / 账号令牌 / 证书 / 局域网免鉴权；令牌获取方式、存放位置与请求头；过期与刷新处理。
3. **数据库结构**：是否有本地或远端存储；若有，表 / 字段定义、类型与约束；没有则明确「无 DB」。
4. **字段映射**：后端 / 系统字段 → 协议模型（`TelemetryMetric`、`ProcessEntry`、`BluetoothDevice`、`MediaState`、`DeviceInfo` 等）的一一对应关系，含单位换算与缺省处理。
5. **目标平台优先级**：先 Android 真机、Windows 桌面，还是双端并行。

## 5. 仍未解决的真实性缺口

| 缺口 | 原因 / 约束 | 验收条件 |
|---|---|---|
| Android 控制项：音量、亮度、闪光灯、响铃、拍照、媒体按键、锁屏 / 注销、组合键、快捷动作、多屏切换 | 原生实现待真机验收；后台触发受系统与厂商 ROM 限制 | 真机逐指令核对权限、后台限制与回执；未授权返回 `denied` |
| 外设角色串流（摄像头 / 麦克风 / 喇叭 / 收音机 / 副屏复用） | 会话模型、方向 / 音频规范 / 视频规范、状态机、入站接纳决策、流通道抽象、会话表化与 UI 入口已落地；副屏为独立角色、本机接收渲染方向；原生采集（WASAPI loopback / AudioRecord / CameraX / 桌面捕获）、编码（Opus/AAC、H.264/H.265）、播放（AudioTrack / 虚拟设备 / 副屏渲染与触摸回传）与虚拟摄像头 / 声卡挂载待侧车接入 | 真机串流接通、码流双向可达并回传会话状态；虚拟设备在会议软件可选；副屏画面与触摸回传双向打通 |
| 输入注入（指针移动 / 点按 / 滚轮 / 拖拽 / 文本） | 系统输入层注入需真机与辅助服务 / 权限验收 | 真机移动、点击、滚轮、拖拽手感与按键映射核对 |
| Windows 侧车采集 / 控制 | 侧车代码未实现；本 Linux 环境无法出 Windows 包 | Windows 工具链真机 / 桌面验收 |
| 外部后端对接 | 接口 / 鉴权 / 库表 / 字段映射未提供 | 见第 4 节清单补齐后对接 |
| 本机稳定设备 ID | UUID v4 已持久化到 `SecretStore`（明文兜底）；密钥级加密（Keystore / DPAPI）后端待原生侧实现后注入 | 重装前稳定；重装后可重置；敏感标识加密存储 |

### 5.1 本轮纯代码层完善（不依赖真机，已 analyze / 单测回归）

| 项 | 落地 |
|---|---|
| 多设备切换 | 仓库新增当前选中对端；概览 / 文件 / 触摸板跟随选中，设备页可点选切换并高亮；首台设备默认选中 |
| 在线态真实判定 | relay 解析不再硬编码在线：优先取服务端 `online` 字段，缺失按 `lastSeen` + 30s TTL 判定；本轮未再出现的本地对端从视图移除，避免离线设备误显在线；中继通道下心跳新鲜即视为可达 |
| 命令结果可见反馈 | 失败 / 超时 / 对端无响应 / 权限不足 / 不支持 / 参数越界分别给出 SnackBar 提示；回执文案收敛到控制层公共函数复用 |
| 控制中状态 | 仓库暴露按对端的在途命令状态；媒体主按钮显示控制中进度，在途期间禁用重复提交（仓库层去重合并同请求） |
| 链路禁用 | 触摸板控制列、媒体条、快捷动作、触控区在链路非在线时回调置空 / 忽略指针；不可用控件置灰 |
| 深色主题 | 补真实暗色 ThemeData（深底 + 深色玻璃 + 提亮文字图标）；双端 `darkTheme` 跟随系统；玻璃面板与背景渐变随明暗切换 |
| 键盘导航 | 桌面端数字键 1–5 切换导航页；导航骨架捕获焦点 |
| relay 服务端自动化测试 | 用内置 `node:test` 固化：注册互见与自身排除、未注册发送方 403、非法/超长标识 400、info 脏类型回落、投递取走、未注册不被登记、健康检查；`apps/relay` 可 `npm test`。鉴权密钥支持实例注入，覆盖缺/错 token 401、正确 token 放行、超长请求体被丢弃；`analyze.yml` 已把 relay `node:test` 纳入 CI 门禁 |
| P2P 直连协议骨架 | `p2p_frame` 实现 TCP 换行 JSON 帧编解码与流式分块解码器（残片保留、脏帧丢弃、单帧 16KiB 上限）；`P2pDirectChannel` 与中继通道同构：在途去重、回执唤醒、超时分类、遥测/状态流、释放收口；发送出口可注入，真机 Socket 接入点预留 |
| 命令参数校验补全 | 调度器补饱和度、剪贴板内容、闪光灯开关类型等参数边界；越界 / 缺参 / 类型不符统一回 `invalidArg`，并补对应单测 |
| 命令不可达守卫 | `sendCommand` 下发前先校验会话存在且在线；不可达目标直接返回失败，不向通道投递；补在途去重、超时分类回归用例 |
| 外发与历史边界补测 | 通知 / 媒体 / 显示器 / 概览外发封装的投递守卫与身份回写补测；历史缓冲多键隔离、容量上限、序列不可变用例 |
| 命令参数校验补全 | 调度器补齐亮熄屏、进程启停、外设类型、快捷键修饰键、双击标记等剩余命令的类型 / 范围边界；越界 / 缺参 / 类型不符统一回 `invalidArg`，补对应单测 |
| P2P TCP 链路层 | `P2pTcpLink` 以可注入 Socket / ServerSocket 工厂对接帧编解码：客户端主动建链 + 指数退避重连，服务端监听接受连接；提供到通道发送出口的适配器；本地回环帧双向往返自测通过。WebRTC 打洞与真机 Socket 生命周期接线仍待联调 |
| 敏感标识存储抽象 | `SecretStore` 接口 + `PlainSecretStore` 明文兜底，预留原生加密注入点；设备 ID、中继令牌改走敏感存储，普通设置 JSON 不落明文令牌；可注入加密后端替换，上层与设置模型无感 |
| 直连链路仓库装配 | `MeshRepository.attachDirectLink` 把 `P2pTcpLink` 装配为 `P2pDirectChannel`：入站帧回灌收件箱（缺 `from` 按装配 `peerId` 回填），链路状态映射 online / connecting / offline 并同步通道状态；释放旧链路并在 `dispose` 收口；补回灌与身份回填单测 |
| 审计渠道标签区分 | 命令调度、未知信令、越权收件箱三处审计的渠道标签按会话 `channel` 映射 `lan` / `relay`，无会话回落 `unknown`，不再硬编码 `relay`；越权回执与未知信令的 requestId 前缀跟随渠道标签 |
| 入站路径补测 | 补未知信令审计标签 / 前缀、入站配对回包（accepted 纳入网格、declined 清理待确认）、入站 capability 更新会话能力、入站 ack 唤醒在途命令并写最近回执的仓库单测；relay 补收件箱超上限丢弃最旧、`payload` 缺省回落 `data` 的边界用例 |
| 命令校验边界回归 | 调度器补亮度 / 显示器切换 / 指针移动 / 滚轮 / 拖拽 / 文本输入 / 外设停止 / 剪贴板 content 兜底 / 进程结束 / 快捷键缺定义等未覆盖校验分支的单测；31 条命令权限映射经遍历测试守住，无悬空命令 |
| 告警冷却与遥测共享补测 | 补冷却窗口内重复超阈不重复入库告警的仓库单测；补遥测共享关闭时不发 telemetry / processes / bluetooth、能力声明仍照常发送的边界用例 |
| 双端统一设备网格与概览互视 | 设备页本机卡片置顶并与对端并列，本机不挂权限面板 / 解除配对 / 自控入口；概览指标、进程、蓝牙、显示器、概要、媒体、趋势跟随当前选中设备（选中本机看本机、选中对端看对端），顶部切换条列出本机与全部对端；骨架以 `ListenableBuilder` 订阅仓库，对端上线 / 遥测 / 回执 / 告警变更驱动重建，修复仓库无监听者导致界面停留在首次快照（不刷新 / 卡屏观感）；补本机恒在、本机无解除配对、对端 ↔ 本机切换、概览切换条的 widget 测试 |
| 界面文案收敛 | 移除设置页纯解释性副标题与冗长空态 / 引导说明，仅保留禁用状态与权限边界提示；空态统一为短句，降低模板化观感 |
| 外设串流会话骨架 | 协议层外设串流会话模型：方向 source/sink、音频规范采样率/声道/位宽/编码/缓冲、视频规范分辨率/帧率/编码/码率、状态机 idle/negotiating/active/stopped/error、入站接纳状态 pending/accepted/rejected、错误信息；角色含摄像头/麦克风/喇叭/收音机/副屏扩展，副屏与喇叭为本机接收（sink）方向；控制层提供 `StreamChannel` 二进制流通道抽象与会话控制器（含入站同意 / 拒绝迁移）；仓库按 `peerId:role` 会话表管理多角色并发，`startPeripheral` / `stopPeripheral` 启停并下发 `peripheralStart` / `peripheralStop`，视频角色携带视频规范、音频角色携带音频规范透传信令；入站 `peripheralStart` 经权限 / 参数 / 执行回执通过后才登记待接纳会话（未授权、参数非法或不支持的请求不进入待接纳表），提供同意 / 拒绝入口并回停止信令；`handleInboxMessage` 返回 Future 以便等待命令回执落定；重复发起同角色会话先释放旧控制器；`dispose` 清空外设会话表；角色→方向映射收敛到协议层 `defaultDirectionFor` 单一来源；仓库可注入本地执行器便于边界单测；调度器补齐外设角色、方向合法性与规范字段类型校验；概览挂出五类卡片，未接入角色开关禁用；双端 `main.dart` 预留 `peripheralRoles` 接入点（原生未落地前保持空）；补状态机、音频/视频规范兜底、接纳决策、会话 JSON 往返与仓库启停/方向透传/入站接纳/未授权不登记单测。原生采集编码播放、副屏触摸回传与虚拟设备挂载为待侧车接入项 |
| 代码质量收口 | 移除零引用的旧 `PeripheralCapability` 死类；relay 请求体超限显式回执 413 并修 Promise 悬挂，补离线目标 `delivered:false` 与超身体用例；解绑对端时清理在途命令映射、不回写孤儿回执；补对应仓库与服务端单测 |
| 启动闪退与图标打包修复 | Android Manifest 补 `CHANGE_WIFI_MULTICAST_STATE` 组播权限，原生组播锁 `acquire` 包 `SecurityException` 降级守卫，缺权限不阻断启动；双端 `pubspec.yaml` 补 `uses-material-design: true`，否则 release 包不打包内置 `MaterialIcons-Regular.otf`，所有图标渲染成缺字形方框；APK 解包确认 `assets/flutter_assets/fonts/MaterialIcons-Regular.otf` 与字体清单已落包 |
| 局域网发现加固与手动直连兜底 | 发现宣告同时发定向广播（`255.255.255.255:37021`）与组播兜底地址（`239.255.255.250`）；收包 / 解析异常不再静默，补可后置日志回调与 `lastError` / 收发计数观测字段；仓库回灌发现运行状态，错误与异常入审计；配对弹窗新增「手动直连」`IP:端口` 输入行，自动发现失败时可直连 `host:37022` 兜底。Dart:io `RawDatagramSocket` 不暴露组播组加入 / 退出接口，组播当前仅作发送兜底，真正组播组加入待原生侧车；Manifest 另补 `ACCESS_NETWORK_STATE` |
| 本地网络 / 附近设备权限适配 | Android 16(API36) 本地设备发现受 `NEARBY_WIFI_DEVICES` 管控，Android 17(API37) 起改用 `ACCESS_LOCAL_NETWORK`；缺对应运行时权限时本地 UDP 发包被系统拦截并返回 EPERM(errno=1)。Manifest 声明两权限（`NEARBY_WIFI_DEVICES` 限 maxSdk36、`neverForLocation`），原生按 SDK 版本组装运行时申请数组；仓库启动发现前经桥接校验权限，未授予时拉起一次授权并在诊断面板给出中文提示，保留中继 / 手动直连兜底；补权限判断纯函数单测 |
| 配对邀请可见性与状态回显 | 入站待确认邀请在设备页导航项叠加数量角标，非设备页顶部展示提示条并可一键跳转；本机发出邀请后弹窗按钮按仓库回执状态回显「等待确认 / 已接受 / 已拒绝 / 已过期」，随仓库通知自动刷新，不再停留在静态「已邀请」；发出表随解绑对端清理，终态记录按 TTL 回收；补发出邀请登记 / 回执状态迁移 / 解绑清理的仓库单测 |
| 外设禁用文案如实化 | 外设卡片禁用时区分原因：未选对端显示「选择对端设备后可用」，已连但角色原生管线未接通显示「该外设管线尚未接通」，避免误读为连接问题；可用判定仍取本机能力声明，未接通角色不暴露为可用入口（红线不变） |
| 麦克风媒体链路 Dart 管线 | 新增二进制音频帧信封（`magic DM` + 版本 + flags + 编码 + 序号 + 毫秒时间戳 + 载荷长度 + 载荷，大端，16KiB 载荷上限）与流式拆帧器（粘包 / 半包 / 坏魔数重同步 / 超长判脏计数）；`BinaryStreamChannel` 实现 `StreamChannel`，出站成帧写出、入站拆帧流出，未打开 / 空载荷静默丢弃；仓库按 `peerId:role` 挂载 / 取用 / 释放码流通道，重复挂载先关旧通道，停止会话与解绑对端时统一关闭；原生 `onAudioFrame` 帧只路由到本机 source 方向麦克风会话；Android 补 `RECORD_AUDIO` 运行时授权与 `AudioRecord` 采集循环骨架，Windows 回放占位回 unsupported；补编解码往返 / 粘包半包 / 坏帧判脏 / 通道开关丢弃 / 通道挂载释放与帧路由单测 |
| 扬声器回传链路 Dart 管线与 sink 回放桥接 | 帧路由泛化：原生采集帧按本机 source 方向送对应会话通道，不再限麦克风；sink 会话（手机外放）激活后订阅通道入站帧，经 `playAudioFrame` 推原生回放桥接，未挂桥接 / 原生未实现静默忽略，不伪造回放成功；停止会话、解绑对端、`dispose` 统一取消回放订阅并关闭通道；Android 落地 `AudioTrack` 回放骨架（首帧惰性创建 44.1kHz 单声道 PCM16，`write` 外放，`onPause` / `onDestroy` 释放）；Windows 侧车补 WASAPI loopback 采集占位（启动回 unsupported、停止无资源即成功）与回放占位；补 sink 入站帧推回放、source 会话不挂回放的仓库单测 |
| 原生采集 / 回放启停接线 | 会话进入 active 或入站被接纳后，按角色与方向经桥接拉起原生采集（麦克风 `startMicCapture`、摄像头 `startCameraCapture`、副屏 `startScreenCapture`）；停止会话、拒绝入站、解绑对端、`dispose` 时统一停采集并释放 sink 回放轨道（`stopMicCapture` / `stopCameraCapture` / `stopScreenCapture` / `stopSpeakerPlayback`）；桥接缺失或调用失败静默忽略，不伪造启停成功；补 source 启动方法调用与 sink 回放仅触发一次的桥接单测。真实编码（Opus/AAC、H.264）、WASAPI loopback 与虚拟设备挂载仍待原生侧车落地 |
| 摄像头预览回传管线与 sink 渲染桥接 | 采集帧按音频 / 视频角色分流：音频帧只送麦克风 / 扬声器会话，视频帧只送摄像头 / 副屏会话，互不串流；sink 摄像头 / 副屏会话订阅通道入站帧，经 `renderVideoFrame` 推原生渲染并携带视频规范，未挂桥接 / 原生未实现静默忽略；停止会话、解绑对端、`dispose` 统一取消渲染订阅并关闭通道；原生回调新增 `onVideoFrame` 上行入口；Android 注册 Camera2 采集与渲染桥接占位（校验相机授权，真实 ImageReader 预览帧循环待真机落地）；Windows 补视频渲染与摄像头 / 桌面采集占位；补 sink 推渲染、音视频帧角色分流的仓库单测 |
| 副屏扩展链路与触摸回传 | 视频规范随会话透传信令，副屏 sink 会话复用 `renderVideoFrame` 渲染桥接；触摸回传入仓：`sendPointerInput` 仅放行指针移动 / 点击 / 滚轮 / 拖拽 / 文本输入命令，非输入类命令拒绝并回 `invalidArg`，避免越权控制；Android 注册 MediaProjection 屏幕采集占位（授权与 VirtualDisplay 帧循环待真机落地），Windows 补桌面复制屏幕采集占位；Manifest 补 `FOREGROUND_SERVICE_MEDIA_PROJECTION` 前台服务类型；补副屏 sink 推渲染、触摸回传放行 / 拒绝的仓库单测 |
| 编码集合能力声明与交集协商 | `DeviceCapability` 新增 `supportedAudioEncodings` / `supportedVideoEncodings`（JSON 往返、未知枚举过滤）；`negotiateAudioSpec` / `negotiateVideoSpec` 增加双端编码集合参数，两端集合均非空走 `commonAudioEncoding` / `commonVideoEncoding` 交集，否则回落旧单条 spec；一端规格为 null 仍走集合交集，双 null 回落默认编码；规格模型补 `copyWith` 与值相等；双端 `main.dart` 仅声明裸帧兜底编码（音频 PCM16、视频 rawYuv），压缩编码未落地不声明，`peripheralRoles` 保持空 |
| 视频帧信封与通道双信封分离 | 对称音频信封新建 `video_stream_codec.dart`：`VideoFrame`、`encodeVideoFrame`、`VideoFrameDecoder`（帧头 codec/seq/ts/len + 关键帧位，粘包 / 半包 / 坏魔数重同步 / 超长判脏，256KiB 载荷上限）；通道按 `StreamFrameKind {audio, video}` 选对应信封与编码空间，修复原硬绑音频信封、视频帧被错包成音频帧头的缺陷；视频通道支持关键帧回调，音频行为保持兼容 |
| 帧序号丢包 / 乱序统计与质量回填 | 接口新增 `StreamFramePacket {payload, seq}` 与默认空出口 `inboundPackets`；通道入站帧同时带出信封序号；仓库 `_FrameSample` 按序号缺口累计丢失 / 到达帧数，乱序重复不计丢包且不回退基线序号，缺口封顶 60 防脏序号刷爆；`packetLoss` 回填 `StreamQualityStats`，与抖动一并分级 good / fair / poor |
| 重连恢复路径守卫补测 | 控制器补单测：多次断线累计 `reconnectAttempts`、restore 后归零并清断线时间；终态 stopped/error 不被 reconnect/restore 翻转；非重连态 restore 不生效；对齐串流场景重连状态机守卫，无业务逻辑改动 |
| 外设质量行上屏丢包率 | 外设卡片质量行追加丢包段（>0.05% 才显示），与 fps/码率/抖动/分级配色一致；缓存质量行 Widget 避免重复构造；补零丢包 / 有丢包 widget 用例 |
| 遥测空态可读区分 | 仓库登记曾收到遥测帧的设备标记，解绑对端清除；概览空态：在线未收到提示"已连接，尚未收到对端遥测"，收到过但无指标提示"对端暂无可读指标"，离线 / 本机保持空态；补遥测标记置位 / 清除仓库单测 |
| 串流桥接时序与采样清理 | 通道先于会话挂载时，发起 sink 会话激活后重挂 sink 回放桥接，与入站同意路径对齐；停止单会话时清掉旧质量采样窗口，避免重连同角色残留上一段会话的字节 / 帧数；补通道先挂载时序、采样清理两条仓库单测 |
| 本机采集超时兜底 | 单轮本机采集（指标 / 进程 / 蓝牙）并行发起并各带 3 秒超时，超时回落空列表并释放采集锁，下一轮自动重试；避免原生桥接一轮不回包时永久占用 `_localBusy`、后续轮询全被挡、链路状态长期卡在「建立中」。超时阈值可经 `startLocalPolling(collectTimeout:)` 注入；超时定时器纳入仓库可取消清单，dispose 统一取消，不残留挂起定时器；补挂起采集器不卡建立中的仓库单测。注意：此为防卡死兜底，本机读数能否出来仍取决于真机侧车桥接是否生效 |
| 发现包拒绝原因细分 | 局域网收包解析失败不再笼统报「无法识别」，区分 JSON 解码失败 / 包体非对象 / 缺少 deviceId / type 非 announce / 本机自环；自环包不计数不打日志，外部包在诊断面板打印具体原因；补对应纯函数单测，便于真机定位是协议不符还是跨网段噪声包 |
| 手动选中锁定与本机视图状态隔离 | 仓库记录 `_userPickedPeer`：`selectPeer` 置位后，后续对端心跳 / 状态刷新不再自动把选中切回对端，避免切回本机面板后被下一条消息抢占；横幅选中本机时以本机读数推导状态（有指标在线、无指标「正在采集本机数据…」），不套用对端直连 / 中继的 connecting / offline，避免本机面板被对端握手状态污染成「正在建立链路」；补手动切回本机后刷新不抢占的仓库单测 |
| 原生桥接顶层异常保护 | Android `getTelemetry` / `getBluetooth` 桥接加 try/catch，个别 ROM 系统服务异常时回 error 而非静默挂起不回包；Dart 侧接住 PlatformException 返空快照，配合本机采集超时兜底，避免永久占用采集锁 |
| 服务端直连出站通道挂载 | 修复被动连入一方（服务端监听）只回灌入站帧、未挂出站通道导致本机遥测 / 进程 / 蓝牙 / 能力全部发不出去（对端显示「已连接，尚未收到对端遥测」）：服务端在首个入站帧到达后装配 `P2pDirectChannel` 并接入仓库，已有中继 / 客户端通道时不覆盖；补服务端首帧挂通道、不覆盖中继的仓库单测 |
| 骨架子树随仓库通知即时重建 | 修复开关点击 / 链路状态变更后界面停在旧快照、需切换标签页 `setState` 整棵 `build` 才刷新的问题：根因是 `IndexedStack` 与其内各页面在 `ListenableBuilder` 外层构造一次，notify 后 builder 重建时传入缓存的旧 body 实例，子树不重新 build；改为在 builder 内构造 `body` / `hostedBody`，每次仓库通知都重建页面读到最新状态。入站待确认邀请的提示条与设备页卡片同样随此即时可见；补设置开关即时同步、邀请提示条与卡片即时可见的 widget 测试 |
| 发现报文 EPERM 诊断可读化 | UDP 广播 / 组播发送被系统拒绝（`SocketException: Operation not permitted, errno = 1`，EPERM）时，诊断不再裸抛原始异常：映射为可读中文提示，指向附近设备 / 本地网络权限未授予或当前仅有移动数据未连 WiFi，并保留原始报错便于排查；未检测到局域网网卡时另给「无法广播发现、可手动直连」提示。EPERM 真机根因（权限被拒 / 未连 WiFi / ROM 后台 UDP 限制）仍需真机按提示确认，手动 TCP 直连（`IP:37022`）可绕过 UDP 发现 |

### 5.2 仍遗留、待后续处理（部分需真机 / 原生）

| 遗留项 | 约束 |
|---|---|
| 真机权限被拒引导 | 运行时权限申请与状态查询通道已落地（`requestRuntimePermissions` / `getPermissionStatus`）；被拒后的二次引导文案与流程待真机验收补全 |
| 通知 / 剪贴板 / 媒体真机读数 | 对应原生读取通道与 Dart 采集出口已落地；需在真机授予通知使用权、前台读取后核对真实条目 |
| 输入注入 / 外设串流 / 拍照 / 锁屏重启 | 需辅助功能 / 设备管理员等特殊权限，真机逐项验收；不在普通应用内强制执行关机 |
| 麦克风回传链路（首条媒体链路） | Dart 层已落地：二进制音频帧信封（魔数 / 版本 / 编码 / 序号 / 时间戳 / 长度）、`BinaryStreamChannel` 成帧拆帧转发、会话 ↔ 通道挂载 / 取用 / 释放、原生采集帧路由到 source 麦克风会话；Android `AudioRecord` 44.1kHz 单声道 PCM16 采集循环骨架（`RECORD_AUDIO` 运行时授权，`onAudioFrame` 上行，生命周期释放）；Windows `playAudioFrame` 占位回 unsupported。**待真机 / 侧车**：独立音频 TCP / UDP socket 装配、Opus / AAC 编码、WASAPI 回放渲染、断线重连与抖动缓冲；云端 Linux 无法交叉编译与真机验证 |
| 扬声器回传链路（电脑声音 → 手机外放） | Dart 层 sink 回放桥接已落地：sink 会话订阅通道入站帧推 `playAudioFrame`，source 会话不挂回放；Android `AudioTrack` 回放骨架（首帧惰性创建、`write` 外放、生命周期释放）；Windows loopback 采集与回放均为占位。**待真机 / 侧车**：WASAPI loopback 系统声音采集、独立音频 socket 装配、采样规格与编码对齐（当前固定 44.1kHz 单声道 PCM16）、抖动缓冲与断线重连；云端 Linux 无法交叉编译与真机验证 |
| 摄像头预览回传链路（采集画面 → 对端显示） | Dart 层音视频分流与 sink 渲染桥接已落地：视频帧只送摄像头 / 副屏会话，sink 会话推 `renderVideoFrame` 并携带视频规范；Android / Windows 视频采集与渲染均为占位。**待真机 / 侧车**：Android Camera2 ImageReader 预览帧循环与编码、Windows 摄像头 / 桌面捕获（Media Foundation / Desktop Duplication）、H.264/H.265 编码与解码渲染、独立视频 socket 装配、抖动缓冲与断线重连；云端 Linux 无法交叉编译与真机验证 |
| 副屏扩展链路（投屏到对端屏幕 + 触摸回传） | Dart 层视频规范透传、sink 渲染桥接与触摸回传入口已落地：`sendPointerInput` 仅放行输入类命令；Android MediaProjection 采集、Windows 桌面复制采集与双端渲染均为占位。**待真机 / 侧车**：MediaProjection 授权 + VirtualDisplay 屏幕帧循环、Windows Desktop Duplication 抓屏、H.264 编码解码渲染、扩展屏触摸坐标映射回传、独立视频 socket 装配、抖动缓冲与断线重连；云端 Linux 无法交叉编译与真机验证 |
| Windows 蓝牙枚举 | 侧车进程列表已用 `ToolHelp32` 快照落地源码；蓝牙枚举仍依赖 WinRT 异步 API / WMI，待 Windows 编译运行后验收；云端 Linux 无法交叉编译 |
| 桌面双向被控链路 | 桌面定位为双向节点（控制 + 被控）；仓库被控命令调度、回执回送链路已与手机对称，`platformBridge` 已接入；侧车命令分发仅留命令名骨架，受控命令的真实 Win32 执行映射待 Windows 真机落地验收 |
| LAN P2P 直连自动装配 | 双端启动常驻 TCP 监听（端口 37022）；LAN 宣告包携带 `tcpPort`，发现对端后按设备 ID 字典序由较小一方主动连出，接入 `P2pDirectChannel` 回灌收件箱；已接中继时出站仍走中继，不另建直连；通道释放后状态 / 遥测回调静默忽略。真机 Socket 生命周期、断线对齐、模拟器 NAT 入站受限与 WebRTC 打洞仍待真机 / 桥接网络联调 |
| 原生加密存储后端 | `SecretStore` 抽象与明文兜底已落地；Android Keystore / EncryptedSharedPreferences、Windows DPAPI 的加密实现待原生侧落地后注入替换 |
| 多语言（i18n） | 界面文案当前为硬编码中文，未抽离多语言层；当前阶段评估为过度工程，暂缓，待界面稳定后再引入文案骨架逐屏迁移 |

## 6. 联调步骤（本机 relay 链路）

1. 启动中继：`node apps/relay/src/index.js`（端口可用 `PORT` 覆盖）。
2. 在两端 `main.dart` 的 `_relayBaseUrl` 填入同一局域网中继地址，如 `http://192.168.1.10:8760`；留空则仅本机采集、不连中继。
3. 分别构建 / 运行 Android 端与桌面端（桌面包需 Windows 工具链出包）。
4. 验证：`/peers` 互见对端；收件箱可收发信令；离线时链路横幅转离线并自动重连；离线 / 失败时命令按钮置灰。

### 6.1 纯局域网直连（无中继）

1. 两端不填中继地址，启动后各自在 TCP 37022 端口常驻监听；UDP 37021 宣告包携带 `tcpPort`。
2. 发现对端后由设备 ID 字典序较小一方主动连出，连接成功即接入控制通道，可发起配对与命令。
3. **网络前提**：两端需处于同一二层网段且互放入站端口（UDP/TCP 37021、TCP 37022）。
4. **模拟器注意**：MuMu / 雷电等默认 NAT 模式下，宿主 → 模拟器入站连接常被拦截，可能出现单向发现。需将模拟器切到桥接 / 直连模式与宿主同网段拿独立 IP，或改用真机连同一 WiFi；仍不通时优先用本机中继链路（第 6 节）兜底。

## 7. 真实数据验证方法

- **静态**：`flutter analyze packages apps` 零 issue。
- **单测 / 组件测试**：协议、采集、控制、UI、应用仓全量通过；覆盖无通道失败、卸载未接桥接 `unsupported`、本机采集入库、relay 条目解析兜底。
- **真机**：对照系统设置核对电量、温度、内存、进程列表；控制指令逐项确认权限与回执；无权限操作返回 `denied` 而非假成功。
- **中继**：`/health`、`/register`、`/heartbeat`、`/peers`、`/signal` 收发闭环；断网后状态落 `offline`，恢复后自动回 `online`。
