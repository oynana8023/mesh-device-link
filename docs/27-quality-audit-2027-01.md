# DeviceMesh 全维度质量评审（2027-01-03，v0.4.8）

评估方式：**全部为实测数据**，不引用自我评价。命令与统计口径写在每节末尾，任何人可复现。

---

## 0. 结论先行

| 维度 | 评分 | 一句话判断 |
| --- | --- | --- |
| 工程质量（CI / 规范） | **8.5 / 10** | 四流水线全绿、7 个分析目标零 issue、零硬编码上屏文案；扣在门面类巨石与 lint 未加严 |
| 测试充分度 | **7.5 / 10** | 核心域 86–94%，但 app 层 75%、页面级 widget 测试薄、移动端 Dart 覆盖 38.5% |
| 功能落地度 | **8.0 / 10** | 双向音视频 / 音响 / 麦克风 / 文件 / 控制面加密都真实落地；扣在 Opus、签名、7 条命令执行侧、真机未验 |
| UI 视觉一致性 | **8.5 / 10** | 设计体系真实落地（token 198 次 vs 直写色 2 次）、亮暗双主题、文案全字典化 |
| 交互完整度 | **8.0 / 10** | 空态 / 错误态 / 禁用态 / 二次确认齐全；扣在大字号适配与无障碍 |
| 可维护性 | **7.5 / 10** | 子域拆分 + 中文注释解释「为什么」；扣在 6562 行门面与 18 处超长 build |
| 真机可用性 | **不可评分** | 必须由你在两台真机上跑 G-01～G-11 才能定论 |

**总评 ≈ 8.0 / 10**：这是一份「工程质量明显高于功能宣称」的代码库 —— 它不会骗你说成功，但也不能替你做真机验证。

---

## 1. 实测量表

### 1.1 静态分析（7 个目标，全部 No issues）

```
ds_protocol / ds_sensor / ds_control / ds_ui / ds_app / desktop / mobile
→ Analyzer 0 error / 0 warning / 0 info
```
口径：各目录 `flutter analyze`（CI 把 info 也算失败，本地同口径）。

### 1.2 单元 / Widget 测试：1233 条全绿

| 包 | 用例数 | 行覆盖率 |
| --- | --- | --- |
| ds_protocol | 201 | **91.0%** |
| ds_sensor | 18 | **94.4%** |
| ds_control | 310 | **86.6%** |
| ds_ui | 94 | **91.8%** |
| ds_app | 607 | **75.1%** |
| apps/mobile | 6 | 38.5% |

口径：`flutter test --coverage`，`lcov.info` 的 LH/LF 汇总。

### 1.3 原生算法断言：9 套全 PASS（`-Wall -Wextra -Werror`）

`audio_pcm_ring`、`audio_format_convert`、`audio_adts`、`video_frame_util`、`h264_pixel_convert`、`h264_annexb`、`gamma_ramp`、`camera_control_test`(14 条)、`aec_core_test`(22 条)。

其中 AEC 与摄像头曝光/对焦换算已进 CI（`analyze.yml`），不是"只在我机器上跑过"。

### 1.4 代码规模

| 项 | 数量 |
| --- | --- |
| Dart 文件 / 行 | 287 / **58,604** |
| 原生（C++ / Kotlin / 头）| **18,880** |
| 测试文件 | 126 |
| 总计 | **≈ 75.8k 行** |
| TODO / FIXME / HACK / 待实现 | **2** |

---

## 2. 代码质量

### 2.1 架构分层（清晰）

`ds_protocol`（协议 / 枚举 / 校验规则）← `ds_sensor`（指标键注册）← `ds_control`（通道、E2EE、命令参数校验、时钟对齐）← `ds_ui`（组件 + 主题）← `ds_app`（仓库门面 + 页面）← `apps/{desktop,mobile}`（侧车）。

依赖方向单向、无环；`ds_ui` 不依赖 `ds_app`（UI 可独立 widget 测试），这是它能做到 91.8% 覆盖的结构性原因。

### 2.2 三个真实的质量亮点（有数据支撑）

