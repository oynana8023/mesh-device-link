# 22 · 阻塞项联网调研：官方 API 与开源参考实现对照表

> 定位：本文把 **M-B 音频 / M-C 采集与渲染 / M-D 编解码与安全** 三类真机/原生阻塞项，按官方文档与成熟开源项目核对后的技术参考固化下来。条目编号对齐 [18 · 未落地任务台账](18-unfinished-tasks-breakdown.md) 的 B / C / D 组。
>
> 口径：
> - 云端 Linux 环境不可编译 Android / Windows 原生代码，也不可复现摄像头、屏幕采集、WASAPI、编码器与密钥后端；本文**只沉淀 API 路径、对象生命周期与释放顺序、选型结论与落地路线**，不写入不可运行的原生实现。
> - 未接通管线在侧车一律诚实回 `unsupported`，不伪造成功回执；真机行为以 [20](20-m-a-real-device-checklist.md) / [21](21-m-b-audio-real-device-checklist.md) / [23](23-m-c-video-real-device-checklist.md) / [24](24-m-d-codec-security-real-device-checklist.md) / [25](25-m-e-engineering-real-device-checklist.md) 上机勾选为准。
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

### 2.4 Windows 系统声回环（WASAPI 官方口径）

采集本机正在播放的系统混合声（非物理麦）走 WASAPI 环回模式，官方路径（Microsoft Learn · Loopback Recording）：
1. `IMMDeviceEnumerator::GetDefaultAudioEndpoint` 取**渲染端点**：`dataFlow = eRender`（不是 `eCapture`），`role` 用 `eConsole` 或 `eCommunications`，避免用 `eMultimedia`。
2. 在该渲染端点上 `IAudioClient::Initialize`，`StreamFlags` 带 `AUDCLNT_STREAMFLAGS_LOOPBACK`。
3. `GetService` 取 `IAudioCaptureClient`，从捕获缓冲区读回环样本。
4. **约束**：环回只能在**共享模式**（`AUDCLNT_SHAREMODE_SHARED`）开启，独占模式不支持环回；环回实现取决于硬件回环引脚，不支持时引擎把输出复制到回环缓冲。
5. Windows 10 1703 及以上支持事件驱动环回；更早版本需另建一个事件驱动渲染流来驱动捕获线程（本机首发 Windows 目标可按 1703+ 事件驱动落地）。
6. 物理麦采集走 `eCapture` + 普通捕获流；系统声与物理麦是两条独立端点流，对应协议层是否拆成两个角色见台账待决策项。

### 2.5 Android 音频并发与隐私敏感（官方补充）

- Android 10 起存在音频输入抢占优先级：新应用开始采集时，先前采集的应用可能只收到静音，部分机型仍双发；落地时不能假设麦克风通道恒定有数据，需在采集循环内对静音/空样本做判空与降级。
- Android 11（API 30）起 `AudioRecord.Builder.setPrivacySensitive(true)` 可声明采集为隐私敏感，特权助手也无法并发采集；`VOICE_COMMUNICATION` 默认隐私敏感，`UNPROCESSED` 默认不敏感。角色选型时需在规格里声明是否启用并发保护。

## 3. M-C 视频采集与渲染（台账 C-01 ~ C-04）

### 3.1 Android 摄像头采集（C-01）

官方路径（Camera2）：
1. 权限校验（`CAMERA`）；`CameraManager` 枚举后置/前置（`describeCameras()` 诊断与 `findCameraId()` 前后摄选取已落地）。
2. 打开 `CameraDevice`；按目标规格选择 `ImageReader`，格式 `YUV_420_888`，设置 `OnImageAvailableListener`。
3. 构建 `CaptureSession`，把 `ImageReader.Surface` 加入目标，`setRepeatingRequest` 启动预览帧循环。
4. 帧数据经编码格式转换后交编码器上行（当前：相机/屏幕都由 HAL 直出 JPEG，免掉软件 YUV→JPEG）。

**Windows 侧（已落地，60 段）**：`camera_capture.cpp` 走 MF SourceReader（`MFCreateSourceReaderFromMediaSource` + `MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING`），输出 ARGB32 优先、RGB32 退底并翻行，复用 `jpeg_encoder.h` 压 JPEG。

