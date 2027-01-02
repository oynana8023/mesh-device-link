import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' show UiLocalizationsDelegate;

import 'app_strings.dart';

/// 应用支持的语言（F-03.4）。
///
/// 当前仅落地中文（zh）与英文（en）两个条目；英文为最小可切换集合，
/// 其余文案仍回落中文，待逐屏迁移时补齐，不在此以占位符冒充完整翻译。
enum AppLocale {
  zh,
  en,
}

extension AppLocaleX on AppLocale {
  /// 对应的 Flutter [Locale]。
  Locale get locale => Locale(name);

  /// 从系统/设置传入的 [Locale] 解析为受支持的条目；未识别一律回落中文。
  static AppLocale resolve(Locale? locale) {
    if (locale?.languageCode == 'en') return AppLocale.en;
    return AppLocale.zh;
  }

  /// 从持久化的语言串解析为受支持条目；空串 / null / 未知值返回 null，
  /// 表示跟随系统，不强行固定语言。
  static AppLocale? fromStorage(String? raw) {
    switch (raw) {
      case 'zh':
        return AppLocale.zh;
      case 'en':
        return AppLocale.en;
      default:
        return null;
    }
  }
}

/// 由持久化语言串解析出固定 [Locale]；跟随系统时返回 null，交由
/// `MaterialApp` 按系统语言与 supportedLocales 解析。
Locale? localeFromStorage(String? raw) => AppLocaleX.fromStorage(raw)?.locale;

/// 按当前语言提供视图文案的字典。
///
/// 中文不另存一份，直接委托现有静态 [AppStrings]；英文只覆盖确定可译的
/// 短词，未覆盖项回落中文，避免翻译不确定或占位填充。
class AppStringsDictionary {
  final AppLocale locale;

  const AppStringsDictionary(this.locale);

  bool get _isEn => locale == AppLocale.en;

  // ---- 底部导航 ----

  String get navOverview => _isEn ? 'Overview' : AppStrings.navOverview;
  String get navDevices => _isEn ? 'Devices' : AppStrings.navDevices;
  String get navFiles => _isEn ? 'Files' : AppStrings.navFiles;
  String get navAlerts => _isEn ? 'Alerts' : AppStrings.navAlerts;
  String get navSettings => _isEn ? 'Settings' : AppStrings.navSettings;

  // ---- 通用按钮 ----

  String get cancel => _isEn ? 'Cancel' : AppStrings.cancel;

  String get save => _isEn ? 'Save' : '保存';
  String audioLatencyLabel(int ms) =>
      _isEn ? 'Link delay ~$ms ms' : AppStrings.audioLatencyLabel(ms);

  String peripheralRecoveryGaveUp(int n) => _isEn
      ? 'Gave up after $n retries: the peer capture never came back'
      : AppStrings.peripheralRecoveryGaveUp(n);

  String peripheralRecoveryRetrying(int n, int waitSec) => _isEn
      ? 'Retry #$n failed, next attempt in about $waitSec s'
      : AppStrings.peripheralRecoveryRetrying(n, waitSec);

  String get cameraDeviceTitle =>
      _isEn ? 'Camera' : AppStrings.cameraDeviceTitle;
  String get cameraControlUnavailable => _isEn
      ? 'This platform cannot control exposure / focus manually'
      : AppStrings.cameraControlUnavailable;
  String get cameraControlApplied =>
      _isEn ? 'Exposure / focus updated' : AppStrings.cameraControlApplied;
  String get cameraExposureAuto =>
      _isEn ? 'Auto exposure' : AppStrings.cameraExposureAuto;
  String get cameraExposureManual =>
      _isEn ? 'Manual exposure' : AppStrings.cameraExposureManual;
  String get cameraFocusAuto =>
      _isEn ? 'Auto focus' : AppStrings.cameraFocusAuto;
  String get cameraFocusManual =>
      _isEn ? 'Manual focus' : AppStrings.cameraFocusManual;
  String cameraExposureMsLabel(int ms) =>
      _isEn ? 'Exposure $ms ms' : AppStrings.cameraExposureMsLabel(ms);
  String cameraFocusDipLabel(String dip) =>
      _isEn ? 'Focus $dip dip' : AppStrings.cameraFocusDipLabel(dip);
  String get cameraDeviceChoose =>
      _isEn ? 'Choose camera' : AppStrings.cameraDeviceChoose;

  String get e2eeTitle =>
      _isEn ? 'End-to-end encryption' : AppStrings.e2eeTitle;
  String get e2eeSub => _isEn
      ? 'Control signalling derives a session key via P-256; identical fingerprints on both sides prove no one swapped keys.'
      : AppStrings.e2eeSub;
  String get e2eeStateIdle =>
      _isEn ? 'Not negotiated' : AppStrings.e2eeStateIdle;
  String get e2eeStatePending =>
      _isEn ? 'Negotiating' : AppStrings.e2eeStatePending;
  String get e2eeStateEstablished => _isEn
      ? 'Established, awaiting peer confirm'
      : AppStrings.e2eeStateEstablished;
  String get e2eeStateEstablishedConfirmed => _isEn
      ? 'Established, verified both ways'
      : AppStrings.e2eeStateEstablishedConfirmed;
  String get e2eeStateFailed =>
      _isEn ? 'Negotiation failed' : AppStrings.e2eeStateFailed;
  String e2eeFingerprintValue(String fingerprint) => _isEn
      ? 'Fingerprint $fingerprint'
      : AppStrings.e2eeFingerprintValue(fingerprint);
  String get e2eeFingerprintHint => _isEn
      ? 'Both sides must show the exact same fingerprint. If they differ, someone is in the middle; do not send sensitive commands.'
      : AppStrings.e2eeFingerprintHint;
  String get e2eeStart => _isEn ? 'Negotiate' : AppStrings.e2eeStart;
  String get e2eeRestart => _isEn ? 'Renegotiate' : AppStrings.e2eeRestart;
  String get e2eeNoPeer => _isEn
      ? 'No online peer yet. Pair first and bring the peer online.'
      : AppStrings.e2eeNoPeer;
  String e2eePeerHint(String peer) =>
      _isEn ? 'Peer: $peer' : AppStrings.e2eePeerHint(peer);
  String get cameraDeviceUnavailable => _isEn
      ? 'This platform cannot list cameras'
      : AppStrings.cameraDeviceUnavailable;
  String get cameraDeviceEmpty =>
      _isEn ? 'No camera found' : AppStrings.cameraDeviceEmpty;
  String get cameraDeviceFollowDefault => _isEn
      ? 'Default (front/back by preference)'
      : AppStrings.cameraDeviceFollowDefault;
  String get cameraDeviceFollowDefaultHint => _isEn
      ? 'Do not pin a specific camera; pick one by facing'
      : AppStrings.cameraDeviceFollowDefaultHint;
  String cameraDeviceSelected(String name) =>
      _isEn ? 'Camera selected: $name' : AppStrings.cameraDeviceSelected(name);

