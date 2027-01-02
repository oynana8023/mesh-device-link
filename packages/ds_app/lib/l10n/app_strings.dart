/// 集中文案层（F-03.3）：ds_app 视图层专属文案与枚举映射。
///
/// 通用按钮与通道标签复用 `ds_ui` 的 `AppStrings`；本层只放双端视图专属内容。
library app_strings;

import 'package:ds_protocol/ds_protocol.dart';

/// 视图层常量文案与模板。
abstract final class AppStrings {
  // ---- 投屏采集目标（多显示器选屏 + 鼠标指针合成） ----

  static const captureTargetTitle = '投屏画面';
  static const captureTargetAuto = '自动（主屏）';
  static const captureTargetPrimary = '主屏';
  static const captureCursorLabel = '合成鼠标指针';
  static String captureTargetMonitor(int index) => '投屏改抓第 ${index + 1} 块屏';
  static const captureTargetAutoResumed = '投屏改回自动选屏';
  static const captureCursorOn = '投屏画面已合成鼠标指针';
  static const captureCursorOff = '投屏画面不再合成鼠标指针';
  static const cameraFacingTitle = '摄像头';
  static const cameraFacingFrontLabel = '前置';
  static const cameraFacingBackLabel = '后置';
  static const captureFacingFront = '摄像头改用前置';
  static const captureFacingBack = '摄像头改用后置';
  static const settingNotifyAccessTitle = '通知使用权';
  static const settingNotifyAccessChecking = '正在查询系统授权…';
  static const settingNotifyAccessGranted = '已授权：对端能看到本机的通知内容';
  static const settingNotifyAccessMissing = '未授权：系统里没给「通知使用权」，开关打开也读不到任何通知';
  static const settingNotifyAccessOpen = '去系统设置开启';

  // ---- 底部导航 ----

  static const navOverview = '概览';
  static const navDevices = '设备';
  static const navFiles = '文件';
  static const navAlerts = '告警';
  static const navSettings = '设置';

  /// 待确认配对邀请横幅：{count} 台设备请求配对，点击去确认。
  static String pendingPairingBanner(int count) => '有 $count 台设备请求配对，点击去确认';

  // ---- 配对邀请 / 移除设备 ----

  /// 邀请标题：{name} 请求加入网格。
  static String pairInviteTitle(String name) => '$name 请求加入网格';
  static const pairInviteHint = '配对后默认仅允许查看遥测';

  static const removePeerTitle = '解除配对';
  static const actionRemove = '移除';
  static String removePeerConfirm(String name) =>
      '确定要移除设备「$name」吗？移除后需重新配对才能连接。';

  // ---- 卸载 ----

  static const uninstallTitle = '卸载应用';
  static const uninstallSubtitleUnavailable = '当前暂不可用';
  static const uninstallSubtitleDesc = '移除应用、配置与配对记录';
  static const uninstallButton = '卸载';
  static const uninstallConfirmTitle = '卸载 DeviceMesh？';
  static const uninstallConfirmDesc = '将移除应用本体、本地配置与本机保存的配对记录。确认后调起系统卸载流程。';
  static const uninstallUnavailable = '卸载暂不可用';
  static const uninstallConfirmButton = '确认卸载';

  // ---- 诊断日志导出 ----

  static const diagExportTitle = '导出诊断日志';
  static const diagExportSubtitle = '汇总本机状态、对端会话与错误记录，复制后可回传给开发者排查';
  static const diagExportButton = '导出';
  static const diagExportDialogTitle = '诊断日志';
  static const diagExportCopy = '复制';
  static const diagExportCopied = '已复制诊断日志';
  static const diagExportSaved = '已保存到本机';
  static const diagExportSaveFallback = '原生落盘暂不可用，可在下方长按选择复制文本';

  // ---- 中继 / 信令 ----

  static const relayTitle = '中继 / 信令服务';
  static const relayHint = '留空仅走局域网发现';
  static const relayUrlHint = 'http://192.168.1.10:8760';
  static const relayTokenLabel = '中继鉴权 Token（可选）';
  static const relayTokenHint = '服务端启用密钥时填写';

  // ---- 配对设备对话框 ----

  static const pairDialogTitle = '配对设备';
  static const pairDialogPrompt = '选择在线设备发起邀请：';
  static const pairDialogNoChannel = '当前仅局域网发现，未连接中继或直连通道，暂不能发起配对。';
  static const pairDialogEmpty = '暂无在线设备，等待局域网 / 中继发现…';
  static const inviteAction = '邀请';
  static const pairNoChannelSnack = '无可用控制通道：仅局域网发现，需连接中继或直连后才能配对';