**当前落地状态**：第 1–3 步已接通并升级为 JPEG 直出（`HandlerThread` + `ImageReader(长边≤960, ImageFormat.JPEG)` + `openCamera` + `CaptureSession` + 重复请求 + `JPEG_QUALITY=60`，帧经 `onVideoFrame` 上行 MJPEG，节流 10fps；断开 / 出错 / 配置失败逆序回滚并回执 `unsupported`），本地 `compileDebugKotlin` 通过。真机画面、YUV 三平面 `rowStride`/`pixelStride` 布局、前后摄切换、分辨率 / 帧率协商、H.264 / H.265 编码待验收（编码归属 M-D / D-01）。

**生命周期与释放顺序**（停止 / 解绑 / 销毁时逆序）：
`stopRepeating()` → 关闭 `CaptureSession` → 关闭 `CameraDevice` → 关闭 `ImageReader` → 释放后台线程；任一对象初始化失败需回滚已分配的半成品，回执 `unsupported`，不假占用相机。

### 3.2 Android 屏幕 / 副屏采集（C-02）

官方路径（MediaProjection）：
1. `createScreenCaptureIntent()` 拉起系统授权弹窗，用户同意后取得 `MediaProjection` 实例。
2. 尺寸用 `WindowMetrics`（API 30）获取宽高；密度用 `Configuration.densityDpi`（勿用已废弃的 `Display#getRealMetrics()`）。
3. `createVirtualDisplay(name, width, height, density, VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, null)`，`surface` 接编码器输入 Surface 或 `ImageReader.Surface`。
4. 注册 `MediaProjection.Callback`：`onStop()` 在用户点状态栏投影 chip 或锁屏时回调，**必须在此释放全部采集资源并更新 UI**。
5. 前台服务类型对齐 `FOREGROUND_SERVICE_MEDIA_PROJECTION`；Android 14（API 34）可选择单应用窗口共享（排除状态栏/导航栏/通知）。

**令牌与重复使用约束（Android 14 起，官方 SecurityException 口径）**：
- 一次 `createScreenCaptureIntent()` 返回的 intent 令牌**只能用于一次** `getMediaProjection()`；同一 `MediaProjection` 实例也只能 `createVirtualDisplay()` 一次。
- 重复把同一 intent 传给 `getMediaProjection()`，或在同一 projection 实例上重复 `createVirtualDisplay()`，Android 14+ 直接抛 `SecurityException`。
- 每次重新开始采集必须重新走 `createScreenCaptureIntent()` → 授权弹窗 → 新令牌；侧车启停时不得复用旧令牌。
- 未注册 `MediaProjection.Callback` 就调用 `createVirtualDisplay()`，抛 `IllegalStateException`。

**组件落地清单（真机环境照做，云端不写半成品服务）**：
1. **授权回调注册**：在 Activity（`FlutterActivity` 继承 `ComponentActivity`）用 `registerForActivityResult(ActivityResultContracts.StartActivityForResult())` 注册 launcher；`RESULT_OK` 且 `data != null` 时，`mediaProjectionManager.getMediaProjection(resultCode, data)` 取令牌；用户拒绝 / 取消回执 `unsupported`，不建会话。
2. **前台服务组件**：新建 `MeshMediaProjectionService`（`exported=false`），Manifest 声明 `<service android:foregroundServiceType="mediaProjection">`；服务 `onStartCommand` 内 `startForeground(通知ID, 通知, FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)`，并持有 `MediaProjection` / `VirtualDisplay` / `ImageReader` 引用。缺服务类型在 Android 14+ 抛 `MissingForegroundServiceTypeException`。
3. **令牌传递**：Activity 取到令牌后 `startForegroundService` 拉起服务，令牌在同进程内交服务持有；投影会话归属服务，避免 Activity 重建 / 退后台后投影被系统回收。
4. **尺寸 / 密度**：`WindowManager.getMaximumWindowMetrics().getBounds()` 取宽高（API 30；更低版本用 Jetpack `WindowMetricsCalculator.computeMaximumWindowMetrics(activity)`）；密度取 `Configuration.densityDpi`，勿用已废弃的 `Display#getRealMetrics()/getRealSize()`。
5. **帧 Surface**：`ImageReader.Surface`（`RGBA_8888`，见 57 段已落地）作为 `createVirtualDisplay` 目标；帧循环经 `onVideoFrame` 上行，`acquireLatestImage()` 后必须 `close()`。
6. **Windows 侧对称实现（已落地，59 段）**：`desktop_capture.cpp` 走 D3D11 + `IDXGIOutput1::DuplicateOutput` + `CopyResource` → STAGING → `Map` 逐行回读，WIC 编 JPEG；`LastPresentTime==0` 不编不传，`DXGI_ERROR_ACCESS_LOST` 结束本次采集等上层重启。
6. **停止 / 回调释放**：`Callback.onStop()`（状态栏 chip 停止、锁屏、另一投影会话开始、进程被杀触发）内逆序释放 `VirtualDisplay` → `ImageReader` → 投影令牌 → 停前台服务；`onCapturedContentResize()` 在旋转 / 单应用选区变化时重建 VirtualDisplay 与 Surface 尺寸，避免信箱黑边。
7. **合规与体验**：通知渠道需随服务创建；Android 15 QPR1+ 状态栏有显著投影 chip 与自动停止；单应用窗口共享由 `MediaProjectionConfig` 选择，默认排除状态栏 / 导航栏 / 通知。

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