  String get settingEchoCancellation => _isEn ? 'Echo cancellation' : '回声消除';
  String get settingEchoCancellationHint => _isEn
      ? 'Removes the peer audio that leaks back into the mic. Turn it off only if you want to hear your own echo when both sides speak at once.'
      : AppStrings.settingEchoCancellationHint;

  /// 音频会话已连上但还没有首帧时的占位文案。
  String get awaitingFirstAudio =>
      _isEn ? 'Connected, waiting for first audio…' : '已连上，等待首帧音频…';

  /// 链路通但一段时间没数据时的提醒。
  String streamSilentHint(int seconds) => _isEn
      ? 'No data for ${seconds}s: link is up, the peer capture side is not sending (permission / muted / occupied)'
      : '已 $seconds 秒没收到数据：链路是通的，问题在对端采集（权限 / 被系统静音 / 被别的应用占用）';

  String audioLatencyWithDropsLabel(int ms, int drops) => _isEn
      ? 'Link delay ~$ms ms · $drops late frames dropped'
      : AppStrings.audioLatencyWithDropsLabel(ms, drops);

  String get reject => _isEn ? 'Decline' : AppStrings.reject;
  String get accept => _isEn ? 'Accept' : AppStrings.accept;
  String get retry => _isEn ? 'Retry' : AppStrings.retry;

  // ---- 连接态 ----

  String get deviceConnected =>
      _isEn ? 'Connected' : AppStrings.deviceConnected;
  String get deviceDisconnected =>
      _isEn ? 'Not connected' : AppStrings.deviceDisconnected;

  // ---- 设置分组 ----

  String get sectionGeneral => _isEn ? 'General' : AppStrings.sectionGeneral;

  String get sectionGestureControl =>
      _isEn ? 'Gesture control' : AppStrings.sectionGestureControl;

  String get settingGestureControl => _isEn
      ? 'Let paired computers drive this screen'
      : AppStrings.settingGestureControl;

  String get settingGestureControlSub => _isEn
      ? 'After enabling the DeviceMesh gesture control in system Accessibility, a paired computer can tap, drag and scroll on this phone screen while mirroring. The service only injects gestures and never reads screen content.'
      : AppStrings.settingGestureControlSub;

  String get settingOpenAccessibility => _isEn
      ? 'Open accessibility settings'
      : AppStrings.settingOpenAccessibility;
  String get sectionMaintain =>
      _isEn ? 'Maintenance' : AppStrings.sectionMaintain;
  String get sectionLanguage => _isEn ? 'Language' : AppStrings.sectionLanguage;
  String get langSystem => _isEn ? 'System' : AppStrings.langSystem;
  String get langZh => AppStrings.langZh;
  String get langEn => AppStrings.langEn;
  String get sectionAudit => _isEn ? 'Activity log' : AppStrings.sectionAudit;

  // ---- 硬件信息 ----

  String get sectionHardware => _isEn ? 'Hardware' : AppStrings.sectionHardware;
  String get hwProcessor => _isEn ? 'Processor' : AppStrings.hwProcessor;
  String get hwBoard => _isEn ? 'Motherboard' : AppStrings.hwBoard;
  String get hwMemory => _isEn ? 'Memory' : AppStrings.hwMemory;
  String get hwGpu => _isEn ? 'Graphics' : AppStrings.hwGpu;
  String get hwDisk => _isEn ? 'Disk' : AppStrings.hwDisk;
  String get hwNetwork => _isEn ? 'Network' : AppStrings.hwNetwork;
  String get hwAudio => _isEn ? 'Audio' : AppStrings.hwAudio;
  String get hwMonitor => _isEn ? 'Display' : AppStrings.hwMonitor;
  String get hwSystem => _isEn ? 'System' : AppStrings.hwSystem;
  String get hwFieldModel => _isEn ? 'Model' : AppStrings.hwFieldModel;
  String get hwFieldCores =>
      _isEn ? 'Cores / Threads' : AppStrings.hwFieldCores;
  String get hwFieldClock => _isEn ? 'Clock' : AppStrings.hwFieldClock;
  String get hwFieldCapacity => _isEn ? 'Capacity' : AppStrings.hwFieldCapacity;
  String get hwFieldFreq => _isEn ? 'Speed' : AppStrings.hwFieldFreq;
  String get hwFieldVram => _isEn ? 'VRAM' : AppStrings.hwFieldVram;
  String get hwFieldDriver => _isEn ? 'Driver' : AppStrings.hwFieldDriver;
  String get hwFieldVendor => _isEn ? 'Vendor' : AppStrings.hwFieldVendor;
  String get hwFieldMac => _isEn ? 'MAC' : AppStrings.hwFieldMac;
  String get hwFieldSpeed => _isEn ? 'Link Speed' : AppStrings.hwFieldSpeed;
  String get netOnline => _isEn ? 'Connected' : AppStrings.netOnline;
  String get netOffline => _isEn ? 'Disconnected' : AppStrings.netOffline;
  String get hwFieldArch => _isEn ? 'Architecture' : AppStrings.hwFieldArch;
  String get hwFieldBios => _isEn ? 'BIOS' : AppStrings.hwFieldBios;
  String get hwFieldVersion => _isEn ? 'Version' : AppStrings.hwFieldVersion;
  String get hwFieldSlot => _isEn ? 'Slot' : AppStrings.hwFieldSlot;
  String get hwFieldHealth => _isEn ? 'Health' : AppStrings.hwFieldHealth;
  String get hwFieldKernel => _isEn ? 'Kernel' : AppStrings.hwFieldKernel;
  String get hwFieldResolution =>
      _isEn ? 'Resolution' : AppStrings.hwFieldResolution;
  String get hwKindWifi => _isEn ? 'Wi-Fi' : AppStrings.hwKindWifi;
  String get hwKindEthernet => _isEn ? 'Ethernet' : AppStrings.hwKindEthernet;
  String get hwEmpty =>
      _isEn ? 'Hardware info unavailable' : AppStrings.hwEmpty;
  String get primaryTag => _isEn ? 'Primary' : AppStrings.primaryTag;

  // ---- 设置开关 ----

  String get settingAutoStart =>
      _isEn ? 'Auto-start on boot' : AppStrings.settingAutoStart;
  String get settingAutoStartSub => _isEn
      ? 'Launch on boot; subject to system background policy'
      : AppStrings.settingAutoStartSub;
  String get settingTelemetryShare =>
      _isEn ? 'Telemetry sharing' : AppStrings.settingTelemetryShare;
  String get settingDiscoverable =>
      _isEn ? 'Discoverable on LAN' : AppStrings.settingDiscoverable;
  String get settingClipboardSync =>
      _isEn ? 'Clipboard sync' : AppStrings.settingClipboardSync;
  String get settingBackgroundKeepAlive => _isEn
      ? 'Keep connection in background'
      : AppStrings.settingBackgroundKeepAlive;
  String get batteryExemptTitle => _isEn
      ? 'Exempt from battery optimization'
      : AppStrings.batteryExemptTitle;
  String get batteryExemptOk =>
      _isEn ? 'Already allowed' : AppStrings.batteryExemptOk;
  String get batteryExemptMissing => _isEn
      ? 'Not allowed: may be cut off when locked'
      : AppStrings.batteryExemptMissing;
  String get batteryExemptUnsupported =>
      _isEn ? 'Not supported here' : AppStrings.batteryExemptUnsupported;
  String get batteryExemptAction =>
      _isEn ? 'Allow' : AppStrings.batteryExemptAction;
  String get batteryExemptGuide => _isEn
      ? 'On MIUI / EMUI / ColorOS / OriginOS you also need to allow auto-start '
          'and background running in system settings.'
      : AppStrings.batteryExemptGuide;
  String get settingNotifySync =>
      _isEn ? 'Notification relay' : AppStrings.settingNotifySync;