  static const manualConnectTitle = '手动直连（自动发现失败时）';
  static const manualConnectHint = '192.168.1.20:37022';
  static const manualConnectOk = '已发起直连，等待对端响应…';
  static const manualConnectError = '地址格式应为 IP:端口，例如 192.168.1.20:37022';
  static const noLanAdapter = '未检测到可用局域网网卡：当前可能仅有移动数据或未连 WiFi，'
      '无法广播发现；可在下方手动直连。';
  static String localAddresses(String addresses) => '本机地址：$addresses';
  static String broadcastLimited(String errors) =>
      '发现报文发送受限：$errors，请确认两台同网段，或用下方手动直连。';

  static const actionConnect = '连接';
  static const actionClose = '关闭';
  static const deviceConnected = '已连接';
  static const deviceDisconnected = '未连接';

  // ---- 快捷动作 ----

  static const quickActionTitle = '管理快捷动作';
  static const quickActionEmpty = '暂无自定义动作，在下方添加';
  static const quickActionDelete = '删除';
  static const quickNameLabel = '名称';
  static const quickNameHint = '如：打开音乐应用';
  static const quickKindLabel = '类型';
  static const quickKeyLabel = '主键';
  static const quickKeyHint = '如 c、tab、d、enter';
  static const quickTargetApp = '应用 / 路径';
  static const quickTargetUrl = '网址';
  static const quickTargetCommand = '命令白名单条目';
  static const quickTargetCommandHint = '只列出本机已登记的程序；对端拿不到路径也改不了参数。';
  static const quickTargetCommandEmpty = '本机命令白名单还是空的，先到设置里登记一个程序。';
  static const quickActionCommandMissing =
      '这条动作指向的命令条目已不在本机白名单里，去设置里登记同名条目，或删掉重建这条动作。';
  static const quickTargetShortcut = '目标';
  static const actionAdd = '添加';

  // ---- 空态 ----

  static const emptyProcess = '暂无进程数据';
  static const emptyBluetooth = '暂无已连接的蓝牙设备';
  static const emptyDisplay = '暂无显示器信息';
  static const emptyTrend = '暂无趋势数据';
  static const emptyDir = '暂无目录内容';
  static const emptyTransfer = '暂无文件传输任务';
  static const transferSendFile = '发送本机文件';
  static const transferPathHint = '本机文件的完整路径';
  static const transferSendAction = '开始发送';
  static const transferNeedPeer = '请先在设备页选中一台在线设备';
  static const transferSourceMissing = '这个路径下没有可发送的文件';
  static const transferStarted = '已开始发送';
  static const transferInboxHint = '接收目录';
  static const transferRetry = '重发';
  static const emptyClipboard = '暂无剪贴板内容';
  static const clipboardSendLocal = '发送本机剪贴板';
  static const clipboardCopied = '已复制到本机剪贴板';
  static const clipboardEmptyLocal = '本机剪贴板为空';
  static const clipboardSent = '本机剪贴板已发送';
  static const emptyAlerts = '暂无告警事件';
  static const emptyAudit = '暂无跨设备操作记录';
  static const emptyTelemetry = '暂无遥测数据';
  static const telemetryPeerNoMetric = '对端暂无可读指标';
  static const telemetryNotReceived = '已连接，尚未收到对端遥测';

  // ---- 告警阈值文案 ----

  static const alertCpuUsageHigh = 'CPU 占用偏高';
  static const alertCpuTempHigh = 'CPU 温度偏高';
  static const alertBatteryTempHigh = '电池温度偏高';
  static const alertBatteryTempCritical = '电池温度过高';
  static const alertBatteryLow = '电量偏低';

  // ---- 链路诊断文案 ----

  static const diagPeerNotSeen = '未在局域网或中继发现该设备：确认两台在同一 Wi-Fi，或已登录同一中继服务。';
  static const diagPeerOffline = '设备当前离线，等待自动重连；长时间未恢复可检查网络后重试。';
  static const diagNoChannel = '仅被发现，尚未建立控制通道：等待直连/中继建链，或手动直连该地址。';
  static const diagViaRelay = '当前经云端中继转发，延迟与抖动通常高于局域网直连。';
  static const diagHealthy = '链路正常，控制通道已建立。';
  static const diagCapabilityMissing = '尚未收到对端能力声明：命令入口暂不可用，等待能力帧到达或重连。';
  static const diagPermissionBasic = '当前为基础权限（仅查看状态）：需到设备页升级为二级控制后才能遥控。';
  static const diagPeerCatalogEmpty = '对端暂未开放可受控命令（能力目录为空），控制入口暂不可用。';

