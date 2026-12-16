# 22 · 阻塞项联网调研：官方 API 与开源参考实现对照表

> 定位：本文把 **M-B 音频 / M-C 采集与渲染 / M-D 编解码与安全** 三类真机/原生阻塞项，按官方文档与成熟开源项目核对后的技术参考固化下来。条目编号对齐 [18 · 未落地任务台账](18-unfinished-tasks-breakdown.md) 的 B / C / D 组。
>
> 口径：
> - 云端 Linux 环境不可编译 Android / Windows 原生代码，也不可复现摄像头、屏幕采集、WASAPI、编码器与密钥后端；本文**只沉淀 API 路径、对象生命周期与释放顺序、选型结论与落地路线**，不写入不可运行的原生实现。
> - 未接通管线在侧车一律诚实回 `unsupported`，不伪造成功回执；真机行为以 [20](20-m-a-real-device-checklist.md) / [21](21-m-b-audio-real-device-checklist.md) 上机勾选为准。
> - 参考来源：Android Developers（MediaProjection / Camera2 / MediaCodec）、Microsoft Learn（DXGI Desktop Duplication / Windows.Graphics.Capture / WASAPI）、Genymobile scrcpy 工程文档、pub.dev 加密包元数据。

## 1. 选型结论速查

| 主题 | 主路径 | 备选 / 兜底 | 关键约束 |
|---|---|---|---|
| Android 屏幕采集 | `MediaProjection` + `VirtualDisplay` + 编码器/`ImageReader` Surface | Android 14 单应用窗口共享（API 34） | 需用户授权 consent；`onStop()` 回调内释放全部资源；前台服务类型 `mediaProjection` |
| Android 摄像头采集 | Camera2 + `ImageReader`（`YUV_420_888`） | 旧 Camera1 不建议 | `CameraDevice` / `CaptureSession` / `ImageReader` / 后台线程有序释放 |
| Windows 屏幕采集 | DXGI Desktop Duplication（远程桌面/串流首选） | Windows.Graphics.Capture（选窗口/显示，需系统 picker 与捕获边框） | `AcquireNextFrame` 必须配对 `ReleaseFrame`；显示模式变化需重建 duplication；受保护内容取不到 |
| 视频编码 | H.264 硬编优先（`MediaCodec` / MFT） | H.265 评估（需解码端支持，不默认开启）；裸 `rawYuv` 仅调试兜底 | 注意 APK 体积与专利许可；关键帧间隔 / GOP 与分辨率协商 |
| 音频编码 | Opus 优先 | AAC 兼容；裸 `pcm16` 仅调试兜底 | 采样率 / 声道 / 位宽双端一致；不一致需重采样或转声道，否则失真 |
| 端到端加密 | `cryptography`（dint.dev，AEAD + 密钥协商） | `pointycastle`（BouncyCastle 移植，原语更全）；`encrypt` 为其高层封装 | 禁止手写弱加密；对称加密必须带认证标签（GCM / Poly1305）；密钥托管走原生 Keystore / DPAPI |

## 2. M-B 音频双向（台账 B-01 / B-02）补遗

### 2.1 音频源选型（Android）

参考 scrcpy 音频源划分，`AudioRecord` / `MediaRecorder` 的 `AudioSource` 对应不同采集语义，落地时需在协议层明确角色：

| 音频源 | 语义 | 适用角色 | 备注 |
|---|---|---|---|
| `REMOTE_SUBMIX` | 设备整体音频输出（关闭本机播放） | 系统声上行（电脑/手机回放声） | Android 11+；Android 11 起始需前台可见，否则采集失败；Android 10 及以下不可抓音频 |
| `MIC` | 物理麦克风 | 麦克风上行 | 受厂商录音策略与后台限制约束 |
| `UNPROCESSED` | 麦克风原始未处理声 | 高保真语音/后期处理 | 设备支持度参差，需回落到 `MIC` |
| `CAMCORDER` / `VOICE_COMMUNICATION` | 摄像头定向 / 通话优化（含回声消除、AGC） | 通话类双向对讲 | `VOICE_COMMUNICATION` 自带 AEC/AGC，是否启用需在规格里声明 |

> 待决策（台账未决项）：物理麦与系统声是否在协议层拆成两个独立角色；当前 `source` 参数仅区分 `mic` 与缺省（loopback）。

### 2.2 抖动缓冲 / 重采样 / 对齐（B-01.2、B-02）

- **抖动缓冲**：下行回放维持一个短缓冲窗口抗网络抖动，参考 scrcpy「解码后尽快播放、以最小延迟维持平均缓冲」的口径；缓冲过长增延迟，过短易断续。缓冲上限与现有 `StreamQualityStats` 的抖动/丢包统计对齐（D-02.2）。
- **重采样 / 转声道**：规格协商结果与对端不一致（采样率、声道、位宽）时，当前不做重采样或转声道，直接写帧会失真；落地时需在原生侧车按 `AudioStreamSpec` 做重采样与声道转换，或在协商阶段就收敛到双方交集。
- **资源释放**：重复启停 / 解绑 / 退出时，麦克风记录器、回放轨道、采集线程需有序释放；现有 Dart 侧停止分支已对称，原生侧需上机核对无句柄/线程残留（B-01.3、B-02.3）。