  String get settingCloseToTray =>
      _isEn ? 'Minimize to tray on close' : AppStrings.settingCloseToTray;

  String get settingCloseToTrayHint => _isEn
      ? 'Closing the window only hides it: sessions, transfers and screen '
          'sharing keep running. Right-click the tray icon and pick '
          '"Quit DeviceMesh" to actually exit.'
      : AppStrings.settingCloseToTrayHint;

  String get settingCommandWhitelist =>
      _isEn ? 'Command allowlist' : AppStrings.settingCommandWhitelist;

  String get settingCommandWhitelistHint => _isEn
      ? 'Only programs registered here can be started by the peer, and only by '
          'ID. The path and arguments stay on this machine. .exe only; scripts '
          'and interpreters are refused.'
      : AppStrings.settingCommandWhitelistHint;

  String get commandWhitelistEmpty =>
      _isEn ? 'No program registered yet' : AppStrings.commandWhitelistEmpty;

  String get commandWhitelistAdd =>
      _isEn ? 'Register program' : AppStrings.commandWhitelistAdd;

  String get commandWhitelistEdit =>
      _isEn ? 'Edit' : AppStrings.commandWhitelistEdit;

  String get commandWhitelistRemove =>
      _isEn ? 'Remove' : AppStrings.commandWhitelistRemove;

  String get commandWhitelistIdLabel => _isEn
      ? 'ID (the peer uses this to call it)'
      : AppStrings.commandWhitelistIdLabel;

  String get commandWhitelistPathLabel =>
      _isEn ? 'Full path (.exe)' : AppStrings.commandWhitelistPathLabel;

  String get commandWhitelistArgsLabel => _isEn
      ? 'Arguments (optional, space separated)'
      : AppStrings.commandWhitelistArgsLabel;

  String get commandWhitelistIdHint => _isEn
      ? 'No spaces or control characters; up to 32 chars'
      : AppStrings.commandWhitelistIdHint;

  String get quickTargetCommandHint => _isEn
      ? 'Only programs registered on this machine; the peer never sees the path.'
      : AppStrings.quickTargetCommandHint;

  String get quickActionCommandMissing => _isEn
      ? 'The allowlist entry this action points to no longer exists on this '
          'machine. Register an entry with the same ID in settings, or delete '
          'and recreate the action.'
      : AppStrings.quickActionCommandMissing;

  String get quickTargetCommandEmpty => _isEn
      ? 'The command allowlist is empty. Register a program in settings first.'
      : AppStrings.quickTargetCommandEmpty;

  String get commandWhitelistSaved =>
      _isEn ? 'Saved' : AppStrings.commandWhitelistSaved;

  String get commandWhitelistInvalidId => _isEn
      ? 'Invalid ID: no spaces or control characters, up to 32 chars'
      : AppStrings.commandWhitelistInvalidId;

  String get commandWhitelistInvalidPath => _isEn
      ? 'Path must be a full path ending with .exe'
      : AppStrings.commandWhitelistInvalidPath;

  String get commandWhitelistRemoved =>
      _isEn ? 'Entry removed' : AppStrings.commandWhitelistRemoved;

  // ---- 卸载 ----

  String get uninstallTitle =>
      _isEn ? 'Uninstall app' : AppStrings.uninstallTitle;
  String get uninstallSubtitleUnavailable =>
      _isEn ? 'Currently unavailable' : AppStrings.uninstallSubtitleUnavailable;
  String get uninstallSubtitleDesc => _isEn
      ? 'Remove app, config and pairing records'
      : AppStrings.uninstallSubtitleDesc;
  String get uninstallButton =>
      _isEn ? 'Uninstall' : AppStrings.uninstallButton;
  String get uninstallConfirmTitle =>
      _isEn ? 'Uninstall DeviceMesh?' : AppStrings.uninstallConfirmTitle;
  String get uninstallConfirmDesc => _isEn
      ? 'This removes the app, local config and saved pairing records, then opens the system uninstall flow.'
      : AppStrings.uninstallConfirmDesc;
  String get uninstallUnavailable =>
      _isEn ? 'Uninstall unavailable' : AppStrings.uninstallUnavailable;
  String get uninstallConfirmButton =>
      _isEn ? 'Confirm uninstall' : AppStrings.uninstallConfirmButton;

  // ---- 诊断日志导出 ----

  String get diagExportTitle =>
      _isEn ? 'Export diagnostic log' : AppStrings.diagExportTitle;
  String get diagExportSubtitle => _isEn
      ? 'Collects local status, peer sessions and error records; copy and send back for troubleshooting'
      : AppStrings.diagExportSubtitle;
  String get diagExportButton => _isEn ? 'Export' : AppStrings.diagExportButton;
  String get diagExportDialogTitle =>
      _isEn ? 'Diagnostic log' : AppStrings.diagExportDialogTitle;
  String get diagExportCopy => _isEn ? 'Copy' : AppStrings.diagExportCopy;
  String get diagExportCopied =>
      _isEn ? 'Diagnostic log copied' : AppStrings.diagExportCopied;
  String get diagExportSaved =>
      _isEn ? 'Saved to this device' : AppStrings.diagExportSaved;
  String get diagExportSaveFallback => _isEn
      ? 'Native saving is unavailable; copy the text below by long-pressing'
      : AppStrings.diagExportSaveFallback;

  // ---- 审计回落 / 空态 ----

  String get unknownDevice =>
      _isEn ? 'Unknown device' : AppStrings.unknownDevice;
  String get selfLabel => _isEn ? 'This device' : AppStrings.selfLabel;
  String get emptyAudit =>
      _isEn ? 'No cross-device actions recorded' : AppStrings.emptyAudit;

  // ---- 告警 / 通知 ----

  String get emptyRemind => _isEn ? 'No reminders' : AppStrings.emptyRemind;
  String get sectionNotify =>
      _isEn ? 'Device notifications' : AppStrings.sectionNotify;
  String get sectionAlert => _isEn ? 'Alerts' : AppStrings.sectionAlert;
  String get emptyAlerts => _isEn ? 'No alert events' : AppStrings.emptyAlerts;

  // ---- 文件 / 传输 / 剪贴板 ----