**现状**：`SecureCipher` 默认 `PlainCipher` 透传，`isEncrypted=false`；已落地 AES-256-GCM 会话后端 `AesGcmSessionCipher`（nonce‖密文‖MAC 序列化，单测覆盖往返 / 随机 nonce / 篡改 MAC 拒绝 / 参数校验）与 ECDH 握手 offer/reply 信令骨架（base64 公钥 / salt JSON 往返）。ECDH P-256 纯 Dart 兜底未实现，需平台密码学后端承接密钥协商；链路默认仍透传，真机握手待验。

**选型结论（联网核对 pub.dev）**：
- 主选 **`cryptography`**（dint.dev 维护，跨 Android/iOS/Linux/macOS/Web/Windows）：提供 AES-GCM、ChaCha20-Poly1305、Ed25519、X25519 等现代原语；`cryptography_flutter` 在 Android / Apple 走系统原生 API。API 面向 AEAD 与密钥协商，最贴合本项目 `SecureCipher` 契约。
- 兜底 **`pointycastle`**（BouncyCastle 的 Dart 移植）：底层原语更全；`encrypt` 为其高层封装。需要 `cryptography` 未覆盖的原语时再引入。

**2026-12 联网复核元数据（pub.dev `cryptography`）**：
- 平台覆盖 Android / iOS / Linux / macOS / Web / Windows；默认优先平台原生后端——Android `javax.crypto`、iOS/macOS Apple CryptoKit、Web Web Crypto API；平台缺对应算法时自动回落纯 Dart 实现。
- 可用 AEAD / 协商原语：`AesGcm.with256bits()`、`Chacha20.poly1305Aead`、`Xchacha20.poly1305Aead`、`X25519`（Curve25519 DH）、`Ed25519` 签名；ECDH P-256/P-384/P-512 无纯 Dart 实现。
- 加密输出 `SecretBox` 三段式：`nonce`（每次加密必须唯一，可随密文明文传输）+ `cipherText` + `mac`（认证标签），`concatenation()` 可拼接后封装进现有二进制帧信封；解密时三段一起回传。
- `cryptography_flutter` 在 Android / iOS / macOS 用原生后端提速；Windows / Linux 侧仍走纯 Dart 实现。测试可注入确定性随机源。
- 移动端/ARM 无 AES 硬件加速时，ChaCha20-Poly1305 软件实现效率优于 AES-GCM，且便于常量时间实现（RFC 8439，WireGuard/TLS 1.3 数据面同款）。

**落地路线（待原生/真机环境）**：
1. **密钥交换**：配对阶段经 X25519 做公钥协商（或 Ed25519 签名校验对端公钥指纹），拒绝伪造 deviceId / 中间人；明确密钥保管与轮换口径。
2. **对称加密**：✅ AES-GCM 会话后端已在 Dart 落地（`AesGcmSessionCipher`，密钥外部注入）；协商出会话密钥后替换 `PlainCipher` 接入通道；密文与标签一起封装进现有二进制帧信封。
3. **密钥托管**：本机长期密钥 / 包装密钥存原生后端——Android Keystore、Windows DPAPI；Dart 侧不落地明文密钥存储。
4. **红线**：在成熟密码学库与密钥后端落地前，**不手写 AES / 流密码 / 自定义哈希**；弱加密比透传占位更危险。密文不进审计 / 日志（D-04.3）。