1. **零硬编码上屏文案**：`Text('中文')` 直写 **0 处**，全部走 `AppStrings` / `AppLocalizations` 字典。中文项目里极少见。
2. **未落地一律诚实回执**：缺桥 → `unsupported/原生通道不可用`；通道未注册 → 同名错误码；异常 → `failed + 原因`。抽查 `_executeLocal`、Android `executeCommand`（42 处 unsupported 分支）、Windows `HandleMethodCall`（20 处）均无「假装成功」路径。
3. **设计体系约束生效**：`DSTheme.*` 引用 **198** 次，`Colors.*` 仅 2 次，`Color(0x..)` 26 次且集中在主题文件内 —— 没有出现「每个页面自己调色」的失序。

### 2.3 明确的短板（按严重度）

| # | 问题 | 实测 | 影响 |
| --- | --- | --- | --- |
| C1 | `mesh_repository.dart` 单文件 **6562 行** | 已抽 5 个子域（`TelemetryStore` 等），仍是最大单体 | 阅读成本高，改动波及面大 |
| C2 | 18 处方法体 ≥80 行，最大 `settings_page.build` **302 行**、`overview_page.build` **293 行**、`peripheral_card.build` **224 行** | 页面把一个 build 写成整页 | 局部改动的回归面大 |
| C3 | lint 仅 `flutter_lints` 默认集 | 未启用 `public_member_api_docs` / `avoid_dynamic_calls` / `prefer_final_locals` 等 | 长期一致性靠人守 |
| C4 | `apps/mobile` Dart 覆盖 **38.5%** | 该端逻辑多在 Kotlin（无单测，靠 CI 编译 + 真机） | Android 侧回归只能靠真机与手测 |
| C5 | `_peripheralControllers` / `_telemetry` 等字典字段直接暴露给大量 getter | 门面 + store 双写路径 | 状态同步处容易漏 `_notify()` |

---

## 3. 测试覆盖的薄弱点（精确到文件）

`ds_app` 未覆盖行数最多的文件：

| 未覆盖 / 总行 | 覆盖率 | 文件 | 判断 |
| --- | --- | --- | --- |
| 357 / 2827 | 87.4% | `lib/mesh_repository.dart` | 门面过大导致绝对缺口，可接受 |
| 280 / 586 | **52.2%** | `lib/pages/settings_page.dart` | 设置页大量卡片未渲染验证 |
| 265 / 668 | 60.3% | `lib/l10n/app_localizations.dart` | 字典翻译分支，低风险 |
| 189 / 403 | **53.1%** | `lib/pages/overview_page.dart` | 概览页核心交互缺 widget 用例 |
| 121 / 269 | **55.0%** | `lib/pages/devices_page.dart` | 设备列表态覆盖不足 |
| 72 / 74 | **2.7%** | `lib/widgets/audio_output_picker.dart` | **最薄弱可见组件** |
| 55 / 55 | **0%** | `lib/widgets/inbound_consent_gate.dart` | 本轮已补 3 条 → 现覆盖弹窗主路径 |

**本轮已补**：`test/inbound_consent_gate_test.dart`（3 条）——「同意」进入 accepted、「拒绝」进入 rejected、无待决策不弹窗。这是「手机问你是否同意当音响」那条链路的 UI 层首次有自动化证据。

---

## 4. UI / 美术

### 4.1 视觉体系

- 定位明确：**小清新、苹果风、液态玻璃**（`app_theme.dart` 顶部注释即写死风格边界，禁止黑客风 / 高饱和）。
- 亮色：淡天蓝 → 薄荷白渐变底 + 半透明白玻璃（`0xB7FFFFFF`）+ 双层柔和阴影。
- 暗色：深靛蓝灰底（`0xFF161B26`）+ 半透明深色玻璃，**双主题齐全**（`glassOf/glassStrongOf/glassBorderOf` 按 brightness 取值，不是两套复制粘贴的页面）。
- 点缀色克制：mint `#3FBF9B` / peach `#F5A97F` / lavender `#9B8EF0`，语义色 success/warning/danger 各一。