  String get sectionDir =>
      _isEn ? 'Shared directory (read-only)' : AppStrings.sectionDir;
  String get emptyDir => _isEn ? 'No directory content' : AppStrings.emptyDir;
  String get sectionTransfer =>
      _isEn ? 'Transfers' : AppStrings.sectionTransfer;
  String get emptyTransfer =>
      _isEn ? 'No file transfers' : AppStrings.emptyTransfer;
  String get transferSendFile =>
      _isEn ? 'Send a local file' : AppStrings.transferSendFile;
  String get transferPathHint => _isEn
      ? 'Full path of a file on this device'
      : AppStrings.transferPathHint;
  String get transferSendAction =>
      _isEn ? 'Start sending' : AppStrings.transferSendAction;
  String get transferNeedPeer => _isEn
      ? 'Pick an online device on the Devices page first'
      : AppStrings.transferNeedPeer;
  String get transferSourceMissing =>
      _isEn ? 'No file to send at this path' : AppStrings.transferSourceMissing;
  String get transferStarted =>
      _isEn ? 'Sending started' : AppStrings.transferStarted;
  String get settingTransferInbox =>
      _isEn ? 'Save incoming files to' : '接收文件保存到';
  String get settingTransferInboxDefault => _isEn
      ? 'Default inbox under the system temp directory'
      : '默认收件箱（系统临时目录下）';
  String get settingTransferInboxChoose => _isEn ? 'Choose folder' : '选择目录';
  String get settingTransferInboxReset => _isEn ? 'Reset' : '恢复默认';
  String get transferExportSaf => _isEn ? 'Save to folder' : '存到文件夹';
  String get transferExportSafDone =>
      _isEn ? 'Saved to the chosen folder' : '已存到所选文件夹';
  String get transferExportSafFailed => _isEn
      ? 'Export failed — check the folder permission in Settings'
      : '导出失败——请到设置里检查文件夹授权';
  // ---- 投屏采集目标 ----

  String get captureTargetTitle =>
      _isEn ? 'Screen feed' : AppStrings.captureTargetTitle;
  String get captureTargetAuto =>
      _isEn ? 'Auto (primary)' : AppStrings.captureTargetAuto;
  String get captureTargetPrimary =>
      _isEn ? 'primary' : AppStrings.captureTargetPrimary;
  String get captureCursorLabel =>
      _isEn ? 'Include pointer' : AppStrings.captureCursorLabel;
  String captureTargetMonitor(int index) => _isEn
      ? 'Screen feed now captures #${index + 1}'
      : AppStrings.captureTargetMonitor(index);
  String get captureTargetAutoResumed => _isEn
      ? 'Screen feed is back to automatic pick'
      : AppStrings.captureTargetAutoResumed;
  String get captureCursorOn =>
      _isEn ? 'Pointer is now drawn into the feed' : AppStrings.captureCursorOn;
  String get captureCursorOff =>
      _isEn ? 'Pointer is no longer drawn' : AppStrings.captureCursorOff;
  String get cameraFacingTitle =>
      _isEn ? 'Camera' : AppStrings.cameraFacingTitle;
  String get cameraFacingFrontLabel =>
      _isEn ? 'Front' : AppStrings.cameraFacingFrontLabel;
  String get cameraFacingBackLabel =>
      _isEn ? 'Back' : AppStrings.cameraFacingBackLabel;
  String get captureFacingFront =>
      _isEn ? 'Camera switched to front' : AppStrings.captureFacingFront;
  String get captureFacingBack =>
      _isEn ? 'Camera switched to back' : AppStrings.captureFacingBack;
  String get settingNotifyAccessTitle =>
      _isEn ? 'Notification access' : AppStrings.settingNotifyAccessTitle;
  String get settingNotifyAccessChecking => _isEn
      ? 'Checking system permission…'
      : AppStrings.settingNotifyAccessChecking;
  String get settingNotifyAccessGranted => _isEn
      ? 'Granted — the peer can read this device\'s notifications'
      : AppStrings.settingNotifyAccessGranted;
  String get settingNotifyAccessMissing => _isEn
      ? 'Not granted — without it the switch above syncs nothing'
      : AppStrings.settingNotifyAccessMissing;
  String get settingNotifyAccessOpen =>
      _isEn ? 'Open system settings' : AppStrings.settingNotifyAccessOpen;

  // ---- Wake-on-LAN ----
  String get deviceWakeAction => _isEn ? 'Wake' : '唤醒';
  String deviceWakeMac(String mac) => _isEn ? 'NIC $mac' : '网卡 $mac';
  String deviceWakeSent(int times) => _isEn
      ? 'Magic packet sent $times times — give it a few seconds'
      : '已发送 $times 次魔术包，等几秒就能开机';
  String deviceWakeFailed(String reason) =>
      _isEn ? 'Wake failed: $reason' : '唤醒失败：$reason';
  String deviceWakeVia(String node) => _isEn ? 'Wake via $node' : '通过 $node 唤醒';
  String deviceWakeViaSent(String node, int times) => _isEn
      ? '$node sent $times magic packets for us'
      : '已请 $node 代发 $times 次魔术包';
  String get deviceWakeNoMac => _isEn
      ? 'no MAC yet — wait for one hardware report from that device'
      : '还没有对端网卡 MAC，等它上报一次硬件快照';

  // ---- 软件更新（自动更新）----
  String get settingUpdateTitle => _isEn ? 'Software update' : '软件更新';
  String get settingUpdateSub => _isEn
      ? 'Checks GitHub releases; the package is verified with SHA-256 before it is handed to the system installer.'
      : '从 GitHub 发布页检查新版本，下载后先验 SHA-256 再交给系统安装器。';
  String get settingUpdateCheck => _isEn ? 'Check for updates' : '检查更新';
  String get settingUpdateChecking => _isEn ? 'Checking…' : '检查中…';
  String get settingUpdateDownload => _isEn ? 'Download & verify' : '下载并校验';
  String settingUpdateDownloading(int percent) => _isEn
      ? 'Downloading $percent%'
      : percent > 0
          ? '下载中 $percent%'
          : '下载中…';
  String get settingUpdateInstall => _isEn ? 'Install' : '安装';
  String get settingUpdateInstalling => _isEn ? 'Launching…' : '正在拉起…';
  String settingUpdateFound(String version) =>
      _isEn ? 'New version $version available' : '发现新版本 $version';
  String settingUpdateLatest(String version) =>
      _isEn ? 'Up to date ($version)' : '已是最新（$version）';
  String settingUpdateFailed(String error) =>
      _isEn ? 'Check failed: $error' : '检查失败：$error';
  String settingUpdateDownloaded(bool checksumVerified) => checksumVerified
      ? (_isEn ? 'Downloaded and verified (SHA-256)' : '已下载并校验通过（SHA-256）')
      : (_isEn
          ? 'Downloaded — this release has no checksum to compare'
          : '已下载——该版本没有提供摘要可供比对');
  String settingUpdateDownloadFailed(String error) =>
      _isEn ? 'Download failed: $error' : '下载失败：$error';
  String get settingUpdateInstallFailed => _isEn
      ? 'The installer did not start. On Android, allow "install unknown apps" for DeviceMesh first.'
      : '安装器没起来——安卓请先到系统设置里允许 DeviceMesh「安装未知应用」。';

