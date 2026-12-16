import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'secret_store.dart';

/// 本机设置的本地持久化存取。
///
/// 读取 / 写入失败时回退默认值，不抛异常阻断应用启动；设置项以 JSON 形式
/// 存于平台私有目录，卸载时一并清理。设备 ID、中继令牌等敏感标识经
/// [SecretStore] 存取，不落在普通设置 JSON 里。
class SettingsStore {
  static const String _settingsKey = 'app_settings';
  static const String _quickActionsKey = 'quick_actions';
  static const String _deviceIdKey = 'secret_device_id';
  static const String _tokenKey = 'secret_relay_token';

  /// 敏感标识存储后端；默认为明文兜底，可注入加密实现。
  final SecretStore? secretStore;

  const SettingsStore({this.secretStore});

  SecretStore get _secrets => secretStore ?? PlainSecretStore();

  /// 读取本机设置；无记录或解析失败时返回默认配置。令牌从敏感存储回填，
  /// 普通设置 JSON 中不保留明文令牌。
  Future<AppSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_settingsKey);
      var settings = raw == null || raw.isEmpty
          ? const AppSettings()
          : AppSettings.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
      final token = await _secrets.read(_tokenKey);
      if (token != null && token.isNotEmpty) {
        settings = settings.copyWith(relayToken: token);
      }
      return settings;
    } catch (_) {
      return const AppSettings();
    }
  }

  /// 写入本机设置；令牌剥离到敏感存储，普通 JSON 仅存非敏感项。
  /// 失败仅静默保留内存态，不阻断运行。
  Future<void> save(AppSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = settings.relayToken;
      if (token.isEmpty) {
        await _secrets.clear(_tokenKey);
      } else {
        await _secrets.write(_tokenKey, token);
      }
      final safe = settings.copyWith(relayToken: '');
      await prefs.setString(_settingsKey, jsonEncode(safe.toJson()));
    } catch (_) {
      // 忽略：下次启动回退默认配置。
    }
  }

  /// 读取本机自定义快捷动作；无记录或解析失败时返回空列表，脏条目逐条跳过。
  Future<List<QuickAction>> loadQuickActions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_quickActionsKey);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw) as List<dynamic>;
      final actions = <QuickAction>[];
      for (final entry in list.whereType<Map<String, dynamic>>()) {
        try {
          final action = QuickAction.fromJson(entry);
          if (action.id.isNotEmpty && action.label.isNotEmpty) {
            actions.add(action);
          }
        } catch (_) {
          // 单条脏条目跳过，不连累其余合法动作。
        }
      }
      return actions;
    } catch (_) {
      return const [];
    }
  }

  /// 写入本机自定义快捷动作；失败仅静默保留内存态。
  Future<void> saveQuickActions(List<QuickAction> actions) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _quickActionsKey,
        jsonEncode(actions.map((a) => a.toJson()).toList()),
      );
    } catch (_) {
      // 忽略：下次启动回退空列表。
    }
  }

  /// 读取本机稳定设备 ID：首次启动生成 UUID v4 并持久化，跨重启保持不变。
  ///
  /// 读取 / 生成失败时返回一次性随机标识兜底，不阻断启动；重装后重新生成属预期。
  Future<String> loadDeviceId() async {
    try {
      final existing = await _secrets.read(_deviceIdKey);
      if (existing != null && existing.isNotEmpty) return existing;
      final id = _generateUuidV4();
      await _secrets.write(_deviceIdKey, id);
      return id;
    } catch (_) {
      return _generateUuidV4();
    }
  }

  /// 生成 UUID v4（RFC 4122），仅用于本机设备标识，不依赖外部 uuid 包。
  static String _generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    // version 4 与 variant 位。
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }
}
