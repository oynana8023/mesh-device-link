/// ds_ui 基础组件包的轻量本地化字典（F-03.10）。
///
/// 与 ds_app 字典同构但独立成包，避免基础包反向依赖应用层。当前仅落地
/// 中文（zh）与英文（en）；英文为最小可切换集合，未在本层覆盖的静态常量
/// 仍回落 `app_strings.dart` 中文，后续逐组件迁移时补齐，不以占位符冒充完整翻译。
library ui_localizations;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_strings.dart' as fallback;

/// ds_ui 支持的语言条目。
enum UiLocale {
  zh,
  en,
}

extension UiLocaleX on UiLocale {
  /// 由系统/设置传入的 [Locale] 解析为受支持条目；未识别一律回落中文。
  static UiLocale resolve(Locale? locale) =>
      locale?.languageCode == 'en' ? UiLocale.en : UiLocale.zh;
}

/// 按当前语言提供组件层标签文案的字典。
///
/// 中文不另存一份，直接委托既有顶层标签函数；英文只覆盖确定可译的枚举与
/// 动作标签，未覆盖项（如 `auditActionLabel` 未知动作）原样返回。
class UiStringsDictionary {
  final UiLocale locale;

  const UiStringsDictionary(this.locale);

  bool get _isEn => locale == UiLocale.en;

  /// 外设角色标签。
  String peripheralRoleLabel(PeripheralRole role) => switch (role) {
        PeripheralRole.camera =>
          _isEn ? 'External camera' : fallback.peripheralRoleLabel(role),
        PeripheralRole.microphone =>
          _isEn ? 'External mic' : fallback.peripheralRoleLabel(role),
        PeripheralRole.speaker =>
          _isEn ? 'External speaker' : fallback.peripheralRoleLabel(role),
        PeripheralRole.radio =>
          _isEn ? 'Radio extension' : fallback.peripheralRoleLabel(role),
        PeripheralRole.extendedScreen =>
          _isEn ? 'Extended display' : fallback.peripheralRoleLabel(role),
      };

  /// 外设串流方向标签：sink 本机外放 / 挂载，source 本机采集推流给对端。
  String peripheralDirectionLabel(PeripheralStreamDirection direction) =>
      switch (direction) {
        PeripheralStreamDirection.sink =>
          _isEn ? 'Play here' : fallback.peripheralDirectionLabel(direction),
        PeripheralStreamDirection.source =>
          _isEn ? 'Send to peer' : fallback.peripheralDirectionLabel(direction),
      };

  /// 告警级别标签。
  String alertLevelLabel(AlertLevel level) => switch (level) {
        AlertLevel.info => _isEn ? 'Info' : fallback.alertLevelLabel(level),
        AlertLevel.warning =>
          _isEn ? 'Warning' : fallback.alertLevelLabel(level),
        AlertLevel.critical =>
          _isEn ? 'Critical' : fallback.alertLevelLabel(level),
      };

  /// 审计结果标签。
  String auditResultLabel(AuditResult result) => switch (result) {
        AuditResult.success =>
          _isEn ? 'Success' : fallback.auditResultLabel(result),
        AuditResult.denied =>
          _isEn ? 'Denied' : fallback.auditResultLabel(result),
        AuditResult.failed =>
          _isEn ? 'Failed' : fallback.auditResultLabel(result),
      };

  /// 审计动作名 → 可读标签；未覆盖的动作原样展示，不臆造。
  String auditActionLabel(String action) {
    if (!_isEn) return fallback.auditActionLabel(action);
    return switch (action) {
      'volumeSet' => 'Volume',
      'displayBrightnessSet' => 'Brightness',
      'displaySaturationSet' => 'Saturation',
      'displayPower' => 'Screen on/off',
      'processLaunch' => 'Launch app',
      'processTerminate' => 'Kill process',
      'systemSleep' => 'Sleep',
      'systemRestart' => 'Restart',
      'systemWake' => 'Wake-on-LAN',
      'flashlightToggle' => 'Flashlight',
      'ringPhone' => 'Ring',
      'capturePhoto' => 'Capture photo',
      'peripheralStart' => 'Start peripheral stream',
      'peripheralStop' => 'Stop peripheral stream',
      'mediaPlayPause' => 'Play / pause',
      'mediaNext' => 'Next',
      'mediaPrevious' => 'Previous',
      'mediaStop' => 'Stop media',
      'mediaMuteToggle' => 'Mute toggle',
      'systemLock' => 'Lock',
      'systemLogoff' => 'Log out',
      'sendShortcut' => 'Shortcut',
      'runQuickAction' => 'Quick action',
      'scheduleAction' => 'Scheduled action',
      'clipboardPush' => 'Push clipboard',
      'displaySwitch' => 'Switch display',
      'pointerMove' => 'Move pointer',
      'pointerTap' => 'Pointer tap',
      'pointerScroll' => 'Scroll',
      'pointerDrag' => 'Drag',
      'keyText' => 'Type text',
      'uninstallApp' => 'Uninstall app',
      'fileCopy' => 'File transfer',
      _ => action,
    };
  }