  String get settingSafInbox =>
      _isEn ? 'Android save location (system folder)' : '安卓保存位置（系统文件夹）';
  String get settingSafInboxNone => _isEn
      ? 'Not set — received files stay in the app inbox'
      : '未设置——收到的文件只留在应用收件箱';
  String get settingSafInboxWritable => _isEn
      ? 'Received files are copied here automatically'
      : '收到的文件会自动复制到这个文件夹';
  String get settingSafInboxRevoked =>
      _isEn ? 'Permission lost — choose the folder again' : '授权已失效，请重新选择';
  String get settingSafInboxChoose => _isEn ? 'Choose folder' : '选择文件夹';
  String get settingSafInboxClear => _isEn ? 'Revoke' : '取消授权';
  String get settingSafInboxCancelled =>
      _isEn ? 'Folder selection cancelled' : '已取消选择文件夹';
  String get settingTransferInboxUnsupported =>
      _isEn ? 'This platform cannot open a folder picker' : '当前平台打不开目录选择器';
  String get transferCancel => _isEn ? 'Cancel' : '取消';
  String get transferCancelHint => _isEn
      ? 'Upload stops at the next chunk, download stops the sender; retry resumes'
      : '上传停在分片边界、下载会叫停对端；已传字节保留，重发即续传';
  String get transferClearFinished => _isEn ? 'Clear finished' : '清理已完成';
  String transferClearedCount(int count) =>
      _isEn ? 'Cleared $count records' : '已清理 $count 条记录';
  String get transferClearedNone => _isEn ? 'Nothing to clear' : '没有可清理的记录';

  String get transferOpen => _isEn ? 'Open' : '打开';
  String get transferOpenUnsupported =>
      _isEn ? 'This platform has no app that can open it' : '这台设备上没有能打开它的应用';

  String get transferSendFolder => _isEn ? 'Send a whole folder' : '发送文件夹';
  String transferFolderEmpty(String folder) =>
      _isEn ? 'Nothing to send in $folder' : '$folder 里没有可发送的文件';
  String transferFolderStarted(int count, int skipped, bool truncated) {
    if (_isEn) {
      final base = 'Sending $count files';
      final extra = skipped > 0 ? ', $skipped skipped' : '';
      return truncated ? '$base$extra (limit reached)' : '$base$extra';
    }
    final base = '已开始发送（$count 个文件）';
    final extra = skipped > 0 ? '，$skipped 项已跳过' : '';
    return truncated ? '$base$extra（已达数量上限）' : '$base$extra';
  }

  String get transferCarrierDirect => _isEn ? 'Direct TCP' : '直连 TCP';
  String get transferCarrierSignaling => _isEn ? 'Signaling chunks' : '信令分片';
  String transferStartedCount(int count) =>
      _isEn ? 'Sending $count files' : '已开始发送（$count 个文件）';
  String transferStartedPartial(int started, int missing) => _isEn
      ? 'Sending $started files, $missing could not be read'
      : '已开始发送 $started 个，$missing 个读取失败';
  String get transferInboxHint =>
      _isEn ? 'Save to' : AppStrings.transferInboxHint;
  String get transferRetry => _isEn ? 'Retry' : AppStrings.transferRetry;
  String get sectionClipboard =>
      _isEn ? 'Clipboard' : AppStrings.sectionClipboard;
  String get emptyClipboard =>
      _isEn ? 'No clipboard content' : AppStrings.emptyClipboard;
  String get clipboardSendLocal =>
      _isEn ? 'Send local clipboard' : AppStrings.clipboardSendLocal;
  String get clipboardCopied =>
      _isEn ? 'Copied to local clipboard' : AppStrings.clipboardCopied;
  String get clipboardEmptyLocal =>
      _isEn ? 'Local clipboard is empty' : AppStrings.clipboardEmptyLocal;
  String get clipboardSent =>
      _isEn ? 'Local clipboard sent' : AppStrings.clipboardSent;

  // ---- 中继 / 信令配置 ----

  String get relayTitle =>
      _isEn ? 'Relay / signaling service' : AppStrings.relayTitle;
  String get relayHint =>
      _isEn ? 'Leave blank to use LAN discovery only' : AppStrings.relayHint;
  String get relayUrlHint => AppStrings.relayUrlHint;
  String get relayTokenLabel =>
      _isEn ? 'Relay auth token (optional)' : AppStrings.relayTokenLabel;
  String get relayTokenHint => _isEn
      ? 'Fill in when the server requires a key'
      : AppStrings.relayTokenHint;

  // ---- 触摸板 ----

  String get touchpadMode => _isEn ? 'Touchpad mode' : AppStrings.touchpadMode;
  String get touchpadAreaHint => _isEn
      ? 'Swipe to control pointer · tap left button\nRight tap · scroll wheel'
      : AppStrings.touchpadAreaHint;
  String get portraitHint => _isEn
      ? 'Touchpad mode works best in landscape; controls spread out horizontally when rotated.'
      : AppStrings.portraitHint;

  // ---- 配对横幅（模板）----

  String pendingPairingBanner(int count) => _isEn
      ? '$count device(s) requesting pairing; tap to review'
      : AppStrings.pendingPairingBanner(count);

  // ---- 配对对话框 ----

  String get pairNoChannelSnack => _isEn
      ? 'No control channel: LAN discovery only. Connect relay or direct link before pairing.'
      : AppStrings.pairNoChannelSnack;
  String get manualConnectOk => _isEn
      ? 'Direct link initiated, waiting for peer…'
      : AppStrings.manualConnectOk;
  String get manualConnectError => _isEn
      ? 'Address format should be IP:port, e.g. 192.168.1.20:37022'
      : AppStrings.manualConnectError;
  String get pairDialogTitle =>
      _isEn ? 'Pair device' : AppStrings.pairDialogTitle;
  String get pairDialogPrompt => _isEn
      ? 'Select an online device to invite:'
      : AppStrings.pairDialogPrompt;
  String get pairDialogNoChannel => _isEn
      ? 'LAN discovery only; no relay or direct link connected, cannot initiate pairing yet.'
      : AppStrings.pairDialogNoChannel;
  String get pairDialogEmpty => _isEn
      ? 'No online devices yet, waiting for LAN / relay discovery…'
      : AppStrings.pairDialogEmpty;
  String get inviteAction => _isEn ? 'Invite' : AppStrings.inviteAction;
  String get unavailable => _isEn ? 'Unavailable' : AppStrings.unavailable;
  String get noLanAdapter => _isEn
      ? 'No LAN adapter detected: possibly mobile data only or not on Wi-Fi, cannot broadcast discovery. Use manual direct link below.'
      : AppStrings.noLanAdapter;
  String get manualConnectTitle => _isEn
      ? 'Manual direct link (when auto-discovery fails)'
      : AppStrings.manualConnectTitle;
  String get manualConnectHint => AppStrings.manualConnectHint;
  String get actionConnect => _isEn ? 'Connect' : AppStrings.actionConnect;
  String get actionClose => _isEn ? 'Close' : AppStrings.actionClose;