## 5. 开源参考项目对照

| 项目 | 可借鉴点 | 与本项目差异 |
|---|---|---|
| Genymobile/scrcpy | 音视频控制三通道分离；服务端编码 / 客户端解码；Opus + H.264；最小延迟缓冲；音频失败降级纯视频；控制线程循环读控制 socket 按事件类型注入 | 基于 ADB 通道；本项目走局域网直连 + 中继，配对与权限模型自建 |
| RustDesk（AGPL-3.0，Rust 内核 + Flutter/Dart GUI） | 信令/中继分离：`hbbs`（ID/会合服务器，注册、NAT 打洞、密钥交换）+ `hbbr`（直连失败时高速中继）；优先 P2P TCP/UDP 打洞，对称 NAT 失败转中继；NaCl + ChaCha20/RSA 端到端加密；视频 VP8/VP9/AV1 软编 + H264/H265 硬编；跨 Windows/macOS/Linux/Android/iOS/Web | 内核 Rust 自研、协议栈完整；本项目 Dart 侧车 + Node 中继，媒体当前走独立 TCP；可对照其会合/中继分层与 E2EE 会话密钥口径，不照搬 Rust 实现 |
| Moonlight / Sunshine（GPLv3） | 主机端编码、客户端硬解（Windows D3D11VA/DXVA2、Linux VA-API/CUDA、Apple VideoToolbox、Android MediaCodec）；H.264/HEVC/AV1 协商；Opus 音频；10 点触摸；指针捕获（游戏）与直接鼠标控制（远程桌面）；系统快捷键透传 | 面向 PC 游戏串流，服务端绑定 GPU 采集；本项目含 Android 侧车与双向互控，解码渲染路径待 M-C 落地 |
| 远程桌面类（Desktop Duplication 系） | GPU 帧 surface + 脏/移动区域优化；`AcquireNextFrame`/`ReleaseFrame` 纪律；显示变化重建 | 多为 PC→PC；本项目含 Android 侧车与双向互控 |
| pub.dev `cryptography` / `pointycastle` | AEAD、X25519、Ed25519 成熟实现；跨平台 | 密钥后端仍需接 Keystore / DPAPI；不替代协议层配对鉴权 |

### 5.1 输入注入落地对照（M-A）

- **Android 侧**：scrcpy 控制线程循环读取控制 socket，按消息类型 `injectKeycode` / `injectTouch` / `injectText` / `injectMouse` 分发到系统输入；普通 key/text 注入覆盖面偏 ASCII，全字符 / IME 场景需评估 UHID（用户态 HID 虚拟键鼠）或 AOA（仅 USB 配件模式）。
- **权限约束**：部分厂商（如小米）注入输入事件要求开启「USB 调试（安全设置）」并重启，否则抛 `INJECT_EVENTS` 相关 `SecurityException`；真机联调需把该权限前置列入清单。
- **Windows 侧**：鼠标/键盘事件走 `SendInput` / `SetCursorPos`（相对位移模型，本项目桌面侧车已落地指针四件）；媒体键经 `WM_APPCOMMAND` 广播到前台媒体会话，具体响应取决于播放器是否注册了系统媒体会话。

### 5.2 传输层选型：当前 TCP 与未来低延迟路径（M-D）

- **现状口径**：信令走 TCP 37022，媒体走独立 TCP 37023，不复用信令混帧、不预留 UDP；该决策与 scrcpy「三通道分离」一致。
- **TCP 取舍**：可靠有序、无队头丢包重传问题，但实时音视频在弱网下会出现队头阻塞（一个包丢失拖累后续帧）；迟到 300ms 的帧往往比丢包更糟。
- **未来低延迟路径（待真机评估，不在云端落地）**：
  - 实时音视频可评估 UDP/RTP（应用层自管序号、丢包、抖动缓冲，参考 Moonlight/Zoom/Meet 的 UDP 模型）；
  - 或引入 WebRTC（P2P + STUN/ICE 打洞 + DTLS/SRTP），自带打洞、拥塞控制与抖动缓冲，但需要可达的 UDP 通道与打洞/中继后端，复杂度高于裸 TCP；
  - 选型前提是真机测到 UDP 可达性与 NAT 类型；当前局域网直连优先，中继兜底，不预设公网打洞能力。