### 2.3 参考实现

- **scrcpy（Genymobile）**：视频 / 音频 / 控制三条独立 socket，与本项目「媒体独立 TCP 37023、不复用信令」的决策一致；音频默认 Opus、视频默认 H.264；服务端编码、客户端解码；音频失败不拖垮视频（可降级为纯视频）。工程文档：`https://github.com/Genymobile/scrcpy/blob/master/doc/audio.md`。

## 3. M-C 视频采集与渲染（台账 C-01 ~ C-04）

### 3.1 Android 摄像头采集（C-01）

官方路径（Camera2）：
1. 权限校验（`CAMERA`）；`CameraManager` 枚举后置/前置（当前骨架 `describeCameras()` 已落地，未打开设备）。
2. 打开 `CameraDevice`；按目标规格选择 `ImageReader`，格式 `YUV_420_888`，设置 `OnImageAvailableListener`。
3. 构建 `CaptureSession`，把 `ImageReader.Surface` 加入目标，`setRepeatingRequest` 启动预览帧循环。
4. 帧数据经 YUV → 编码格式转换后交编码器上行。

**生命周期与释放顺序**（停止 / 解绑 / 销毁时逆序）：
`stopRepeating()` → 关闭 `CaptureSession` → 关闭 `CameraDevice` → 关闭 `ImageReader` → 释放后台线程；任一对象初始化失败需回滚已分配的半成品，回执 `unsupported`，不假占用相机。

### 3.2 Android 屏幕 / 副屏采集（C-02）

官方路径（MediaProjection）：
1. `createScreenCaptureIntent()` 拉起系统授权弹窗，用户同意后取得 `MediaProjection` 实例。
2. 尺寸用 `WindowMetrics`（API 30）获取宽高；密度用 `Configuration.densityDpi`（勿用已废弃的 `Display#getRealMetrics()`）。
3. `createVirtualDisplay(name, width, height, density, VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null)`，`surface` 接编码器输入 Surface 或 `ImageReader.Surface`。
4. 注册 `MediaProjection.Callback`：`onStop()` 在用户点状态栏投影 chip 或锁屏时回调，**必须在此释放全部采集资源并更新 UI**。
5. 前台服务类型对齐 `FOREGROUND_SERVICE_MEDIA_PROJECTION`；Android 14（API 34）可选择单应用窗口共享（排除状态栏/导航栏/通知）。

### 3.3 Windows 桌面采集（C-03）

**主路径：DXGI Desktop Duplication**（远程桌面 / 串流场景）：
1. 创建设备上下文与 `ID3D11Device`；取 `IDXGIOutput1`，`DuplicateOutput()` 得 `IDXGIOutputDuplication`。
2. 循环 `AcquireNextFrame()` 取当前桌面帧 surface；图像格式恒为 `DXGI_FORMAT_B8G8R8A8_UNORM`。
3. 配套元数据：`GetFrameDirtyRects`（脏区域）、`GetFrameMoveRects`（移动区域，需保留上一整帧才能做移动优化）、光标信息。
4. **每帧 `AcquireNextFrame` 必须配对 `ReleaseFrame`**；帧经 GPU 处理 / 压缩后上行。
5. 显示模式变化（分辨率 / 热插拔 / 旋转）后 duplication 失效，需重建会话；受 DRM 保护的视频内容取不到画面，属系统保护行为。

**备选：Windows.Graphics.Capture（WinRT）**：适合由用户挑选某个窗口或显示器；需系统 picker 选择目标、存在系统捕获边框，UWP 能力声明与窗口句柄关联。多窗口选取场景再评估，串流主路径仍用 Desktop Duplication。

**旧 GDI 路径（`BitBlt` / `PrintWindow`）**：仅适合静态截图，不用于连续串流；`PrintWindow` 同步阻塞、结果可能与可见桌面不一致。

### 3.4 双端解码渲染与触摸回传（C-04）

- **解码渲染**：入站视频帧按角色分流到视频 sink；Android 走 `MediaCodec` 解码到 `Surface`/纹理，Windows 走 Media Foundation Transform / 解码器；渲染停止轨道需与音频对称补停止方法（台账 C-gap-1：当前视频 sink 停止释放路径未接通，原生补停止方法后 Dart 对称接入）。
- **副屏触摸回传**：指针移动 / 点击 / 滚轮 / 拖拽 / 文本输入，坐标按相对增量模型回传；非输入类命令拒绝（现有 Dart 白名单与参数校验已落地）；坐标映射在真机联调核对（C-04.2）。
- **质量上屏**：fps / 码率 / 抖动对齐现有 `StreamQualityStats`（C-04.3）。

## 4. M-D 编解码与安全（台账 D-01 ~ D-04）

### 4.1 真实编解码器接入（D-01）

