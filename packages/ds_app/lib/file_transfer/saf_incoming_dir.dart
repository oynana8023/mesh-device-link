import 'package:flutter/services.dart';

/// 接收目录（Android SAF）的桥接。
///
/// Android 10 起分区存储：应用拿不到「下载 / 相册」这类目录的裸路径写权限，
/// 用户只能通过系统文件夹选择器授权一棵目录树。这个类把那条链路包起来：
/// 选目录、读当前目录、取消、把收完的文件导出去。
///
/// 非 Android 平台（Windows / Linux / macOS）侧车没有这几个方法，
/// [available] 会是 false，调用方据此不显示入口，而不是显示一个点了没反应的开关。
class SafIncomingDirectory {
  SafIncomingDirectory(this.channel);

  final MethodChannel? channel;

  /// 上一次调用是否真的被平台支持（区分「没选目录」与「平台没这功能」）。
  bool get available => channel != null;

  /// 读当前接收目录；未配置或平台不支持时返回 [SafIncomingDirInfo.none]。
  Future<SafIncomingDirInfo> info() async {
    final raw = await _invoke('incomingDirInfo');
    return SafIncomingDirInfo.fromMap(raw);
  }

  /// 拉起文件夹选择器。用户取消时返回 `configured=false` 且 `cancelled=true`。
  Future<SafIncomingDirInfo> pick() async {
    final raw = await _invoke('pickIncomingDir');
    return SafIncomingDirInfo.fromMap(raw);
  }

  /// 取消已选目录（同时释放持久化授权）。
  Future<SafIncomingDirInfo> clear() async {
    final raw = await _invoke('clearIncomingDir');
    return SafIncomingDirInfo.fromMap(raw);
  }

  /// 把一个已收完的文件导出到接收目录；返回展示用路径，失败返回 null。
  Future<String?> exportFile(
      {required String path, String relPath = ''}) async {
    final raw = await _invoke('exportToIncomingDir', {
      'path': path,
      'relPath': relPath,
    });
    if (raw is! Map) return null;
    final map = raw.cast<Object?, Object?>();
    if (map['success'] != true) return null;
    final display = map['path'];
    return display is String ? display : null;
  }

  Future<Object?> _invoke(String method, [Map<String, dynamic>? args]) async {
    final target = channel;
    if (target == null) return null;
    try {
      return await target.invokeMethod<Object?>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// 接收目录现状。
class SafIncomingDirInfo {
  const SafIncomingDirInfo({
    this.configured = false,
    this.uri = '',
    this.name = '',
    this.writable = false,
    this.persisted = true,
    this.cancelled = false,
    this.error = '',
  });

  final bool configured;
  final String uri;

  /// 目录显示名（如「Download」「相册」）。
  final String name;

  /// 授权是否可写；不可写时导出去会失败，UI 要提示重选。
  final bool writable;

  /// 重启后授权是否仍然有效（`takePersistableUriPermission` 成功与否）。
  final bool persisted;

  /// 用户在选择器里点了取消。
  final bool cancelled;

  final String error;

  static const none = SafIncomingDirInfo();

  bool get usable => configured && writable;

  static SafIncomingDirInfo fromMap(Object? raw) {
    if (raw is! Map) return none;
    final map = raw.cast<Object?, Object?>();
    final success = map['success'];
    final error = map['error'];
    return SafIncomingDirInfo(
      configured: map['configured'] == true,
      uri: map['uri'] is String ? map['uri'] as String : '',
      name: map['name'] is String ? map['name'] as String : '',
      writable: map['writable'] == true,
      persisted: map['persisted'] != false,
      cancelled: success == false,
      error: error is String ? error : '',
    );
  }
}
