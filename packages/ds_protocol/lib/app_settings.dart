/// 本机应用设置（端侧持久化，默认最小授权）。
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
      );
}