- **音频**：Opus 优先（低码率语音/音乐、抗抖动），AAC 兼容旧解码端；裸 `pcm16` 仅留调试档。双端编解码配套，编码枚举落到真实编码器。
- **视频**：H.264 硬编优先，兼容性最好；H.265 评估开启（需解码端支持、注意许可与 APK 体积），不默认开启；裸 `rawYuv` 仅调试兜底。
- **协商交集**：现有 Dart 协商已取保守下限（采样率/声道/位宽/分辨率/fps/码率 min，缓冲 max），无交集回落基线并置 `isFallback` 标志；编码器落地后该协商结果直接驱动原生编码参数。
- **编码器生命周期**：`MediaCodec` / MFT 配置 → 启动 → 输入队列 / 输出队列循环 → 刷新停止 → 释放；分辨率变更需重建编码器实例。

### 4.2 自适应码率 / 抖动缓冲 / 续流（D-02、D-03）

- 按链路质量（丢包 / 乱序 / 抖动）调码率 / 分辨率 / 帧率，弱网下降码率不降连；策略与现有丢包/乱序统计模型对齐。
- 串流断线重连：状态机 `reconnect`/`restore` 终态守卫、重连采样窗口清理已在 Dart 落地；通道重建后续流、杀网/切网自动恢复需双端真机联调（D-03）。

### 4.3 端到端加密（D-04，红线）

**现状**：`SecureCipher` 默认 `PlainCipher` 透传，`isEncrypted=false`；无密钥交换、无对称加密。

**选型结论（联网核对 pub.dev）**：
- 主选 **`cryptography`**（dint.dev 维护，跨 Android/iOS/Web/macOS/Windows/Linux）：提供 AES-GCM、ChaCha20-Poly1305、Ed25519、X25519 等现代原语；`cryptography_flutter` 在 Android / Apple 走系统原生 API。API 面向 AEAD 与密钥协商，最贴合本项目 `SecureCipher` 契约。
- 兜底 **`pointycastle`**（BouncyCastle 的 Dart 移植）：底层原语更全；`encrypt` 为其高层封装。需要 `cryptography` 未覆盖的原语时再引入。

**落地路线（待原生/真机环境）**：
1. **密钥交换**：配对阶段经 X25519 做公钥协商（或 Ed25519 签名校验对端公钥指纹），拒绝伪造 deviceId / 中间人；明确密钥保管与轮换口径。
2. **对称加密**：协商出会话密钥后，用 AES-GCM 或 ChaCha20-Poly1305 做带认证标签的 AEAD；密文与标签一起封装进现有二进制帧信封。
3. **密钥托管**：本机长期密钥 / 包装密钥存原生后端——Android Keystore、Windows DPAPI；Dart 侧不落地明文密钥存储。
4. **红线**：在成熟密码学库与密钥后端落地前，**不手写 AES / 流密码 / 自定义哈希**；弱加密比透传占位更危险。密文不进审计 / 日志（D-04.3）。

## 5. 开源参考项目对照

| 项目 | 可借鉴点 | 与本项目差异 |
|---|---|---|
| Genymobile/scrcpy | 音视频控制三通道分离；服务端编码 / 客户端解码；Opus + H.264；最小延迟缓冲；音频失败降级纯视频 | 基于 ADB 通道；本项目走局域网直连 + 中继，配对与权限模型自建 |
| 远程桌面类（Desktop Duplication 系） | GPU 帧 surface + 脏/移动区域优化；`AcquireNextFrame`/`ReleaseFrame` 纪律；显示变化重建 | 多为 PC→PC；本项目含 Android 侧车与双向互控 |
| pub.dev `cryptography` / `pointycastle` | AEAD、X25519、Ed25519 成熟实现；跨平台 | 密钥后端仍需接 Keystore / DPAPI；不替代协议层配对鉴权 |

## 6. 云端已收口 vs 真机/原生阻塞边界

**云端已可闭环（Dart / Node / 协议 / 骨架 / 测试，已在库）**：
- 协议模型脏类型守卫、命令权限映射与目录一致性校验、参数校验白名单、调度总异常兜底；
- 媒体通道成帧 / 拆帧 / 粘包半包处理、帧元数据透传、规格协商与降级标志；
- 会话状态机守卫、重连采样清理、中继鉴权 / 限流 / 容量上限、持久化异常回落；
- 外设角色声明、能力面一致性、降级文案与多语言字典。

**必须原生 / 真机落地（云端 Linux 不可替代，保持 `unsupported`）**：
- M-A 控制链路真机闭环与 UDP 发现 EPERM 根因；
- M-B AudioRecord/AudioTrack 与 WASAPI 真机音质、抖动缓冲、重采样与资源泄漏核对；
- M-C Camera2 / MediaProjection / Desktop Duplication 采集、双端解码渲染与坐标回传；
- M-D 真实编解码器、自适应续流，以及依赖原生密钥后端的 E2EE；
- M-E Windows 能力枚举、真机读数、监控与出包分包收尾。