  /// 权限位标签（ds_protocol 枚举 → 展示文案）。
  String permissionLabel(Permission permission) => switch (permission) {
        Permission.viewTelemetry =>
          _isEn ? 'View telemetry' : fallback.permissionLabel(permission),
        Permission.controlVolume =>
          _isEn ? 'Volume control' : fallback.permissionLabel(permission),
        Permission.controlDisplay =>
          _isEn ? 'Display control' : fallback.permissionLabel(permission),
        Permission.controlProcess =>
          _isEn ? 'Process control' : fallback.permissionLabel(permission),
        Permission.controlAudioDevice =>
          _isEn ? 'External audio' : fallback.permissionLabel(permission),
        Permission.fileRead =>
          _isEn ? 'Browse files' : fallback.permissionLabel(permission),
        Permission.fileCopy =>
          _isEn ? 'Copy files' : fallback.permissionLabel(permission),
        Permission.powerSleep =>
          _isEn ? 'Sleep' : fallback.permissionLabel(permission),
        Permission.powerRestart =>
          _isEn ? 'Restart' : fallback.permissionLabel(permission),
        Permission.powerWake =>
          _isEn ? 'Wake' : fallback.permissionLabel(permission),
        Permission.controlPhoneLocator =>
          _isEn ? 'Find phone' : fallback.permissionLabel(permission),
        Permission.controlPhoneFlash =>
          _isEn ? 'Flashlight' : fallback.permissionLabel(permission),
        Permission.controlPhoneCamera =>
          _isEn ? 'Take photo' : fallback.permissionLabel(permission),
        Permission.controlPeripheral =>
          _isEn ? 'Peripheral reuse' : fallback.permissionLabel(permission),
        Permission.controlMedia =>
          _isEn ? 'Media control' : fallback.permissionLabel(permission),
        Permission.controlSession =>
          _isEn ? 'Lock / log out' : fallback.permissionLabel(permission),
        Permission.controlInput =>
          _isEn ? 'Input & actions' : fallback.permissionLabel(permission),
        Permission.clipboardSync =>
          _isEn ? 'Clipboard sync' : fallback.permissionLabel(permission),
        Permission.controlDisplaySwitch =>
          _isEn ? 'Switch display' : fallback.permissionLabel(permission),
        Permission.readNotification =>
          _isEn ? 'Read notifications' : fallback.permissionLabel(permission),
      };

  /// 链路徽标文案：离线优先；在线时按通道类型给出标签。
  String channelBadgeLabel(ChannelMode channel, {required bool online}) {
    if (!online) return _isEn ? 'Offline' : fallback.AppStrings.badgeOffline;
    return switch (channel) {
      ChannelMode.lan =>
        _isEn ? 'LAN direct' : fallback.AppStrings.badgeLanDirect,
      ChannelMode.relay =>
        _isEn ? 'Relayed' : fallback.AppStrings.badgeRelayForward,
      ChannelMode.unknown =>
        _isEn ? 'Connected' : fallback.AppStrings.badgeConnected,
    };
  }

  // ---- 通道 / 错误前缀 ----

  String get channelLan => _isEn ? 'LAN' : fallback.AppStrings.channelLan;
  String get channelRelay => _isEn ? 'Relay' : fallback.AppStrings.channelRelay;
  String get errorPrefix => _isEn ? 'Error: ' : fallback.AppStrings.errorPrefix;

  // ---- 通用按钮 ----

  String get cancel => _isEn ? 'Cancel' : fallback.AppStrings.cancel;
  String get accept => _isEn ? 'Accept' : fallback.AppStrings.accept;
  String get decline => _isEn ? 'Decline' : fallback.AppStrings.decline;
  String get confirmAuthorize =>
      _isEn ? 'Confirm authorize' : fallback.AppStrings.confirmAuthorize;

  /// 授予「{level}」？
  String confirmTitle(String level) =>
      _isEn ? 'Grant "$level"?' : fallback.AppStrings.confirmTitle(level);