### 5.3 静态硬件信息采集对照（M-E 硬件信息补全）

参照图吧工具箱 / AIDA64 的检测维度，把静态规格（非实时传感器）与实时遥测分开建模：静态规格走 `HardwareInfo` 快照（一次性采集、上线时携带），温度/占用/风扇/功耗等动态读数走既有 `TelemetryMetric`。

**维度对照表（截图样例：Intel Xeon E3-1241 v3 / B85 / 16GB DDR3 1333 / RX 580 8G / Flash War S500 Pro 512GB）**

| 分组 | 字段 | Windows 采集路径 | Android 采集路径 |
|---|---|---|---|
| CPU | 型号 / 物理核 / 逻辑线程 / 主频 / 架构 | WMI `Win32_Processor`：`Name`、`NumberOfCores`、`NumberOfLogicalProcessors`、`MaxClockSpeed`；架构读 `Win32_ComputerSystem.SystemType` | `Build.Hardware` / `Build.CPU_ABI`；核数读 `/sys/devices/system/cpu/` 或 `Runtime.availableProcessors()`；型号名常受厂商裁剪 |
| 主板 / BIOS | 厂商 / 型号 / 版本 / BIOS 版本 | WMI `Win32_BaseBoard`（Manufacturer/Product/Version）+ `Win32_BIOS`（SMBIOSBIOSVersion/ReleaseDate） | Android 无通用 SMBIOS；主板型号通常不可得，留空 |
| 内存 | 总量 / 内存条明细（容量/频率/厂商/部件号/插槽） | 总量 `Win32_ComputerSystem.TotalPhysicalMemory`；条明细 `Win32_PhysicalMemory`（Capacity(bytes)/Speed/Manufacturer/PartNumber/DeviceLocator） | 总量 `ActivityManager.MemoryInfo`；条明细 Android 不可得，仅上报总量 |
| 显卡 | 型号 / 显存 / 驱动版本 / 厂商 | WMI `Win32_VideoController`（Name/AdapterRAM/DriverVersion/VideoProcessor）；厂商按名称关键字归类 NVIDIA/AMD/Intel | GL 信息读 `GLES20.glGetString(GL_RENDERER)`；显存厂商受限，多留型号名 |
| 磁盘 | 型号 / 容量 / 接口 / 健康 | WMI `Win32_DiskDrive`（Model/Size/InterfaceType）；健康走 Smart（`Win32_DiskDriveStatus` 或可靠性计数器） | `StatFs` 得容量；型号/健康经 `Environment` 受限，多留型号名 |
| 网卡 | 名称 / MAC / 链路类型 | WMI `Win32_NetworkAdapter`（Name/MACAddress）；类型按名称关键字判 wifi/ethernet | `NetworkInterface.getByIndex()`；类型按接口名与 `ConnectivityManager` 辅助 |
| 声卡 | 名称列表 | WMI `Win32_SoundDevice`（Name） | 系统枚举受限，通常留空 |
| 显示器 | 型号 / 分辨率 / 主屏 | WMI `Win32_DesktopMonitor`（MonitorManufacturer/Name/ScreenWidth/ScreenHeight）；现代 Win10/11 常不回填 EDID 型号，取不到留空 | 无外接屏枚举；本机屏幕分辨率读 `DisplayMetrics`，型号留空 |
| 系统 | 系统名 / 架构 / 内核版本 | WMI `Win32_OperatingSystem`（Caption/OSArchitecture）+ `Win32_BIOS`/Build 号 | `Build.VERSION.RELEASE`、`Build.VERSION.SDK_INT`、`Build.BOARD`/`Build.BOOTLOADER` |

