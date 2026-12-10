import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 本机设置的本地持久化存取。
///
/// 读取 / 写入失败时回退默认值，不抛异常阻断应用启动；设置项以 JSON 形式
/// 存于平台私有目录，卸载时一并清理。
class SettingsStore {
  static const String _settingsKey = 'app_settings';

  const SettingsStore();

  /// 读取本机设置；无记录或解析失败时返回默认配置。
  Future<AppSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_settingsKey);
      if (raw == null || raw.isEmpty) return const AppSettings();
      return AppSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  /// 写入本机设置；失败仅静默保留内存态，不阻断运行。
  Future<void> save(AppSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
    } catch (_) {
      // 忽略：下次启动回退默认配置。
    }
  }
}