判断：**视觉语言自洽，且能被代码约束**（token 化率 ~99%）。这是「美术」维度能拿 8.5 的根本原因 —— 不是好看，而是不会走样。

### 4.2 自适应（你最在意的「大容器装少内容」）

| 指标 | 数量 | 说明 |
| --- | --- | --- |
| `Wrap(` | 20 | 窄屏自动换行，替代横向 Row 溢出 |
| `SingleChildScrollView` | 9 | 内容定高、可滚，不硬撑 |
| `ConstrainedBox` | 6 | 只设上限，不设死高 |
| `minHeight:` | 3 | 内容主导高度 |
| `FittedBox` | 0 | 未用到，可接受 |

残留风险：`width/height` 固定值 **97 处**（多为 icon、胶囊、分隔线，属合理），其中 ≥200 仅 2 处 —— `settings_page.dart:915 width: 380`、`touchpad_screen.dart:143 width: 280`，这两处需要真机窄屏（如 360dp 安卓）确认是否溢出。

### 4.3 字号与无障碍（真实短板）

- `fontSize:` 硬编码仅 **7** 次，且都在主题内 → 字号已收口，好事。
- 但 `textScaler` / `textScaleFactor` 适配 **0 处**：系统字号拉到 200% 时，胶囊按钮（固定 `padding: 10/5` + `fontSize: 11`）与分段控件有溢出风险，且**没有 golden 测试兜底**。
- `Semantics(` **1** 处、`Tooltip(` **2** 处：屏幕阅读器基本无描述，长按提示少。若要做「给家人用」的产品，这是必修项。

---

## 5. 交互

### 5.1 做得对的

- **状态齐全**：空态（`SizedBox.shrink` 18 处 + 字典空态文案 8 类）、加载态（`CircularProgressIndicator` 3 处）、错误态（统一错误码 → 文案）、禁用态（`_DirectionPill` 有 `enabled` 且灰化不响应）。
- **不可逆操作有闸门**：`InboundConsentGate` 用 `barrierDismissible: false`（不点不能关）、按 sessionId 去重（不重复骚扰）、串行排队（不叠弹窗）、拒绝即回停止信令（不留半开会话）。这是「手机当音响」体验里最容易被做坏的一步，这里做对了。
- **高危命令分档**：`dangerousCommands` 8 条（重启 / 休眠 / 唤醒 / 锁屏 / 注销 / 启停进程 / 拍照）不进对端默认面板，需专项授权，且 `validatePlatformCatalog()` 禁止它们混进「已落地目录」。
- **动画克制**：`Animated*` 5 处，不滥加。

### 5.2 待改进

- 触摸目标未统一约束到 ≥44/48dp（仅 3 处 `minHeight`），胶囊按钮高度约 11+5×2 ≈ 21dp 视觉高度，靠 padding 撑着，长按/单手操作偏小。
- 音箱/麦克风切换这类「有副作用」的按钮缺 long-press 确认或撤销入口（拒绝后无法在卡片内一键重试，需重新发起）。
- 音频输出选择器（2.7% 覆盖）是纯对话框流程，失败分支只弹 SnackBar，无历史记忆，重试要重新拉清单。

---

## 6. 功能落地核对（协议 ↔ 实现）

对 34 条 `DeviceCommand` 做三处交叉核对（Android `executeCommand` / Windows `HandleMethodCall` / Dart 本机执行）：

| 结论 | 数量 | 明细 |
| --- | --- | --- |
| 三处均无「空实现 + 假成功」 | 34 / 34 | 无一条是"声明了但静默丢弃" |
| Android 有执行分支 | 19 | 含手电筒、响铃（手机独有） |
| Windows 有执行分支 | 24 | 含锁屏、休眠、重启、注销、快捷键、文本输入 |
| 仅 Dart 侧承接（WoL / 会话信令） | 2 | `systemWake` 走局域网魔术包、`peripheralStart/Stop` 走会话层 |
| **执行侧未落地（会回 unsupported + 原因）** | **7** | `displaySaturationSet`、`processLaunch`、`processTerminate`、`capturePhoto`、`scheduleAction`、`clipboardPush`、`displaySwitch` |

