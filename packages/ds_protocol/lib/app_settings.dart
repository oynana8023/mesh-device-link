/// 本机应用设置（端侧持久化，默认最小授权）。
import 'command_whitelist.dart';
import 'enum_decode.dart';

class AppSettings {
  /// 是否开机自启：默认关闭，由用户在设置中决定。
  final bool autoStart;

  /// 对外共享的目录相对路径列表（只读互访）。
  final List<String> sharedDirs;

  /// 剪贴板跨设备同步（可选开关，默认关）。
  final bool clipboardSync;

  /// 通知跨设备流转（可选开关，默认关）。
  final bool notifySync;

  /// 是否允许对端查看本机遥测。
  final bool telemetryShare;

  /// 是否在局域网内可被发现。
  final bool discoverable;

  /// 云端中继 / 信令服务地址（跨网兜底）；为空表示不接入中继，仅走局域网发现。
  final String relayBaseUrl;

  /// 中继共享密钥（Bearer Token）；为空则不带鉴权头，需服务端同样未启用密钥。
  final String relayToken;

  /// 应用语言偏好：`''` 表示跟随系统，`zh` / `en` 固定语言。
  final String language;

  /// 接收文件的落盘目录（绝对路径）；空串表示用系统临时目录下的默认收件箱。
  ///
  /// 让用户把收件箱指到「下载」这类自己找得到的目录，而不是埋在临时目录里。
  final String transferInboxPath;

  /// 接收端「命令白名单」：对端只能按 id 选这些程序，路径与参数都在本机。
  /// 为空表示不开放任何命令执行（快捷动作 runCommand 会如实回 unsupported）。
  final List<CommandWhitelistEntry> commandWhitelist;

  /// 关闭窗口时是否最小化到托盘（默认开，仅桌面端有意义）。
  ///
  /// 关掉后「关闭」等于退出进程；开着则只收起界面，会话 / 传输 / 投屏继续跑，
  /// 退出统一走托盘右键菜单。后台常驻的用户预期就是这个，但必须让用户能改。
  final bool closeToTray;

  /// 选定的摄像头标识（Windows 设备名 / Android cameraId）；空串表示跟随默认。
  ///
  /// 多摄设备（笔记本自带 + 外接 USB）以前只能按序号盲选，插拔一次序号就变，
  /// 选了也白选。这里存原生给的稳定标识，采集启动时按它去找。
  final String cameraDevice;

  /// 摄像头自动曝光；关闭时用手动曝光时间（逆光 / 拍纸张 / 夜间拍屏幕时用）。
  final bool cameraAutoExposure;

  /// 手动曝光时间（毫秒）；`cameraAutoExposure` 为真时忽略。
  final int cameraExposureMs;

  /// 摄像头自动对焦；关闭时固定焦距（近距离拍纸面用）。
  final bool cameraAutoFocus;

  /// 手动焦距（屈光度，0 = 无限远）；`cameraAutoFocus` 为真时忽略。
  final double cameraFocusDip;

  /// 回声消除（默认开）：麦克风采集时减掉本机扬声器漏回去的远端声音。
  ///
  /// Windows 走侧车里的软件 AEC（没有系统级接口），Android 走系统
  /// AcousticEchoCanceler。双向同时出声（电脑外放 + 手机当麦）时关掉会明显听到回声。
  final bool echoCancellation;

  /// 端到端加密（默认开）：控制信令握手后派生会话密钥，双方指纹一致才算接通。
  ///
  /// 只影响控制面（命令 / 回执 / 指纹校验）；媒体面走各自的裸流通道。
  final bool e2eeEnabled;

  /// 后台连接常驻（默认开）：锁屏 / 熄屏 / 切后台时用前台服务托住通道。
  /// 关闭后交给系统回收，适合「只在用的时候连」的场景，但会明显更易掉线。
  final bool backgroundKeepAlive;

  const AppSettings({
    this.autoStart = false,
    this.sharedDirs = const [],
    this.clipboardSync = false,
    this.notifySync = false,
    this.telemetryShare = true,
    this.discoverable = true,
    this.relayBaseUrl = '',
    this.relayToken = '',
    this.language = '',
    this.backgroundKeepAlive = true,
    this.transferInboxPath = '',
    this.closeToTray = true,
    this.cameraDevice = '',
    this.cameraAutoExposure = true,
    this.cameraExposureMs = 15,
    this.cameraAutoFocus = true,
    this.cameraFocusDip = 0,
    this.echoCancellation = true,
    this.e2eeEnabled = true,
    this.commandWhitelist = const [],
  });

