import 'dart:convert';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 敏感标识安全存储抽象。
///
/// 设备 ID、中继令牌等敏感标识经此存取。上层只依赖本接口，不关心后端：
/// - 默认 [PlainSecretStore] 以 SharedPreferences 明文兜底；
/// - 原生加密后端（Android Keystore / Windows DPAPI）实现同一接口后，
///   在构造应用时注入替换，上层与设置模型无需改动。
///
/// 注意：明文兜底不提供设备级防抽取保护；加密后端落地前，敏感标识不应
/// 视为高密级凭据。
abstract class SecretStore {
  /// 读取敏感值；无记录或读取失败返回 null。
  Future<String?> read(String key);

  /// 写入敏感值；写入失败静默保留内存态，不阻断启动。
  Future<void> write(String key, String value);

  /// 删除敏感值；不存在时静默成功。
  Future<void> clear(String key);
}

/// 基于 [SharedPreferences] 的明文兜底实现。
///
/// 仅用于尚未接入原生加密后端的环境；所有读写异常被收敛为空值 / 静默成功，
/// 不向启动链路抛出。接入 Keystore / DPAPI 后以加密实现替换本类即可。
class PlainSecretStore implements SecretStore {
  PlainSecretStore({SharedPreferences? prefs}) : _prefs = prefs;

  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensure() async =>
      _prefs ??= await SharedPreferences.getInstance();

  @override
  Future<String?> read(String key) async {
    try {
      return (await _ensure()).getString(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await (await _ensure()).setString(key, value);
    } catch (_) {
      // 忽略：下次启动回退无值。
    }
  }

  @override
  Future<void> clear(String key) async {
    try {
      await (await _ensure()).remove(key);
    } catch (_) {
      // 忽略。
    }
  }
}

/// 经 AES-256-GCM 加密包装的敏感值存储。
///
/// 写入时明文编码后加密、再 base64 落到底层存储；读出时逆向解密。密钥由外部
/// 注入（会话密钥 / Keystore / DPAPI 派生），密钥托管与原生后端绑定仍是阻塞项，
/// 本类只负责 Dart 层加解密包装，不把明文写入底层。
///
/// 解密失败 / 格式非法时返回 null，不向启动链路抛出。
class EncryptedSecretStore implements SecretStore {
  EncryptedSecretStore({
    required AesGcmSessionCipher cipher,
    SecretStore? fallback,
  })  : _cipher = cipher,
        _fallback = fallback ?? PlainSecretStore();

  final AesGcmSessionCipher _cipher;
  final SecretStore _fallback;

  @override
  Future<String?> read(String key) async {
    final encoded = await _fallback.read(key);
    if (encoded == null || encoded.isEmpty) return null;
    try {
      final sealed = base64Decode(encoded);
      final plain = await _cipher.open(Uint8List.fromList(sealed));
      return utf8.decode(plain);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      final sealed = await _cipher.seal(Uint8List.fromList(utf8.encode(value)));
      await _fallback.write(key, base64Encode(sealed));
    } catch (_) {
      // 忽略：下次启动回退无值。
    }
  }

  @override
  Future<void> clear(String key) => _fallback.clear(key);
}
