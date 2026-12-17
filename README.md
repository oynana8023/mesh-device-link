# DeviceMesh · 多设备监控与互控网格

> 把自己拥有的电脑、手机连成一张**可观测、可互控**的设备网格：在任意一台设备上看清其他设备的硬件与运行状态，并按授权粒度互相下发指令、只读互访文件。

- **首发平台**：Windows + Android（iOS 受沙盒限制，暂不纳入）
- **主工程栈**：Flutter / Dart，Melos 管理 monorepo
- **互联方式**：局域网 P2P 优先，公网云端中继兜底
- **开发方式**：本地环境已配置工具链；云端 Codespaces / GitHub Actions 为可选远程方案

## 目录结构

```
device-mesh/
├── apps/
│   ├── mobile/          # Flutter Android 客户端
│   ├── desktop/         # Flutter Windows 客户端
│   └── relay/           # 信令 / 中继服务骨架（V1 实现）
├── packages/
│   ├── ds_protocol/     # 消息协议、设备模型、命令与权限位枚举
│   ├── ds_sensor/       # 采集抽象、指标键元数据与短时历史缓冲
│   ├── ds_control/      # 控制通道抽象、连接状态与回执
│   ├── ds_ui/           # 共享主题、液态玻璃面板、开关与看板组件
│   └── ds_app/          # 应用层状态仓与双端复用页面
├── infra/
│   └── wol-gateway/     # WoL 网络唤醒中继说明与脚本占位
├── docs/                # 立项方案文档（PRD / 架构 / 选型 / 路线 / 风险 / 安全 / CI）
├── .devcontainer/       # Codespaces 云端开发环境配置（可选）
└── .github/workflows/   # 在线编译工作流（可选）
```

## 本地开发环境基线（当前已配置）

| 组件 | 版本 / 路径 | 说明 |
|---|---|---|
| Flutter | 3.50.2 · `$HOME/flutter` | stable 渠道 |
| Dart | 3.14.2 | 跟随 Flutter |
| JDK | 17 · `$HOME/jdk17` | Android 构建要求 17+ |
| Android SDK | `$HOME/android-sdk` | platform-tools、build-tools 34/35/36、platforms 33/34/35/36 |
| Node | 22 · `apps/relay` | 零依赖信令 / 中继服务 V1 实现 |

> 环境变量已写入 `~/.bashrc`；新开终端自动生效。若系统目录被重置导致 JDK 丢失，需重装 `openjdk-17-jdk-headless`。

## 快速开始

### 1. 拉取依赖并分析

```bash
# 根目录（使用 melos）
dart pub global activate melos
melos bootstrap      # 解析所有包依赖
melos analyze        # 静态分析
```

### 2. 构建产物

```bash
# Android Release APK（当前环境可出包）
cd apps/mobile
flutter pub get
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk

# Web
cd apps/mobile && flutter build web

# Windows 安装包
# ⚠️ Flutter Windows 桌面程序必须在 Windows 工具链构建；
#    Linux 环境无法交叉编译，需在 Windows 机器或 Windows Runner 上执行：
cd apps/desktop && flutter build windows --release
```

### 3. 运行测试

```bash
# 共享包协议 / 采集 / 控制 / UI / 应用仓
flutter test packages/ds_protocol packages/ds_sensor packages/ds_control \
  packages/ds_ui packages/ds_app

# 双端壳
cd apps/mobile && flutter test
cd apps/desktop && flutter test

# 中继服务端（Node 内置 node:test，零依赖）
cd apps/relay && npm test
```

## 文档导航