  String localAddresses(String addresses) => _isEn
      ? 'Local addresses: $addresses'
      : AppStrings.localAddresses(addresses);
  String broadcastLimited(String errors) => _isEn
      ? 'Discovery send limited: $errors; ensure both are on the same subnet, or use manual direct link below.'
      : AppStrings.broadcastLimited(errors);

  // ---- 快捷动作 ----

  String get quickActionTitle =>
      _isEn ? 'Manage quick actions' : AppStrings.quickActionTitle;
  String get quickActionEmpty => _isEn
      ? 'No custom actions yet, add one below'
      : AppStrings.quickActionEmpty;
  String get quickActionDelete =>
      _isEn ? 'Delete' : AppStrings.quickActionDelete;
  String get quickNameLabel => _isEn ? 'Name' : AppStrings.quickNameLabel;
  String get quickNameHint =>
      _isEn ? 'e.g. Open music app' : AppStrings.quickNameHint;
  String get quickKindLabel => _isEn ? 'Type' : AppStrings.quickKindLabel;
  String get quickKeyLabel => _isEn ? 'Key' : AppStrings.quickKeyLabel;
  String get quickKeyHint =>
      _isEn ? 'e.g. c, tab, d, enter' : AppStrings.quickKeyHint;
  String get quickTargetApp => _isEn ? 'App / path' : AppStrings.quickTargetApp;
  String get quickTargetUrl => _isEn ? 'URL' : AppStrings.quickTargetUrl;
  String get quickTargetCommand =>
      _isEn ? 'Allowlist entry' : AppStrings.quickTargetCommand;
  String get quickTargetShortcut =>
      _isEn ? 'Target' : AppStrings.quickTargetShortcut;
  String get actionAdd => _isEn ? 'Add' : AppStrings.actionAdd;

  // ---- 设备页 ----

  String get devicesTab => _isEn ? 'Devices' : AppStrings.devicesTab;
  String get pairTooltip =>
      _isEn ? 'Pair / add manually' : AppStrings.pairTooltip;
  String get removePeerTitle => _isEn ? 'Unpair' : AppStrings.removePeerTitle;
  String get actionRemove => _isEn ? 'Remove' : AppStrings.actionRemove;
  String get pairInviteHint => _isEn
      ? 'After pairing, telemetry access is allowed by default'
      : AppStrings.pairInviteHint;
  String get receiptSuccess =>
      _isEn ? 'Last action succeeded' : AppStrings.receiptSuccess;
  String get receiptFail => _isEn ? 'Action failed' : AppStrings.receiptFail;

  String removePeerConfirm(String name) => _isEn
      ? 'Remove device "$name"? It will need to pair again to reconnect.'
      : AppStrings.removePeerConfirm(name);
  String pairInviteTitle(String name) => _isEn
      ? '$name requests to join the mesh'
      : AppStrings.pairInviteTitle(name);

  // ---- 概览页：分区与空态 ----

  String get fallbackName => _isEn ? 'Device' : AppStrings.fallbackName;
  String runtimeMinutes(int minutes) =>
      _isEn ? '$minutes min' : AppStrings.runtimeMinutes(minutes);
  String runtimeHours(int hours, int rest) =>
      _isEn ? '$hours h $rest m' : AppStrings.runtimeHours(hours, rest);
  String get sectionTrend => _isEn ? 'Trend' : AppStrings.sectionTrend;
  String get sectionMedia => _isEn ? 'Media' : AppStrings.sectionMedia;
  String get sectionProcess => _isEn ? 'Processes' : AppStrings.sectionProcess;
  String get emptyProcess =>
      _isEn ? 'No process data yet' : AppStrings.emptyProcess;
  String get sectionBluetooth =>
      _isEn ? 'Bluetooth peripherals' : AppStrings.sectionBluetooth;
  String get emptyBluetooth =>
      _isEn ? 'No connected Bluetooth devices' : AppStrings.emptyBluetooth;
  String get sectionDisplay => _isEn ? 'Displays' : AppStrings.sectionDisplay;
  String get emptyDisplay =>
      _isEn ? 'No display info yet' : AppStrings.emptyDisplay;
  String get sectionPeripheral =>
      _isEn ? 'Peripheral reuse' : AppStrings.sectionPeripheral;
  String get emptyTrend => _isEn ? 'No trend data yet' : AppStrings.emptyTrend;

  // ---- 概览页：快捷动作与外设提示 ----

  String get sectionSystem =>
      _isEn ? 'System control' : AppStrings.sectionSystem;
  String get quickActionSection =>
      _isEn ? 'Quick actions' : AppStrings.quickActionSection;
  String get quickActionSectionTooltip =>
      _isEn ? 'Manage custom actions' : AppStrings.quickActionSectionTooltip;
  String get peripheralSelectHint =>
      _isEn ? 'Select a peer device first' : AppStrings.peripheralSelectHint;
  String get peripheralNotReady => _isEn
      ? 'This peripheral pipeline is not wired up yet'
      : AppStrings.peripheralNotReady;

  /// 视频编码标签。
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

  // ---- 概览页：链路状态 ----

  String get linkCollectingLocal =>
      _isEn ? 'Collecting local data…' : AppStrings.linkCollectingLocal;
  String get linkEstablishing =>
      _isEn ? 'Establishing link…' : AppStrings.linkEstablishing;
  String get linkOnline => _isEn ? 'Link online' : AppStrings.linkOnline;
  String get linkOffline =>
      _isEn ? 'Offline, waiting for auto-reconnect' : AppStrings.linkOffline;
  String get linkFail => _isEn ? 'Connection failed' : AppStrings.linkFail;
  String get linkIdle => _isEn ? 'Not connected' : AppStrings.linkIdle;

  // ---- 概览页：遥测空态 ----

  String get emptyTelemetry =>
      _isEn ? 'No telemetry data yet' : AppStrings.emptyTelemetry;
  String get telemetryPeerNoMetric => _isEn
      ? 'Peer has no readable metrics yet'
      : AppStrings.telemetryPeerNoMetric;
  String get telemetryNotReceived => _isEn
      ? 'Connected, no peer telemetry received yet'
      : AppStrings.telemetryNotReceived;

  // ---- 仓库层：链路断开 / 配对锁定 / 权限 ----

  String get linkDirectDropped =>
      _isEn ? 'Direct link dropped' : AppStrings.linkDirectDropped;
  String get linkListenDropped =>
      _isEn ? 'Direct listener disconnected' : AppStrings.linkListenDropped;
  String get pairingLocked => _isEn
      ? 'Pairing attempt locked, please try again later'
      : AppStrings.pairingLocked;
  String get permissionNotGranted => _isEn
      ? 'Local network / nearby devices permission not granted'
      : AppStrings.permissionNotGranted;

  // ---- 仓库层：告警阈值 ----