**开源 / 现成参考**
- Flutter `device_info_plus`（官方维护）：跨平台聚合设备信息，Windows 侧给 `numberOfCores`/`systemMemoryInMegabytes`，Android 侧给 Build 全字段；可作为字段口径参照。本项目红线倾向少引入第三方原生插件，静态规格由双端侧车自采集后统一编解码到 `HardwareInfo`，不直接把插件结构透传到对端。
- AIDA64 / 图吧工具箱维度：覆盖传感器（各温度、风扇转速、电压、电流、功耗）——这些属于实时遥测，沿用既有 `SensorKey` 数值通道；静态规格维度以上表为准，不照搬其专有硬件数据库。

**落地边界（云端口径）**
- 已在库：`HardwareInfo` 协议模型（CPU/主板/内存/显卡/磁盘/网卡/声卡/显示器/系统分组，脏 JSON 兜底解码），`PeerDevice.hardware` 快照透出，协议层往返与脏数据单测；`hardware` 信令帧贯穿仓库入站 / 增量保留 / 周期上报，概览硬件卡片渲染。
- 原生骨架已落（待真机编译验收）：Android `MainActivity.kt` 与 Windows `mesh_platform_handler.cpp` 各实现 `getHardwareInfo` 处理器，按上表 WMI / 系统服务采集并映射成 `HardwareInfo.toJson()` 同结构；采集不到的字段保持 null / 空串，禁止估算或占位。云端 Linux 无 MSVC / Android SDK 工具链，双端原生代码未经本机编译，由 CI `build-android` / `build-desktop` 兜底编译，真机读数验收。
- 传感器受限边界：温度（含核心级 / PCH / VRM / 主板分区，仅 `root\wmi` 的 `MSAcpi_ThermalZoneTemperature` 且常需管理员）、电压、电流、风扇转速、整机功耗在标准 WMI 与 Android 框架下均不可得；AIDA64 / 图吧工具箱这些读数依赖 OpenHardwareMonitor / LibreHardwareMonitor 一类内核态驱动。本项目不引入第三方内核驱动，此类读数保持空、不上报伪造值；遥测沿用通用 `TelemetryMetric` key-value，概览图标已为 voltage / current / power / fan 预留归类（SensorKey 已登记 `system.voltage` / `system.current` / `power.draw` / `fan.speed` / `cpu.power` / `gpu.power` / `memory.temperature`），待后续真机或授权驱动落地后直接出指标卡。
- 真机待核对：Android GL 型号 / 内存条明细 / 声卡枚举、Windows 显卡显存 32 位溢出、网卡链路类型关键字归类、磁盘 SMART 健康状态、Win32_DesktopMonitor EDID 回填情况。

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

## 7. 本轮联网核对来源清单（2026-12-16）

**官方文档**
- Android MediaProjection（中文官方）：`https://developer.android.google.cn/media/grow/media-projection?hl=zh-cn`
- WASAPI Loopback Recording（Microsoft Learn 中文）：`https://learn.microsoft.com/zh-cn/windows/win32/coreaudio/loopback-recording`
- `IMMDeviceEnumerator::GetDefaultAudioEndpoint`：`https://learn.microsoft.com/en-us/windows/win32/api/mmdeviceapi/nf-mmdeviceapi-immdeviceenumerator-getdefaultaudioendpoint`
- Android 音频输入共享（中文官方）：`https://developer.android.com/media/platform/sharing-audio-input?hl=zh-cn`
- pub.dev `cryptography`：`https://pub.dev/packages/cryptography`

**开源对照**
- scrcpy 控制协议文档：`https://raw.githubusercontent.com/Genymobile/scrcpy/master/doc/control.md`
- Moonlight（Sunshine 客户端）文档：`https://docs.lizardbyte.dev/projects/sunshine-client/latest/index.html`
- Moonlight 客户端仓库：`https://github.com/moonlight-stream/moonlight-qt`
- RustDesk 自托管架构说明：`https://odesk.me/blog/rustdesk-building-a-self-hosted-open-source-remote-desktop-in-rust`
- RustDesk Flathub 页（编码/加密/跨平台信息）：`https://flathub.org/fr/apps/com.rustdesk.RustDesk`

**说明**：以上链接为公开可查的官方文档与开源项目仓库；B站/抖音侧主要是二次技术解读文章，未作为选型依据。算法字段、版本与 API 细节以真机落地时重新核对官方页面为准。
