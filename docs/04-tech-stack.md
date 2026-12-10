# 04 · 技术选型

> 结论先行：**Flutter + Dart** 为主工程栈；端侧系统能力走原生通道；**信令/中继服务**先占位，协议与通道抽象先行。

## 1. 选型总览

| 层 | 选型 | 理由 |
|---|---|---|
| 客户端 UI/主工程 | Flutter 3.27+ / Dart 3.x | 一套代码覆盖 Android 与 Windows（后续可扩 Web/macOS/Linux）；Impeller 渲染稳定，面板与动效一致性好 |
| Monorepo 管理 | Melos + Dart workspace | 多包共享协议/采集/控制/UI，版本与发布统一 |
| Windows 采集 | 原生侧车（C# 或 Rust）+ 传感器读取 | 内核传感器、SMART、进程与功耗数据需要原生权限；Flutter 通过 MethodChannel/FFI 调用 |
| Android 采集 | Kotlin 原生通道 | BatteryManager / UsageStatsManager / PackageManager；Shizuku 作为可选增强通道 |
| 信令与设备发现 | MQTT 或 WebSocket 服务 | 轻量、出站连接即可；心跳、在线状态、端点交换 |
| P2P 数据通道 | WebRTC DataChannel | 低延迟控制指令直连；NAT 穿透靠 STUN，失败回落 TURN/自建中继 |
| 远程桌面串流 | WebRTC 媒体流（V2 可选） | 首发不做高清串流，预留通道 |
| 本地存储 | SQLite（sqflite / drift 任选） | 遥测快照、历史事件、审计日志 |
| 服务端占位 | Node.js / Go 二选一（V1 定） | 首发仓库只留 `apps/relay` 骨架与说明 |
| 云端开发 | GitHub Codespaces + devcontainer | 环境固化在仓库，换机/换人不装环境 |
| 在线编译 | GitHub Actions | 分析检查、APK、Web、Windows 包分工作流构建 |

## 2. 为什么是 Flutter 而不是其他

| 候选 | 结论 | 说明 |
|---|---|---|
| Flutter | ✅ 采用 | 移动端与桌面端覆盖最均衡；UI 一致性与动画能力强；插件生态成熟；AOT 编译性能好 |
| Compose Multiplatform | 备选 | Kotlin 系贴合 Android 背景，但桌面端成熟度与跨端一致性略逊，留作后续评估 |
| Tauri 2 | 备选 | 包体最小、内存占用低，但移动端支持较新，UI 依赖 Web 技术栈；不作为首发主栈 |
| 纯原生分端 | 不采用 | 性能上限高但双端重复建设，协议/UI 维护成本翻倍；首发体量不划算 |

## 3. 端侧能力实现方式

### 3.1 Windows 客户端（Flutter 壳 + 原生采集）

| 能力 | 实现路径 | 备注 |
|---|---|---|
| CPU/GPU 占用、内存 | 原生侧车调用系统性能计数器 | 可参考 LibreHardwareMonitor 的开源采集思路 |
| 温度 / 风扇 / 电压 / 功耗 | 传感器读取（内核驱动接口） | 不同硬件覆盖度有差异，采集失败要优雅降级 |
| 磁盘 SMART 健康度 | 存储控制器 SMART 读取 | SSD/HDD 分别处理 |
| 进程/服务列表与占用 | 系统进程枚举 + CPU/内存快照 | 区分前台/后台、给出占用排序 |
| 音量/亮度/显示控制 | 系统音频/显示接口 | 亮度走显示器控制接口 |
| 进程启停 | 创建进程 / 结束进程 | 需对应权限，拒绝时返回明确错误 |

### 3.2 Android 客户端（Flutter 壳 + Kotlin 通道）

| 能力 | 实现路径 | 权限/约束 |
|---|---|---|
| 设备基础信息 | Build 字段、DisplayMetrics | 分辨率、刷新率、型号等 |
| 电池状态/温度/电量 | BatteryManager 广播 | 真实 SOH 被系统 API 锁定，免 Root 不可得；见风险文档 |
| 内存/存储占用 | ActivityManager / 存储统计 | 需对应使用权限 |
| 已装应用与权限声明 | PackageManager | 列出声明权限，不等于使用记录 |
| 敏感权限使用情况 | UsageStatsManager / AppOps 可见部分 | 受系统限制，不承诺全量 |
| 后台/近期活动 |  Usage Access 权限下的近期任务 | Android 版本差异需做兼容降级 |
| 可选增强：直读 BMS | Shizuku（免 Root 提权 shell） | 非必须通道，按设备可用性启用 |

### 3.3 通道通信约定

- Flutter 与原生之间通过 **MethodChannel**（调用/回调）或 **FFI**（高性能数据）通信。
- 原生采集结果统一映射为 `ds_protocol` 中的标准遥测模型，UI 不直接感知平台差异。
- 平台不支持的指标返回 `unsupported`，界面隐藏对应卡片，不显示假数据。

## 4. 通信架构细节

### 4.1 信令服务（Signaling）
- 职责：设备注册、在线/离线心跳、会话建立时交换 SDP 与 ICE candidate、中继地址下发。
- 协议：MQTT（主题按设备 ID 隔离）或 WebSocket（JSON 消息）。
- 不做：业务数据转发、遥测存储、账号体系管理（首发极简）。

### 4.2 P2P 通道（WebRTC）
- DataChannel 承载：遥测、命令、文件分片、回执。
- ICE：公共 STUN 优先；打洞失败时使用 TURN 或自建中继转发。
- 加密：WebRTC 自带 DTLS/SRTP；命令级签名作为应用层补充。

### 4.3 中继服务（Relay）
- 首发骨架：接收已建链会话的兜底转发请求，加密透传，不落地。
- 部署形态：可 Docker 容器化；后续可按家庭/办公网络实例化。

## 5. 代码组织（monorepo）

```
device-mesh/
├── apps/
│   ├── mobile/        # Flutter Android 应用
│   ├── desktop/       # Flutter Windows 应用
│   └── relay/         # 信令/中继服务骨架
├── packages/
│   ├── ds_protocol/   # 消息协议、设备模型、命令与权限位枚举
│   ├── ds_sensor/     # 采集抽象与平台适配接口
│   ├── ds_control/    # 控制通道抽象、连接状态、重连逻辑
│   └── ds_ui/         # 共享主题、组件、面板卡片
├── infra/
│   └── wol-gateway/   # WoL 中继说明与脚本占位
└── docs/
```

## 6. 关键依赖原则

1. **稳定优先**：首发只选成熟维护的依赖，避免实验性库阻塞主线。
2. **可替换**：通信、存储、采集均通过抽象接口接入，便于替换实现。
3. **体积克制**：桌面端包体与内存占用作为验收项；移动端后台耗电受控。
4. **免费/本地可跑**：开发与构建优先使用免费额度与本地工具，不依赖付费会员/积分服务。

## 7. 工具链与版本基线

| 工具 | 基线 | 说明 |
|---|---|---|
| Flutter | 稳定渠道（LTS 兼容版本） | CI 用 `subosito/flutter-action` 固定版本 |
| Dart | 跟随 Flutter 稳定版 | — |
| Melos | 最新稳定 | 多包脚本与发布 |
| JDK（Android 构建） | 17 | CI 与 devcontainer 一致 |
| Node.js（relay/工具链） | 20 LTS | 服务端骨架使用 |
| 操作系统目标 | Windows 10/11；Android 9+ | 低版本系统做兼容降级 |