  String get alertCpuUsageHigh =>
      _isEn ? 'CPU usage high' : AppStrings.alertCpuUsageHigh;
  String get alertCpuTempHigh =>
      _isEn ? 'CPU temperature high' : AppStrings.alertCpuTempHigh;
  String get alertBatteryTempHigh =>
      _isEn ? 'Battery temperature high' : AppStrings.alertBatteryTempHigh;
  String get alertBatteryTempCritical => _isEn
      ? 'Battery temperature critical'
      : AppStrings.alertBatteryTempCritical;
  String get alertBatteryLow =>
      _isEn ? 'Battery low' : AppStrings.alertBatteryLow;

  // ---- 仓库层：链路诊断 ----

  String get diagPeerNotSeen => _isEn
      ? 'Device not found on LAN or relay: ensure both are on the same Wi-Fi or signed in to the same relay.'
      : AppStrings.diagPeerNotSeen;
  String get diagPeerOffline => _isEn
      ? 'Device offline, waiting for auto-reconnect; check the network and retry if it does not recover.'
      : AppStrings.diagPeerOffline;
  String get diagNoChannel => _isEn
      ? 'Discovered but no control channel yet: wait for direct/relay link, or connect manually to this address.'
      : AppStrings.diagNoChannel;
  String get diagViaRelay => _isEn
      ? 'Traffic relayed through the cloud; latency and jitter are usually higher than a LAN direct link.'
      : AppStrings.diagViaRelay;
  String get diagHealthy => _isEn
      ? 'Link healthy, control channel established.'
      : AppStrings.diagHealthy;
  String get diagCapabilityMissing => _isEn
      ? 'Peer capability announcement not received yet; controls stay disabled until it arrives or after reconnect.'
      : AppStrings.diagCapabilityMissing;
  String get diagPermissionBasic => _isEn
      ? 'Current level is basic (view only): upgrade to secondary control on the devices page to remote-control.'
      : AppStrings.diagPermissionBasic;
  String get diagPeerCatalogEmpty => _isEn
      ? 'The peer exposes no controllable commands yet (catalog empty); controls stay disabled.'
      : AppStrings.diagPeerCatalogEmpty;

  // ---- 仓库层：命令回执兜底 ----

  String get cmdChannelUnavailable => _isEn
      ? 'Command execution channel unavailable on this platform'
      : AppStrings.cmdChannelUnavailable;
  String get cmdChannelNotRegistered => _isEn
      ? 'Native command channel not registered'
      : AppStrings.cmdChannelNotRegistered;
  String get cmdExecFailed =>
      _isEn ? 'Command execution failed' : AppStrings.cmdExecFailed;
  String get cmdNativeUnimplemented => _isEn
      ? 'This command is not implemented natively'
      : AppStrings.cmdNativeUnimplemented;
  String get cmdTimeout => _isEn
      ? 'Receipt timed out (10s), peer may be unresponsive'
      : AppStrings.cmdTimeout;
  String get cmdNonInputRejected => _isEn
      ? 'Non-input commands cannot be sent via touchback'
      : AppStrings.cmdNonInputRejected;
  String get cmdDenied => _isEn
      ? 'Permission denied: control authorization not granted yet'
      : AppStrings.cmdDenied;
  String get cmdUnsupported => _isEn
      ? 'This operation is not supported on the current platform'
      : AppStrings.cmdUnsupported;
  String cmdInvalidArg(String detail) =>
      _isEn ? 'Invalid argument: $detail' : AppStrings.cmdInvalidArg(detail);
  String cmdFail(String detail) =>
      _isEn ? 'Operation failed: $detail' : AppStrings.cmdFail(detail);

  // ---- 仓库层：卸载 / 外设 ----

  String get uninstallNotSupported => _isEn
      ? 'Uninstall flow not implemented on this platform yet'
      : AppStrings.uninstallNotSupported;
  String get uninstallInvoked =>
      _isEn ? 'System uninstall flow opened' : AppStrings.uninstallInvoked;
  String get uninstallChannelUnavailable => _isEn
      ? 'Native uninstall channel unavailable'
      : AppStrings.uninstallChannelUnavailable;
  String get uninstallTriggerFailed =>
      _isEn ? 'Failed to trigger uninstall' : AppStrings.uninstallTriggerFailed;
  String get peerNotSelected =>
      _isEn ? 'No peer device selected' : AppStrings.peerNotSelected;
  String get peerUnreachableSession => _isEn
      ? 'Peer unreachable, cannot start stream'
      : AppStrings.peerUnreachableSession;
  String get peripheralStartFailed =>
      _isEn ? 'Failed to start peripheral' : AppStrings.peripheralStartFailed;

  String get inboundConsentTitle =>
      _isEn ? 'Peripheral request' : AppStrings.inboundConsentTitle;
  String get inboundConsentHint => _isEn
      ? 'After you allow it, the peer audio / video plays through this device. '
          'You can stop it from Overview anytime.'
      : AppStrings.inboundConsentHint;
  String get inboundConsentAccept =>
      _isEn ? 'Allow' : AppStrings.inboundConsentAccept;
  String get inboundConsentReject =>
      _isEn ? 'Deny' : AppStrings.inboundConsentReject;
  String get audioOutputTitle =>
      _isEn ? 'Audio output' : AppStrings.audioOutputTitle;
  String get audioOutputEmpty => _isEn
      ? 'The peer exposed no audio output endpoints'
      : AppStrings.audioOutputEmpty;
  String get audioOutputApplied =>
      _isEn ? 'Output switched' : AppStrings.audioOutputApplied;
  String get audioOutputFailed =>
      _isEn ? 'Failed to switch output' : AppStrings.audioOutputFailed;
  String get audioOutputFollowSystem =>
      _isEn ? 'Follow system default' : AppStrings.audioOutputFollowSystem;
  String get audioOutputCurrentDefault =>
      _isEn ? 'Current system default' : AppStrings.audioOutputCurrentDefault;
  String get audioOutputCancel =>
      _isEn ? 'Cancel' : AppStrings.audioOutputCancel;

  String inboundConsentBody(String peer, String role) => _isEn
      ? '$peer wants to use your $role'
      : AppStrings.inboundConsentBody(peer, role);

  // ---- 仓库层：带参模板 ----