  // ---- 链路断开 / 配对锁定 ----

  static const linkDirectDropped = '直连链路已断开';
  static const linkListenDropped = '直连监听已断开';
  static const pairingLocked = '配对尝试已锁定，请稍后再试';
  static const permissionNotGranted = '本地网络 / 附近设备权限未授予';

  // ---- 命令回执兜底 ----

  static const cmdChannelUnavailable = '当前平台命令执行通道不可用';
  static const cmdChannelNotRegistered = '原生命令执行通道未注册';
  static const cmdExecFailed = '命令执行失败';
  static const cmdNativeUnimplemented = '原生侧未实现该命令';
  static const cmdTimeout = '回执超时（10 秒），对端可能无响应';
  static const cmdNonInputRejected = '非输入类命令不可经触摸回传下发';
  static const cmdDenied = '权限不足：尚未获得对应控制授权';
  static const cmdUnsupported = '当前平台不支持该操作';
  static String cmdInvalidArg(String detail) => '参数无效：$detail';
  static String cmdFail(String detail) => '操作失败：$detail';

  // ---- 卸载 / 外设 ----

  static const uninstallNotSupported = '当前平台卸载流程尚未落地';
  static const uninstallInvoked = '已调起系统卸载流程';
  static const uninstallChannelUnavailable = '原生卸载通道不可用';
  static const uninstallTriggerFailed = '卸载触发失败';
  static const peerNotSelected = '未选择对端设备';
  static const peerUnreachableSession = '对端不可达，无法发起串流';
  static const peripheralStartFailed = '外设启动失败';
  static String peripheralRecoveryGaveUp(int n) => '已重试 $n 次仍连不上对端采集，停止自动恢复';
  static String peripheralRecoveryRetrying(int n, int waitSec) =>
      '第 $n 次重连失败，约 $waitSec 秒后再试';

  static const cameraDeviceTitle = '摄像头';
  static const cameraControlUnavailable = '当前平台不支持手动曝光 / 对焦';
  static const cameraControlApplied = '曝光 / 对焦已下发';
  static const cameraExposureAuto = '曝光自动';
  static const cameraExposureManual = '曝光手动';
  static const cameraFocusAuto = '对焦自动';
  static const cameraFocusManual = '对焦手动';
  static String cameraExposureMsLabel(int ms) => '曝光 $ms ms';
  static String cameraFocusDipLabel(String dip) => '焦距 $dip dip';
  static const cameraDeviceChoose = '选择摄像头';
  static const cameraDeviceUnavailable = '当前平台不支持枚举摄像头';
  static const cameraDeviceEmpty = '未枚举到摄像头';
  static const cameraDeviceFollowDefault = '跟随默认（按朝向后置/前置）';
  static const cameraDeviceFollowDefaultHint = '不指定具体摄像头，按朝向自动挑一颗';
  static String cameraDeviceSelected(String name) => '已选定摄像头：$name';

  // ---- 端到端加密 ----

  static const e2eeTitle = '端到端加密';
  static const e2eeSub = '控制信令经 P-256 密钥协商派生会话密钥；两端指纹一致才说明中间没人换密钥。';
  static const e2eeStateIdle = '未协商';
  static const e2eeStatePending = '协商中';
  static const e2eeStateEstablished = '已建立，待对端确认';
  static const e2eeStateEstablishedConfirmed = '已建立，双向校验通过';
  static const e2eeStateFailed = '协商失败';
  static String e2eeFingerprintValue(String fingerprint) => '指纹 $fingerprint';
  static const e2eeFingerprintHint = '两端显示的指纹必须完全相同；不一致说明链路被中间人插手，别在此时发敏感命令。';
  static const e2eeStart = '开始协商';
  static const e2eeRestart = '重新协商';
  static const e2eeNoPeer = '暂无在线对端，先配对并让对端上线。';
  static String e2eePeerHint(String peer) => '协商对端：$peer';

  // ---- 设置分组 ----