关键判断：**这 7 条在 UI 中无任何入口**（在 `ds_app/lib` 内除审计标签外零引用），因此**不存在"假按钮"**。它们是协议预留，对端若强发会拿到明确的 `unsupported` 与原因。

### 6.1 已落地且等你验证的能力（主张成立）

双向音频（手机↔电脑互当音响 / 麦克风、系统声回环捕获、软件 AEC、jitter/丢包统计、回放时钟对齐、推流时本机静音、后台保活）、双向视频（手机屏幕 / 电脑主屏、JPEG + H.264 双端编解码、DXGI→GDI 降级、鼠标指针合成、多屏选择）、文件互传（分片 / 断点续传 / CRC32 / 取消 / SAF 导出）、剪贴板与通知双向、控制面（音量 / 亮度 / 媒体 / 指针 / 滚轮 / 双击 / 快捷键 / 文本）、E2EE 控制面、诊断暗门（原生接口探测表 + 日志导出）。

### 6.2 明确未落地（不掩饰）

1. **Opus 全链路**：Android 有 `audio/opus`，**Windows 无系统 Opus 编解码器**，当前回落 IMA-ADPCM / PCM。
2. **正式签名**：分发包仍是调试签名，需你在 repo Secrets 加 2 个值。
3. **7 条协议命令**（见上表）。
4. **蓝牙真 BLE 连接与音频路由**：仅枚举展示。
5. **AMD GPU 温度 / 功耗**（需 ADL SDK，CI 无）、**SSD 温度**、**ECN 风扇转速/电压/电流**。
6. **事件级亮度**：DDC/CI 无系统回调，只能轮询（音量已事件级）。
7. **macOS / iOS / Linux / Web**、**Win7/8**（Flutter 下限 1809）。
8. **真机验收 G-01～G-11 全部未勾**。

---

## 7. 待办优先级（按投入产出比）

**P0（只有你能做，且决定"能不能用"）**
1. 跑 `docs/19` §6 的 G-01～G-11：重点 G-07（双向同时出声的回声听感）、G-11（音量事件级跟随）、G-10（双击是否被识别）、G-08（曝光/对焦）。
2. 决定是否加签名 Secrets（否则只能侧载 APK）。

**P1（我能做，收益最大）**
3. 补 `audio_output_picker`（2.7%）与 `settings_page` / `overview_page` / `devices_page` 的 widget 用例 → ds_app 覆盖 75% → 85%。
4. 拆 `mesh_repository`：再抽 2–3 个子域（外设会话、命令收发、E2EE 已在，缺口是"会话与文件"两摊）。
5. 大字号适配：引入 `textScaler` 上限 + 关键页面 golden 基线。

**P2（长期）**
6. 7 条命令：要么实现（`displaySwitch` / `clipboardPush` 成本最低），要么从目录删除，别留着当协议噪声。
7. lint 加严（`public_member_api_docs`、`avoid_dynamic_calls`），大 build 拆分子 Widget。
8. Opus：评估捆绑 `libopus` 到 Windows 侧车的体积代价（≈ +300KB）再决定。

---

## 8. 复现方式

```bash
# 分析（7 目标）
for d in packages/ds_{protocol,sensor,control,ui,app} apps/{desktop,mobile}; do (cd $d && flutter analyze); done
# 覆盖率
for d in packages/ds_{protocol,sensor,control,ui,app} apps/mobile; do (cd $d && flutter test --coverage); done
# 原生断言
for f in tools/native/*.cpp; do g++ -std=c++17 -Wall -Wextra -Werror -I apps/desktop/windows/runner -o /tmp/t $f && /tmp/t; done
# 规模与规范
grep -rn "Text('" packages/*/lib | wc -l   # 中文直写应为 0
grep -rc "DSTheme\." packages/*/lib | awk -F: '{s+=$2} END {print s}'  # token 引用数
```
