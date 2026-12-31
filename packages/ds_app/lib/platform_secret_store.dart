import 'package:flutter/services.dart';

import 'secret_store.dart';

/// 原生加密后端的敏感值存储：Windows 走 DPAPI，Android 走 Keystore。
///
/// 为什么不在 Dart 里自己加密：密钥总得存在某处，放在 Dart 常量或 prefs 里等于
/// 明文。DPAPI 用当前用户账户派生密钥、Keystore 用 TEE/StrongBox 里的硬件密钥，
/// 这两者都不需要应用自己保管密钥，是平台给出的正确答案。
///
/// 兼容与降级：
/// - 原生不支持（低于 API 23 / 通道缺失 / 加密失败）时回落到 [fallback] 明文写入，
///   并**不加**前缀——旧版本的明文值照样读得出来，不会把用户令牌弄丢；
/// - 加密写入带 [_marker] 前缀，读取时先看前缀再决定是否解密；
/// - 解密失败返回 null（当作没有），不抛异常阻断启动。
class PlatformSecretStore implements SecretStore {
  PlatformSecretStore({
    MethodChannel? channel,
    SecretStore? fallback,
  })  : _channel = channel ??
            const MethodChannel(
                'com.devicemesh/control', const StandardMethodCodec()),
        _fallback = fallback ?? PlainSecretStore();

  final MethodChannel _channel;
  final SecretStore _fallback;

  /// 加密值前缀：区分「原生加密过的」和「旧版本明文」。
  static const String _marker = 'encv1:';

  @override
  Future<String?> read(String key) async {
    final raw = await _fallback.read(key);
    if (raw == null || raw.isEmpty) return null;
    if (!raw.startsWith(_marker)) return raw; // 旧明文值，原样返回
    final plain = await _unprotect(raw.substring(_marker.length));
    return (plain == null || plain.isEmpty) ? null : plain;
  }

  @override
  Future<void> write(String key, String value) async {
    final sealed = await _protect(value);
    if (sealed == null || sealed.isEmpty) {
      // 原生加密不可用：明文兜底，绝不因为「加密失败」把值丢掉。
      await _fallback.write(key, value);
      return;
    }
    await _fallback.write(key, '$_marker$sealed');
  }

  @override
  Future<void> clear(String key) => _fallback.clear(key);

  Future<String?> _protect(String value) => _invoke('protectSecret', value);

  Future<String?> _unprotect(String sealed) =>
      _invoke('unprotectSecret', sealed);

  /// 原生回执统一是 `{success, value, message}`；同时容忍只回字符串的实现，
  /// 两种形态的失败都收敛为 null，让调用方走明文兜底。
  Future<String?> _invoke(String method, String value) async {
    try {
      final reply = await _channel
          .invokeMethod<Object?>(method, <String, dynamic>{'value': value});
      if (reply is String) return reply.isEmpty ? null : reply;
      if (reply is Map) {
        final sealed = reply['value'];
        if (sealed is String && sealed.isNotEmpty) return sealed;
        return null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