  static const sectionGeneral = '通用';
  static const sectionGestureControl = '手势控制';
  static const settingGestureControl = '允许配对的电脑操作本机屏幕';
  static const settingGestureControlSub =
      '开启系统「无障碍」里的 DeviceMesh 手势控制后，电脑看手机屏幕时可以直接点按 / 拖动 / 滚动；本服务只注入手势，不读取屏幕内容。';
  static const settingOpenAccessibility = '打开无障碍设置';
  static const sectionLanguage = '语言';
  static const langSystem = '跟随系统';
  static const langZh = '简体中文';
  static const langEn = 'English';
  static const sectionProcess = '后台进程';
  static const sectionBluetooth = '蓝牙外设';
  static const sectionDisplay = '显示器';
  static const sectionTrend = '趋势';
  static const sectionMedia = '媒体';
  static const sectionSystem = '系统控制';
  static const settingAutoStart = '开机自动启动';
  static const settingAutoStartSub = "开机后自动启动；受系统后台策略限制";
  static const settingTelemetryShare = '遥测共享';
  static const settingDiscoverable = '局域网可发现';
  static const settingClipboardSync = '剪贴板同步';
  static const settingBackgroundKeepAlive = '后台常驻（锁屏不断连）';
  static const batteryExemptTitle = '后台不受电池优化限制';
  static const batteryExemptOk = '已加入白名单';
  static const batteryExemptMissing = '未加入：锁屏后可能被断网';
  static const batteryExemptUnsupported = '本机无此机制';
  static const batteryExemptAction = '去授权';
  static const batteryExemptGuide =
      '小米 / 华为 / OPPO / vivo 等还需在系统设置里允许「自启动」与「后台运行」，'
      '否则系统仍可能冻结本应用。';
  static const settingNotifySync = '通知流转';
  static const settingCloseToTray = '关闭窗口时最小化到托盘';
  static const settingCloseToTrayHint = '开启后点窗口关闭只是收起界面，会话、文件传输与投屏继续运行；'
      '要彻底退出请右键托盘图标选「退出 DeviceMesh」。关闭本项则关闭即退出。';
  static const settingCommandWhitelist = '命令白名单';
  static const settingCommandWhitelistHint = '只有登记在这里的程序，对端才能按 ID 触发运行；'
      '路径与参数全部留在本机，对端看不到也改不了。只接受 .exe，脚本与解释器一律拒绝。';
  static const commandWhitelistEmpty = '还没有登记任何程序';
  static const commandWhitelistAdd = '登记程序';
  static const commandWhitelistEdit = '编辑';
  static const commandWhitelistRemove = '删除';
  static const commandWhitelistIdLabel = '标识（对端用这个 ID 调用）';
  static const commandWhitelistPathLabel = '程序完整路径（.exe）';
  static const commandWhitelistArgsLabel = '参数（可选，多个用空格分隔）';
  static const commandWhitelistIdHint = '不含空格与控制字符，最长 32 位';
  static const commandWhitelistSaved = '已保存';
  static const commandWhitelistInvalidId = '标识不合法：不含空格与控制字符，最长 32 位';
  static const commandWhitelistInvalidPath = '路径必须是以 .exe 结尾的完整路径';
  static const commandWhitelistRemoved = '已删除该条目';
  static const settingEchoCancellation = '回声消除';
  static const settingEchoCancellationHint =
      '麦克风采集时减掉本机扬声器漏回去的对端声音。双向同时出声（电脑外放 + 手机当麦）时关掉会明显听到自己的回声。';
  static String audioLatencyLabel(int ms) => '链路延迟 ~$ms ms';
  static String audioLatencyWithDropsLabel(int ms, int drops) =>
      '链路延迟 ~$ms ms · 已丢 $drops 帧迟到帧';
  static const sectionMaintain = '维护';
  static const sectionPeripheral = '外设复用';
  static const sectionDir = '共享目录（只读）';
  static const sectionTransfer = '传输任务';
  static const sectionClipboard = '剪贴板';
  static const sectionNotify = '设备通知';
  static const sectionAlert = '告警事件';
  static const sectionAudit = '操作记录';

  // ---- 硬件信息 ----