  AppSettings copyWith({
    bool? autoStart,
    List<String>? sharedDirs,
    bool? clipboardSync,
    bool? notifySync,
    bool? telemetryShare,
    bool? discoverable,
    String? relayBaseUrl,
    String? relayToken,
    String? language,
    bool? backgroundKeepAlive,
    String? transferInboxPath,
    bool? closeToTray,
    String? cameraDevice,
    bool? cameraAutoExposure,
    int? cameraExposureMs,
    bool? cameraAutoFocus,
    double? cameraFocusDip,
    bool? echoCancellation,
    bool? e2eeEnabled,
    List<CommandWhitelistEntry>? commandWhitelist,
  }) =>
      AppSettings(
        autoStart: autoStart ?? this.autoStart,
        sharedDirs: sharedDirs ?? this.sharedDirs,
        clipboardSync: clipboardSync ?? this.clipboardSync,
        notifySync: notifySync ?? this.notifySync,
        telemetryShare: telemetryShare ?? this.telemetryShare,
        discoverable: discoverable ?? this.discoverable,
        relayBaseUrl: relayBaseUrl ?? this.relayBaseUrl,
        relayToken: relayToken ?? this.relayToken,
        language: language ?? this.language,
        backgroundKeepAlive: backgroundKeepAlive ?? this.backgroundKeepAlive,
        transferInboxPath: transferInboxPath ?? this.transferInboxPath,
        closeToTray: closeToTray ?? this.closeToTray,
        cameraDevice: cameraDevice ?? this.cameraDevice,
        cameraAutoExposure: cameraAutoExposure ?? this.cameraAutoExposure,
        cameraExposureMs: cameraExposureMs ?? this.cameraExposureMs,
        cameraAutoFocus: cameraAutoFocus ?? this.cameraAutoFocus,
        cameraFocusDip: cameraFocusDip ?? this.cameraFocusDip,
        echoCancellation: echoCancellation ?? this.echoCancellation,
        e2eeEnabled: e2eeEnabled ?? this.e2eeEnabled,
        commandWhitelist: commandWhitelist ?? this.commandWhitelist,
      );

  Map<String, dynamic> toJson() => {
        'autoStart': autoStart,
        'sharedDirs': sharedDirs,
        'clipboardSync': clipboardSync,
        'notifySync': notifySync,
        'telemetryShare': telemetryShare,
        'discoverable': discoverable,
        'relayBaseUrl': relayBaseUrl,
        'relayToken': relayToken,
        'language': language,
        'backgroundKeepAlive': backgroundKeepAlive,
        'transferInboxPath': transferInboxPath,
        'closeToTray': closeToTray,
        'cameraDevice': cameraDevice,
        'cameraAutoExposure': cameraAutoExposure,
        'cameraExposureMs': cameraExposureMs,
        'cameraAutoFocus': cameraAutoFocus,
        'cameraFocusDip': cameraFocusDip,
        'echoCancellation': echoCancellation,
        'e2eeEnabled': e2eeEnabled,
        'commandWhitelist':
            commandWhitelist.map((entry) => entry.toJson()).toList(),
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        autoStart: asBoolOr(json['autoStart'], false),
        sharedDirs:
            (json['sharedDirs'] is List ? json['sharedDirs'] as List : const [])
                .whereType<String>()
                .toList(),
        clipboardSync: asBoolOr(json['clipboardSync'], false),
        notifySync: asBoolOr(json['notifySync'], false),
        telemetryShare: asBoolOr(json['telemetryShare'], true),
        discoverable: asBoolOr(json['discoverable'], true),
        relayBaseUrl: asStringOrNull(json['relayBaseUrl']) ?? '',
        relayToken: asStringOrNull(json['relayToken']) ?? '',
        language: asStringOrNull(json['language']) ?? '',
        backgroundKeepAlive: asBoolOr(json['backgroundKeepAlive'], true),
        transferInboxPath: asStringOrNull(json['transferInboxPath']) ?? '',
        closeToTray: asBoolOr(json['closeToTray'], true),
        cameraDevice: asStringOrNull(json['cameraDevice']) ?? '',
        cameraAutoExposure: asBoolOr(json['cameraAutoExposure'], true),
        cameraExposureMs: asNumOr(json['cameraExposureMs'], 15).toInt(),
        cameraAutoFocus: asBoolOr(json['cameraAutoFocus'], true),
        cameraFocusDip: asNumOr(json['cameraFocusDip'], 0).toDouble(),
        echoCancellation: asBoolOr(json['echoCancellation'], true),
        e2eeEnabled: asBoolOr(json['e2eeEnabled'], true),
        commandWhitelist: (json['commandWhitelist'] is List
                ? json['commandWhitelist'] as List
                : const [])
            .whereType<Map>()
            .map((raw) =>
                CommandWhitelistEntry.fromJson(raw.cast<String, dynamic>()))
            // 只保留可用条目：坏配置（缺 id / 非 .exe）静默丢弃比带病下发安全。
            .where((entry) => entry.isUsable)
            .toList(),
      );
}
