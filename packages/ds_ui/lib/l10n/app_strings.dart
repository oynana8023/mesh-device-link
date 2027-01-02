/// 集中文案层（F-03）。
///
/// 所有用户可见的 UI 文案在此单一出口定义，避免在组件里散落硬编码中文；
/// 后续接入 ARB / 多语言时，只需替换本层实现，调用方不改动。
///
/// 分组：通用按钮、权限、外设角色、显示器、趋势曲线。
library app_strings;

import 'package:ds_protocol/ds_protocol.dart';

/// 通用按钮与短文案。
abstract final class AppStrings {
  /// 取消。
  static const cancel = '取消';

  /// 确认授权（权限面板二次确认）。
  static const confirmAuthorize = '确认授权';

  /// 同意（外设入站待接纳）。
  static const accept = '同意';

  /// 拒绝（外设入站待接纳）。
  static const decline = '拒绝';

  /// 权限档位授权确认标题：「授予 {level}？」。
  static String confirmTitle(String level) => '授予「$level」？';

  /// 已放行分组后缀。
  static const grantedSuffix = ' · 已放行';

  // ---- 权限风险提示 ----

  static const riskBasic = '不会放行任何控制能力。';
  static const riskStandard = '不含摄像头、外设复用、锁屏注销、输入注入与进程控制。';
  static const riskFull = '将放行电源、会话、输入、进程、外设、摄像头、剪贴板与通知读取等敏感项；远程关机始终禁止。';

  // ---- 外设会话状态 ----

  static const statusNegotiating = '协商中…';
  static const awaitingFirstFrame = '已连上，等待首帧画面…';
  static const retryNow = '立即重试';
  static const awaitingFirstAudio = '已连上，等待首帧音频…';
  static String streamSilentHint(int seconds) =>
      '已 $seconds 秒没收到数据：链路是通的，问题在对端采集（权限 / 被系统静音 / 被别的应用占用）';
  static const previewTouchHint = '点按 / 双击 / 拖动画面可直接操作对端指针';
  static const statusOnline = '在线';
  static const statusHealthy = '链路正常';
  static const statusReconnecting = '链路重连中…';
  static const statusStopped = '已停止';
  static const statusError = '会话出错';
  static const statusAvailable = '设备可用';
  static const statusUnsupported = '当前设备不支持';

  /// 协商回落到基线规格（编码无交集）时的降级提示。
  static const statusFallback = '已降级';

  /// 入站会话等待本地决策副标题。
  static const pendingSubtitle = '对端请求接入，待本地决策';

  /// 抖动摘要：抖动 {ms} ms。
  static String jitterLabel(String ms) => '抖动 $ms ms';

  /// 丢包摘要：丢包 {pct}%。
  static String packetLossLabel(String pct) => '丢包 $pct%';

  // ---- 显示器 ----

  static const unknownResolution = '分辨率未知';
  static const unnamedDisplay = '显示器';
  static const primaryTag = '主屏';

  /// 亮度：{pct}% 亮度。
  static String brightnessLabel(String pct) => '$pct% 亮度';

  // ---- 趋势曲线 ----

  static const insufficientData = '暂无足够数据';

  // ---- 媒体控制条 ----

  static const mediaTitleEmpty = '暂无正在播放的内容';
  static const mediaArtistEmpty = '媒体会话未连接';
  static const mediaPrev = '上一首';
  static const mediaPlay = '播放';
  static const mediaPause = '暂停';
  static const mediaNext = '下一首';
  static const mediaMute = '静音';
  static const mediaUnmute = '取消静音';
  static const mediaStop = '停止媒体';

  // ---- 系统控制（音量 / 亮度 / 闪光灯 / 响铃）----

  static const sysVolume = '音量';
  static const sysBrightness = '亮度';
  static const sysFlashlight = '闪光灯';
  static const sysRing = '响铃寻机';
  static const sysVolumeNote = '以目标值下发，未同步对端当前值';
  static const sysDisplayOff = '熄屏';
  static const sysDisplayOn = '亮屏';
  static const sysDisplayPowerNote = '只关显示器，系统与下载照常运行';

  // ---- 文件 / 剪贴板 / 外设 ----

  static const dirLabel = '目录';
  static const clipboardImage = '(图片)';
  static const kindOther = '其他';

  // ---- 审计 / 通道 ----

  static const channelLan = '局域网';
  static const channelRelay = '中继';
  static const errorPrefix = '错误：';

  // ---- 链路徽标 ----

  static const badgeOffline = '离线';
  static const badgeLanDirect = '局域网直连';
  static const badgeRelayForward = '中继转发';
  static const badgeConnected = '已连接';

  // ---- 预设快捷键 ----

  static const presetLock = '锁屏';
  static const presetShowDesktop = '显示桌面';
  static const presetSwitchWindow = '切换窗口';
  static const presetCopy = '复制';
  static const presetPaste = '粘贴';
  static const presetTaskManager = '任务管理器';
}

/// 告警级别中文标签。
String alertLevelLabel(AlertLevel level) => switch (level) {
      AlertLevel.info => '信息',
      AlertLevel.warning => '警告',
      AlertLevel.critical => '严重',
    };