  static const sectionHardware = '硬件信息';
  static const hwProcessor = '处理器';
  static const hwBoard = '主板';
  static const hwMemory = '内存';
  static const hwGpu = '显卡';
  static const hwDisk = '磁盘';
  static const hwNetwork = '网络';
  static const hwAudio = '音频';
  static const hwMonitor = '显示器';
  static const hwSystem = '系统';
  static const hwFieldModel = '型号';
  static const hwFieldCores = '核心 / 线程';
  static const hwFieldClock = '主频';
  static const hwFieldCapacity = '容量';
  static const hwFieldFreq = '频率';
  static const hwFieldVram = '显存';
  static const hwFieldDriver = '驱动';
  static const hwFieldVendor = '厂商';
  static const hwFieldMac = 'MAC 地址';
  static const hwFieldSpeed = '链路速率';
  static const netOnline = '已连接';
  static const netOffline = '未连接';
  static const hwFieldArch = '架构';
  static const hwFieldBios = 'BIOS';
  static const hwFieldVersion = '版本';
  static const hwFieldSlot = '插槽';
  static const hwFieldHealth = '健康';
  static const hwFieldKernel = '内核版本';
  static const hwFieldResolution = '分辨率';
  static const hwKindWifi = '无线网络';
  static const hwKindEthernet = '以太网';
  static const primaryTag = '主屏';
  static const hwEmpty = '硬件信息待采集';

  // ---- 外设 / 触摸板 / 导航 ----

  static const fallbackName = '设备';
  static const touchpadMode = '触摸板模式';
  static const touchpadAreaHint = '滑动控制指针 · 点按左键\n右键点按 · 滚轮滚动';
  static const portraitHint = '触摸板模式建议横屏使用，横屏下触控区与控制列左右铺开。';
  static const peripheralSelectHint = '需先选择对端设备';
  static const peripheralNotReady = '该外设管线尚未接通';
  static const quickActionSection = '快捷动作';
  static const quickActionSectionTooltip = '管理自定义动作';
  static const devicesTab = '设备';
  static const pairTooltip = '配对 / 手动加入';
  static const unavailable = '不可用';

  /// 当前链路真正在用的编码（技术名词，两种语言都写原样）。
  ///
  /// 不做「智能选择」这种含糊表述：用户要能一眼看出这路是在真压缩，还是回落到
  /// 逐帧 JPEG，否则画质变糊时无从判断是链路问题还是编码问题。
  static String videoEncodingLabel(VideoEncoding encoding) =>
      switch (encoding) {
        VideoEncoding.h264 => 'H.264',
        VideoEncoding.h265 => 'H.265',
        VideoEncoding.rawYuv => '未压缩 YUV',
        VideoEncoding.mjpeg => '逐帧 JPEG',
      };

  /// 音频编码标签：PCM16 与 IMA-ADPCM 差 4 倍码率，值得写在卡片上。
  static String audioEncodingLabel(AudioEncoding encoding) =>
      switch (encoding) {
        AudioEncoding.pcm16 => 'PCM16 裸流',
        AudioEncoding.opus => 'Opus',
        AudioEncoding.aac => 'AAC',
        AudioEncoding.imaAdpcm => 'IMA-ADPCM 4:1',
      };

  // ---- 通用按钮 ----

  static const cancel = '取消';
  static const reject = '拒绝';
  static const accept = '接受';
  static const retry = '重试';

  // ---- 回执 / 空提醒 ----

  static const receiptSuccess = '最近操作成功';
  static const receiptFail = '操作失败';
  static const emptyRemind = '暂无提醒';

  // ---- 链路状态 ----

  static const linkCollectingLocal = '正在采集本机数据…';
  static const linkEstablishing = '正在建立链路…';
  static const linkOnline = '链路在线';
  static const linkOffline = '离线，等待自动重连';
  static const linkFail = '连接失败';
  static const linkIdle = '未连接';

  // ---- 运行时长 ----

  static String runtimeMinutes(int minutes) => '运行 $minutes 分钟';
  static String runtimeHours(int hours, int rest) => '运行 $hours 小时 $rest 分';

  // ---- 审计回落 ----

  static const unknownDevice = '未知设备';
  static const selfLabel = '本机';
  static String idEllipsis(String id) => '${id.substring(0, 8)}…';

  // ---- 审计摘要 / 回执 / 状态模板（带参数）----

  /// 直连监听启动失败：{error} 为异常对象。
  static String listenStartFailed(Object error) => '局域网直连监听启动失败：$error';
  static String manualConnect(String host, int port) => '手动直连 $host:$port';
  static String acceptPairInvite(String name) => '接受 $name 加入网格';
  static String declinePairInvite(String name) => '拒绝 $name 的配对邀请';
  static String noChannelInvitePeer(String peerId) =>
      '无可用控制通道，无法向 $peerId 发起邀请（仅局域网发现，需中继或直连）';
  static String invitePeer(String peerId) => '向 $peerId 发起配对邀请';
  static String localCollectFailed(Object error) => '本机采集失败：$error';
  static String mediaChannelFailed(Object error) => '媒体通道建立失败：$error';
  static const peerStoppedStream = '对端停止串流';
  static const videoDecodeUnsupported = '对端推的是 H.264，本机连续解码失败，已停止尝试（请改用 JPEG）';