  String listenStartFailed(Object error) => _isEn
      ? 'Failed to start LAN direct listener: $error'
      : AppStrings.listenStartFailed(error);
  String manualConnect(String host, int port) => _isEn
      ? 'Manual direct link $host:$port'
      : AppStrings.manualConnect(host, port);
  String idEllipsis(String id) => AppStrings.idEllipsis(id);
  String acceptPairInvite(String name) => _isEn
      ? 'Accepted $name into the mesh'
      : AppStrings.acceptPairInvite(name);
  String declinePairInvite(String name) => _isEn
      ? 'Declined pairing invite from $name'
      : AppStrings.declinePairInvite(name);
  String noChannelInvitePeer(String peerId) => _isEn
      ? 'No control channel, cannot invite $peerId (LAN discovery only; relay or direct link required)'
      : AppStrings.noChannelInvitePeer(peerId);
  String invitePeer(String peerId) =>
      _isEn ? 'Pairing invite sent to $peerId' : AppStrings.invitePeer(peerId);
  String localCollectFailed(Object error) => _isEn
      ? 'Local collection failed: $error'
      : AppStrings.localCollectFailed(error);
  String mediaChannelFailed(Object error) => _isEn
      ? 'Media channel setup failed: $error'
      : AppStrings.mediaChannelFailed(error);
  String get peerStoppedStream =>
      _isEn ? 'Peer stopped stream' : AppStrings.peerStoppedStream;
  String get videoDecodeUnsupported => _isEn
      ? 'Peer sends H.264 but local decoding keeps failing; stopped trying (switch to JPEG).'
      : AppStrings.videoDecodeUnsupported;
  String get streamRestarting =>
      _isEn ? 'Restarting stream' : AppStrings.streamRestarting;
  String get userStoppedStream =>
      _isEn ? 'Stream stopped by user' : AppStrings.userStoppedStream;
  String relayLinkException(int failures, Object error) => _isEn
      ? 'Relay link abnormal ($failures consecutive failures): $error'
      : AppStrings.relayLinkException(failures, error);
  String lanDiscoveryRunning(int port) => _isEn
      ? 'LAN discovery running (UDP $port, broadcast + multicast fallback)'
      : AppStrings.lanDiscoveryRunning(port);
  String lanDiscoveryStartFailed(Object error) => _isEn
      ? 'Failed to start LAN discovery: $error'
      : AppStrings.lanDiscoveryStartFailed(error);
  String get permissionNotGrantedDetail => _isEn
      ? 'Local network / nearby devices permission not granted: allow it in system settings for auto-discovery, or use relay / manual direct link'
      : AppStrings.permissionNotGrantedDetail;
  String unknownSignalFrom(String from) =>
      _isEn ? 'Unknown signal from $from' : AppStrings.unknownSignalFrom(from);
  String permissionRejected(String permission, String kind) => _isEn
      ? '$permission not granted, rejecting $kind'
      : AppStrings.permissionRejected(permission, kind);
  String commandUnreachable(String name) => _isEn
      ? 'Peer unreachable, command $name not sent'
      : AppStrings.commandUnreachable(name);
  String commandChannelNotConnected(String name) => _isEn
      ? 'Control channel not connected, cannot send $name'
      : AppStrings.commandChannelNotConnected(name);
  String commandExecException(Object error) => _isEn
      ? 'Execution exception: $error'
      : AppStrings.commandExecException(error);

  // ---- 枚举 / 类型 / 状态标签 ----

  String deviceTypeLabel(DeviceType type) => switch (type) {
        DeviceType.windows => _isEn ? 'Windows PC' : 'Windows 电脑',
        DeviceType.android => _isEn ? 'Android phone' : 'Android 手机',
        DeviceType.unknown => _isEn ? 'Unknown device' : '未知设备',
      };

  String bluetoothKindLabel(BluetoothKind kind) => switch (kind) {
        BluetoothKind.headset => _isEn ? 'Headset' : '耳机',
        BluetoothKind.speaker => _isEn ? 'Speaker' : '音箱',
        BluetoothKind.input => _isEn ? 'Input device' : '输入设备',
        BluetoothKind.other => _isEn ? 'Other' : '其他',
        BluetoothKind.unknown => _isEn ? 'Unknown' : '未知',
      };

  /// 未标注类型的兜底标签（与蓝牙 other 文案一致）。
  String get kindOther => _isEn ? 'Other' : '其他';

  String transferStatusLabel(TransferStatus status) => switch (status) {
        TransferStatus.queued => _isEn ? 'Queued' : '排队中',
        TransferStatus.transferring => _isEn ? 'Transferring' : '传输中',
        TransferStatus.paused => _isEn ? 'Paused' : '已暂停',
        TransferStatus.done => _isEn ? 'Completed' : '已完成',
        TransferStatus.failed => _isEn ? 'Failed' : '失败',
        TransferStatus.canceled => _isEn ? 'Canceled' : '已取消',
      };

  String transferDirectionLabel(TransferDirection direction) =>
      switch (direction) {
        TransferDirection.download => _isEn ? 'Download' : '下载',
        TransferDirection.upload => _isEn ? 'Upload' : '上传',
      };

  String quickActionKindLabel(QuickActionKind kind) => switch (kind) {
        QuickActionKind.shortcut => _isEn ? 'Shortcut' : '组合快捷键',
        QuickActionKind.launchApp => _isEn ? 'Launch app' : '启动应用',
        QuickActionKind.openUrl => _isEn ? 'Open URL' : '打开网址',
        QuickActionKind.runCommand => _isEn ? 'Run command' : '运行命令',
      };

  String pairingStatusLabel(PairingStatus status) => switch (status) {
        PairingStatus.pending => _isEn ? 'Pending' : '等待确认',
        PairingStatus.accepted => _isEn ? 'Accepted' : '已接受',
        PairingStatus.declined => _isEn ? 'Declined' : '已拒绝',
        PairingStatus.expired => _isEn ? 'Expired' : '已过期',
      };

  /// 特性标识 → 可读标签；未覆盖原样返回（标识本身不翻译）。
  String featureLabel(String feature) => switch (feature) {
        'telemetry' => _isEn ? 'Telemetry' : '遥测',
        'processes' => _isEn ? 'Processes' : '进程',
        'bluetooth' => _isEn ? 'Bluetooth' : '蓝牙',
        'clipboard' => _isEn ? 'Clipboard' : '剪贴板',
        'notify' => _isEn ? 'Notifications' : '通知',
        'media' => _isEn ? 'Media' : '媒体',
        'displays' => _isEn ? 'Displays' : '显示器',
        'fileBrowse' => _isEn ? 'File browser' : '文件浏览',
        _ => feature,
      };
}

/// 绑定到当前 `Locale` 的多语言入口。
///
/// 视图通过 `AppLocalizations.of(context).strings.xxx` 取值；delegate 负责
/// 在语言变化时重新加载本对象。既有静态 [AppStrings] 调用点的逐屏迁移
/// 由后续任务跟进。
class AppLocalizations {
  final Locale locale;
  final AppStringsDictionary strings;

  AppLocalizations(this.locale)
      : strings = AppStringsDictionary(AppLocaleX.resolve(locale));

  /// 从组件树解析当前 [AppLocalizations]；缺失时返回 null，由调用方兜底。
  static AppLocalizations? maybeOf(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations);

  /// 从组件树解析当前 [AppLocalizations]；缺失时抛异常。
  static AppLocalizations of(BuildContext context) =>
      maybeOf(context) ??
      (throw FlutterError('未在组件树中挂载 AppLocalizationsDelegate'));
}

/// 自实现的多语言 delegate，不依赖 `flutter_localizations` 包。
class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      const ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(AppLocalizationsDelegate old) => false;
}

/// 应用全量本地化 delegate 单一出口：Global 组件文案（material_ui 聚合的
/// Cupertino / Material / Widgets）+ 自实现业务字典。
const List<LocalizationsDelegate<dynamic>> appLocalizationDelegates = [
  ...GlobalMaterialLocalizations.delegates,
  AppLocalizationsDelegate(),
  UiLocalizationsDelegate(),
];