| 文档 | 内容 |
|---|---|
| [01 · PRD](docs/01-prd.md) | 定位、痛点、用户故事、范围与目标 |
| [02 · 竞品对标](docs/02-competitive-analysis.md) | 监控/远程控/生态协同产品对比与差异化 |
| [03 · 系统架构](docs/03-architecture.md) | 分层架构、组网拓扑、数据流、协议骨架 |
| [04 · 技术选型](docs/04-tech-stack.md) | Flutter、端侧通道、通信栈与依赖原则 |
| [05 · 功能清单](docs/05-feature-list.md) | P0/P1/P2 分级功能与约束 |
| [06 · 路线图](docs/06-roadmap.md) | M0→V3 分期里程碑与验收标准 |
| [07 · 风险与约束](docs/07-risk-and-constraints.md) | 平台硬约束、风险登记与合规底线 |
| [08 · 安全权限模型](docs/08-security-permission-model.md) | 权限位、授权矩阵、审计与文件只读规则 |
| [09 · 云端开发与 CI](docs/09-cloud-dev-and-ci.md) | Codespaces 环境、Actions 工作流与质量门禁 |
| [10 · 桌面集成](docs/10-desktop-integration.md) | 自启开关、内置卸载清理、零配置交付形态 |
| [11 · 原生侧车](docs/11-native-sidecar.md) | 采集/控制通道接口、命令映射与验收清单 |
| [12 · 用户诉求与功能延伸](docs/12-user-needs-and-extension.md) | 远控/监控/协同调研、能力边界与 P0/P1/P2 延伸 |
| [13 · 双端横竖屏响应式](docs/13-responsive-ui.md) | 平台×方向×宽度断点矩阵、导航与看板布局规则 |
| [14 · 真实数据源接入](docs/14-real-data-integration.md) | 假数据清理、本机采集与中继接入、后端待补清单与真实性缺口 |
| [15 · 外设串流落地计划](docs/15-peripheral-rollout-plan.md) | 音视频外设端到端阶段分解、环境约束与里程碑顺序 |
| [16 · 全面体检报告](docs/16-health-checkup.md) | 静态审查 + 已运行验证的健康度诊断 |
| [17 · 优化路线实施流程](docs/17-optimization-workflow.md) | 开发 / 测试执行清单与迭代口径 |
| [18 · 未落地任务台账](docs/18-unfinished-tasks-breakdown.md) | 缺口逐条拆解、子步骤、阻塞标注与迭代记录 |
| [19 · 兼容性矩阵](docs/19-compatibility-matrix.md) | 平台 / 网络 / 显示 / 能力落地对照 |
| [20 · M-A 控制链路真机清单](docs/20-m-a-real-device-checklist.md) | 控制链路上机勾选表与回传材料口径 |
| [21 · M-B 音频真机清单](docs/21-m-b-audio-real-device-checklist.md) | 音频双向联调上机勾选表 |
| [22 · 阻塞项联网调研参考](docs/22-blocked-references.md) | 官方 API / 开源项目对照、采集渲染与加密选型路线 |
| [23 · M-C 视频/副屏真机清单](docs/23-m-c-video-real-device-checklist.md) | 采集、解码渲染与副屏触摸回传上机勾选表 |
| [24 · M-D 编解码/安全真机清单](docs/24-m-d-codec-security-real-device-checklist.md) | 编码协商、自适应、续流、E2EE、加密存储上机勾选表 |
| [25 · M-E 工程化收尾真机清单](docs/25-m-e-engineering-real-device-checklist.md) | 蓝牙、读数、自启、文件互访、分包与兼容矩阵上机勾选表 |

## 红线（架构层强制）

- **不提供远程关机入口**：只允许休眠 / 重启，避免关机后失联。
- **文件互访只读**：可浏览、可复制；禁止删除 / 移动 / 重命名 / 覆盖。
- **默认最小权限**：新配对仅可查看遥测，控制权限逐项显式授予。
- **自启由用户决定**：是否随系统启动由设置开关控制，默认不自启；内置一键卸载，注册表/配置/缓存清理无残留。
- **不做隐蔽监控**：不绕过系统权限，不采集功能无关的敏感数据。

## License

[MIT](LICENSE)