/// 审计结果中文标签。
String auditResultLabel(AuditResult result) => switch (result) {
      AuditResult.success => '成功',
      AuditResult.denied => '已拒绝',
      AuditResult.failed => '失败',
    };

/// 链路徽标文案：离线优先；在线时按通道类型给出标签。
String channelBadgeLabel(ChannelMode channel, {required bool online}) {
  if (!online) return AppStrings.badgeOffline;
  return switch (channel) {
    ChannelMode.lan => AppStrings.badgeLanDirect,
    ChannelMode.relay => AppStrings.badgeRelayForward,
    ChannelMode.unknown => AppStrings.badgeConnected,
  };
}

/// 审计动作名 → 可读中文；未覆盖的动作原样展示，不臆造。
String auditActionLabel(String action) => switch (action) {
      'volumeSet' => '音量调节',
      'displayBrightnessSet' => '亮度调节',
      'displaySaturationSet' => '饱和度调节',
      'displayPower' => '亮屏 / 熄屏',
      'processLaunch' => '启动应用',
      'processTerminate' => '结束进程',
      'systemSleep' => '休眠',
      'systemRestart' => '重启',
      'systemWake' => '网络唤醒',
      'flashlightToggle' => '闪光灯',
      'ringPhone' => '响铃寻机',
      'capturePhoto' => '拍照',
      'peripheralStart' => '开启外设串流',
      'peripheralStop' => '关闭外设串流',
      'mediaPlayPause' => '播放 / 暂停',
      'mediaNext' => '下一首',
      'mediaPrevious' => '上一首',
      'mediaStop' => '停止媒体',
      'mediaMuteToggle' => '静音切换',
      'systemLock' => '锁屏',
      'systemLogoff' => '注销用户',
      'sendShortcut' => '快捷键',
      'runQuickAction' => '快捷动作',
      'scheduleAction' => '定时动作',
      'clipboardPush' => '推送剪贴板',
      'displaySwitch' => '切换显示器',
      'pointerMove' => '指针移动',
      'pointerTap' => '指针点击',
      'pointerScroll' => '滚轮滚动',
      'pointerDrag' => '指针拖拽',
      'keyText' => '输入文本',
      'uninstallApp' => '卸载应用',
      'fileCopy' => '文件传输',
      _ => action,
    };

/// 权限位中文标签（ds_protocol 枚举 → 展示文案）。
String permissionLabel(Permission permission) => switch (permission) {
      Permission.viewTelemetry => '查看遥测',
      Permission.controlVolume => '音量控制',
      Permission.controlDisplay => '显示控制',
      Permission.controlProcess => '进程控制',
      Permission.controlAudioDevice => '外接音频',
      Permission.fileRead => '文件浏览',
      Permission.fileCopy => '文件复制',
      Permission.powerSleep => '休眠',
      Permission.powerRestart => '重启',
      Permission.powerWake => '唤醒',
      Permission.controlPhoneLocator => '找手机',
      Permission.controlPhoneFlash => '闪光灯',
      Permission.controlPhoneCamera => '拍照',
      Permission.controlPeripheral => '外设复用',
      Permission.controlMedia => '媒体控制',
      Permission.controlSession => '锁屏 / 注销',
      Permission.controlInput => '输入与动作',
      Permission.clipboardSync => '剪贴板同步',
      Permission.controlDisplaySwitch => '显示器切换',
      Permission.readNotification => '读取通知',
    };

/// 外设角色中文标签。
String peripheralRoleLabel(PeripheralRole role) => switch (role) {
      PeripheralRole.camera => '外置摄像头',
      PeripheralRole.microphone => '外置麦克风',
      PeripheralRole.speaker => '外置喇叭',
      PeripheralRole.radio => '收音机扩展',
      PeripheralRole.extendedScreen => '副屏扩展',
    };

/// 视频编码中文标签：卡片上写明「这一路到底走的是什么」。
///
/// 不写成「H.264 / JPEG 智能选择」这种含糊话——用户要能一眼看出当前这路是真的
/// 在压缩，还是回落到了逐帧 JPEG，否则画质变糊时无从判断是链路问题还是编码问题。
String videoEncodingLabel(VideoEncoding encoding) => switch (encoding) {
      VideoEncoding.h264 => 'H.264',
      VideoEncoding.h265 => 'H.265',
      VideoEncoding.rawYuv => '未压缩 YUV',
      VideoEncoding.mjpeg => '逐帧 JPEG',
    };

/// 音频编码中文标签：PCM16 与 IMA-ADPCM 差 4 倍码率，值得写在卡片上。
String audioEncodingLabel(AudioEncoding encoding) => switch (encoding) {
      AudioEncoding.pcm16 => 'PCM16 裸流',
      AudioEncoding.opus => 'Opus',
      AudioEncoding.aac => 'AAC',
      AudioEncoding.imaAdpcm => 'IMA-ADPCM 4:1',
    };

/// 外设串流方向中文标签：sink 为本机接收对端码流并外放 / 挂载；source 为本机采集并推流给对端。
String peripheralDirectionLabel(PeripheralStreamDirection direction) =>
    switch (direction) {
      PeripheralStreamDirection.sink => '本机外放',
      PeripheralStreamDirection.source => '推给对端',
    };