  String get grantedSuffix =>
      _isEn ? ' · granted' : fallback.AppStrings.grantedSuffix;

  // ---- 权限风险提示 ----

  String get riskBasic =>
      _isEn ? 'Grants no control capability.' : fallback.AppStrings.riskBasic;
  String get riskStandard => _isEn
      ? 'No camera, peripheral, lock/logoff, input or process control.'
      : fallback.AppStrings.riskStandard;
  String get riskFull => _isEn
      ? 'Grants power, session, input, process, peripheral, camera, clipboard and notification access; remote shutdown stays prohibited.'
      : fallback.AppStrings.riskFull;

  // ---- 外设会话状态 ----

  /// 视频会话已就绪但还没收到第一帧时的占位文案。
  String get awaitingFirstFrame => _isEn
      ? 'Connected, waiting for first frame…'
      : fallback.AppStrings.awaitingFirstFrame;

  /// 音频会话已就绪但还没收到第一帧时的占位文案。
  String get retryNow => _isEn ? 'Retry now' : fallback.AppStrings.retryNow;

  String get awaitingFirstAudio => _isEn
      ? 'Connected, waiting for first audio…'
      : fallback.AppStrings.awaitingFirstAudio;

  /// 链路通但一段时间没数据时的提醒（秒数由仓库的健康判定给出）。
  String streamSilentHint(int seconds) => _isEn
      ? 'No data for ${seconds}s: the link is up, the problem is on the peer capture side (permission / muted / taken by another app)'
      : fallback.AppStrings.streamSilentHint(seconds);

  /// 预览可触摸控制时的一行提示。
  String get previewTouchHint => _isEn
      ? 'Tap or drag the preview to drive the remote pointer'
      : fallback.AppStrings.previewTouchHint;

  String get statusNegotiating =>
      _isEn ? 'Negotiating…' : fallback.AppStrings.statusNegotiating;
  String get statusOnline =>
      _isEn ? 'Online' : fallback.AppStrings.statusOnline;
  String get statusHealthy =>
      _isEn ? 'Link healthy' : fallback.AppStrings.statusHealthy;
  String get statusReconnecting =>
      _isEn ? 'Reconnecting…' : fallback.AppStrings.statusReconnecting;
  String get statusStopped =>
      _isEn ? 'Stopped' : fallback.AppStrings.statusStopped;
  String get statusError =>
      _isEn ? 'Session error' : fallback.AppStrings.statusError;
  String get statusAvailable =>
      _isEn ? 'Available' : fallback.AppStrings.statusAvailable;
  String get statusUnsupported =>
      _isEn ? 'Not supported' : fallback.AppStrings.statusUnsupported;
  String get statusFallback =>
      _isEn ? 'Fallback' : fallback.AppStrings.statusFallback;

  /// 视频编码标签（技术名词，两种语言都保留原写法）。
  String videoEncodingLabel(VideoEncoding encoding) => switch (encoding) {
        VideoEncoding.h264 => 'H.264',
        VideoEncoding.h265 => 'H.265',
        VideoEncoding.rawYuv => _isEn ? 'Raw YUV' : '未压缩 YUV',
        VideoEncoding.mjpeg => _isEn ? 'Per-frame JPEG' : '逐帧 JPEG',
      };

  /// 音频编码标签。
  String audioEncodingLabel(AudioEncoding encoding) => switch (encoding) {
        AudioEncoding.pcm16 => _isEn ? 'PCM16 raw' : 'PCM16 裸流',
        AudioEncoding.opus => 'Opus',
        AudioEncoding.aac => 'AAC',
        AudioEncoding.imaAdpcm => 'IMA-ADPCM 4:1',
      };

  /// 入站会话等待本地决策副标题。
  String get pendingSubtitle => _isEn
      ? 'Peer request pending decision'
      : fallback.AppStrings.pendingSubtitle;

  /// 抖动摘要：抖动 {ms} ms。
  String jitterLabel(String ms) =>
      _isEn ? 'Jitter $ms ms' : fallback.AppStrings.jitterLabel(ms);

  /// 丢包摘要：丢包 {pct}%。
  String packetLossLabel(String pct) =>
      _isEn ? 'Packet loss $pct%' : fallback.AppStrings.packetLossLabel(pct);

  // ---- 显示器 ----

  String get unknownResolution =>
      _isEn ? 'Unknown resolution' : fallback.AppStrings.unknownResolution;
  String get unnamedDisplay =>
      _isEn ? 'Display' : fallback.AppStrings.unnamedDisplay;
  String get primaryTag => _isEn ? 'Primary' : fallback.AppStrings.primaryTag;