  // ---- 入站外设授权弹窗 ----

  static const inboundConsentTitle = '外设使用请求';
  static const inboundConsentHint = '同意后，对端的声音 / 画面会经本机输出；随时可在概览页关掉。';
  static const inboundConsentAccept = '同意';
  static const inboundConsentReject = '拒绝';

  // ---- 声音输出端点 ----

  static const audioOutputTitle = '声音输出';
  static const audioOutputEmpty = '对端没暴露可用的输出端点';
  static const audioOutputApplied = '输出已切换';
  static const audioOutputFailed = '输出切换失败';
  static const audioOutputFollowSystem = '跟随系统默认';
  static const audioOutputCurrentDefault = '当前系统默认';
  static const audioOutputCancel = '取消';

  /// 「谁」请求使用「哪个外设」。
  static String inboundConsentBody(String peer, String role) =>
      '$peer 想使用本机的$role';
  static const streamRestarting = '重新发起串流';
  static const userStoppedStream = '用户停止串流';
  static String relayLinkException(int failures, Object error) =>
      '中继链路异常（已连续失败 $failures 次）：$error';
  static String lanDiscoveryRunning(int port) =>
      '局域网发现运行中（UDP $port，广播 + 组播兜底）';
  static String lanDiscoveryStartFailed(Object error) => '局域网发现启动失败：$error';
  static const permissionNotGrantedDetail =
      '本地网络 / 附近设备权限未授予：请到系统设置允许后自动发现，或使用中继 / 手动直连';
  static String unknownSignalFrom(String from) => '收到来自 $from 的未知信令';
  static String permissionRejected(String permission, String kind) =>
      '未授予 $permission，拒绝接收 $kind';
  static String commandUnreachable(String name) => '对端不可达，命令 $name 未下发';
  static String commandChannelNotConnected(String name) => '控制通道未连接，无法下发 $name';
  static String commandExecException(Object error) => '执行异常：$error';
}

/// 蓝牙类型中文标签。
String bluetoothKindLabel(BluetoothKind kind) => switch (kind) {
      BluetoothKind.headset => '耳机',
      BluetoothKind.speaker => '音箱',
      BluetoothKind.input => '输入设备',
      BluetoothKind.other => '其他',
      BluetoothKind.unknown => '未知',
    };

/// 设备类型中文标签。
String deviceTypeLabel(DeviceType type) => switch (type) {
      DeviceType.windows => 'Windows 电脑',
      DeviceType.android => 'Android 手机',
      DeviceType.unknown => '未知设备',
    };

/// 传输任务状态中文标签。
String transferStatusLabel(TransferStatus status) => switch (status) {
      TransferStatus.queued => '排队中',
      TransferStatus.transferring => '传输中',
      TransferStatus.paused => '已暂停',
      TransferStatus.done => '已完成',
      TransferStatus.failed => '失败',
      TransferStatus.canceled => '已取消',
    };

/// 传输方向中文标签。
String transferDirectionLabel(TransferDirection direction) =>
    switch (direction) {
      TransferDirection.download => '下载',
      TransferDirection.upload => '上传',
    };

/// 特性标识 → 可读中文；未覆盖原样返回。
String featureLabel(String feature) => switch (feature) {
      'telemetry' => '遥测',
      'processes' => '进程',
      'bluetooth' => '蓝牙',
      'clipboard' => '剪贴板',
      'notify' => '通知',
      'media' => '媒体',
      'displays' => '显示器',
      'fileBrowse' => '文件浏览',
      _ => feature,
    };

/// 快捷动作类型中文标签。
String quickActionKindLabel(QuickActionKind kind) => switch (kind) {
      QuickActionKind.shortcut => '组合快捷键',
      QuickActionKind.launchApp => '启动应用',
      QuickActionKind.openUrl => '打开网址',
      QuickActionKind.runCommand => '运行命令',
    };

/// 配对状态中文标签。
String pairingStatusLabel(PairingStatus status) => switch (status) {
      PairingStatus.pending => '等待确认',
      PairingStatus.accepted => '已接受',
      PairingStatus.declined => '已拒绝',
      PairingStatus.expired => '已过期',
    };