  /// 亮度：{pct}% 亮度。
  String brightnessLabel(String pct) =>
      _isEn ? '$pct% brightness' : fallback.AppStrings.brightnessLabel(pct);

  // ---- 趋势曲线 ----

  String get insufficientData =>
      _isEn ? 'Not enough data' : fallback.AppStrings.insufficientData;

  // ---- 媒体控制条 ----

  String get mediaTitleEmpty =>
      _isEn ? 'Nothing playing' : fallback.AppStrings.mediaTitleEmpty;
  String get mediaArtistEmpty => _isEn
      ? 'Media session not connected'
      : fallback.AppStrings.mediaArtistEmpty;
  String get mediaPrev => _isEn ? 'Previous' : fallback.AppStrings.mediaPrev;
  String get mediaPlay => _isEn ? 'Play' : fallback.AppStrings.mediaPlay;
  String get mediaPause => _isEn ? 'Pause' : fallback.AppStrings.mediaPause;
  String get mediaNext => _isEn ? 'Next' : fallback.AppStrings.mediaNext;
  String get mediaMute => _isEn ? 'Mute' : fallback.AppStrings.mediaMute;
  String get mediaUnmute => _isEn ? 'Unmute' : fallback.AppStrings.mediaUnmute;
  String get mediaStop => _isEn ? 'Stop media' : fallback.AppStrings.mediaStop;

  // ---- 系统控制 ----

  String get sysVolume => _isEn ? 'Volume' : fallback.AppStrings.sysVolume;
  String get sysBrightness =>
      _isEn ? 'Brightness' : fallback.AppStrings.sysBrightness;
  String get sysFlashlight =>
      _isEn ? 'Flashlight' : fallback.AppStrings.sysFlashlight;
  String get sysRing => _isEn ? 'Ring phone' : fallback.AppStrings.sysRing;
  String get sysVolumeNote => _isEn
      ? 'Target value sent; current peer value not synced'
      : fallback.AppStrings.sysVolumeNote;
  String get sysDisplayOff =>
      _isEn ? 'Screen off' : fallback.AppStrings.sysDisplayOff;
  String get sysDisplayOn =>
      _isEn ? 'Screen on' : fallback.AppStrings.sysDisplayOn;
  String get sysDisplayPowerNote => _isEn
      ? 'Turns the monitor off only; the system keeps running'
      : fallback.AppStrings.sysDisplayPowerNote;

  // ---- 文件 / 剪贴板 ----

  String get dirLabel => _isEn ? 'Folder' : fallback.AppStrings.dirLabel;
  String get clipboardImage =>
      _isEn ? '(image)' : fallback.AppStrings.clipboardImage;
  String get kindOther => _isEn ? 'Other' : fallback.AppStrings.kindOther;

  // ---- 预设快捷键 ----

  String get presetLock => _isEn ? 'Lock' : fallback.AppStrings.presetLock;
  String get presetShowDesktop =>
      _isEn ? 'Show desktop' : fallback.AppStrings.presetShowDesktop;
  String get presetSwitchWindow =>
      _isEn ? 'Switch window' : fallback.AppStrings.presetSwitchWindow;
  String get presetCopy => _isEn ? 'Copy' : fallback.AppStrings.presetCopy;
  String get presetPaste => _isEn ? 'Paste' : fallback.AppStrings.presetPaste;
  String get presetTaskManager =>
      _isEn ? 'Task manager' : fallback.AppStrings.presetTaskManager;
}

/// 组件经 `UiLocalizations.of(context).strings.<label>` 取值；delegate 负责
/// 在语言变化时重新加载本对象。
class UiLocalizations {
  final Locale locale;
  final UiStringsDictionary strings;

  UiLocalizations(this.locale)
      : strings = UiStringsDictionary(UiLocaleX.resolve(locale));

  /// 从组件树解析当前 [UiLocalizations]；缺失时返回 null，由组件回落中文兜底。
  static UiLocalizations? maybeOf(BuildContext context) =>
      Localizations.of<UiLocalizations>(context, UiLocalizations);

  /// 从组件树解析当前 [UiLocalizations]；缺失时抛异常。
  static UiLocalizations of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('未在组件树中挂载 UiLocalizationsDelegate'));
}

/// 自实现的多语言 delegate，不依赖 `flutter_localizations` 包。
class UiLocalizationsDelegate extends LocalizationsDelegate<UiLocalizations> {
  const UiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture<UiLocalizations>(UiLocalizations(locale));

  @override
  bool shouldReload(UiLocalizationsDelegate old) => false;
}
