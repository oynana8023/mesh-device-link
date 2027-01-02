import 'dart:convert';
import 'dart:typed_data';

/// 密钥交换算法标识：ECDH P-256 协商 + HKDF-SHA256 派生 AES-256 会话密钥。
const String kE2eeAlgorithm = 'ecdh-p256-hkdf-sha256';

/// 解码 JSON 中 base64 编码的字节；缺失 / 非法时返回空字节，不抛异常阻断会话。
Uint8List _decodeB64(dynamic value) {
  if (value is! String || value.isEmpty) return Uint8List(0);
  try {
    return Uint8List.fromList(base64Decode(value));
  } catch (_) {
    return Uint8List(0);
  }
}

/// 解码 JSON 中的字符串字段；非字符串脏类型（num / bool / Map 等）回落默认值，
/// 不抛类型转换异常阻断握手链路。
String _asStringOr(dynamic value, String fallback) =>
    value is String ? value : fallback;

/// E2EE 密钥交换发起方信令（offer）。
///
/// 发起方生成 P-256 密钥对，公开公钥字节与握手承诺；对端回公钥后双方经
/// ECDH + HKDF 派生同一 AES-256 会话密钥。公钥 / 承诺字节以 base64 承载于 JSON。
///
/// 曲线运算与 HKDF 由 `e2ee_session.dart` 用 pointycastle 纯 Dart 实现，
/// 双端（Android / Windows）与测试环境跑的是同一套代码，不需要各写一份原生实现。
class KeyExchangeOffer {
  const KeyExchangeOffer({
    required this.sessionId,
    required this.algorithm,
    required this.publicKey,
    required this.commit,
  });

  /// 本次握手会话标识，用于配对 offer / reply 与会话密钥。
  final String sessionId;

  /// 协商算法标识，缺省 [kE2eeAlgorithm]。
  final String algorithm;

  /// 发起方 P-256 公钥字节。
  final Uint8List publicKey;

  /// 握手完整性承诺（随机 nonce 派生），用于校验应答未被篡改。
  final Uint8List commit;

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'algorithm': algorithm,
        'publicKey': base64Encode(publicKey),
        'commit': base64Encode(commit),
      };

  factory KeyExchangeOffer.fromJson(Map<String, dynamic> json) =>
      KeyExchangeOffer(
        sessionId: _asStringOr(json['sessionId'], ''),
        algorithm: _asStringOr(json['algorithm'], kE2eeAlgorithm),
        publicKey: _decodeB64(json['publicKey']),
        commit: _decodeB64(json['commit']),
      );
}

/// E2EE 密钥交换应答信令（reply）。
///
/// 对端回传自身 P-256 公钥与 HKDF salt；双方据此派生会话密钥。
class KeyExchangeReply {
  const KeyExchangeReply({
    required this.sessionId,
    required this.algorithm,
    required this.publicKey,
    required this.salt,
    this.fingerprint = '',
  });

  /// 与 offer 对应的握手会话标识。
  final String sessionId;

  /// 协商算法标识。
  final String algorithm;

  /// 应答方 P-256 公钥字节。
  final Uint8List publicKey;

  /// HKDF 派生 salt；可为空字节（盐由发起方承诺派生）。
  final Uint8List salt;

  /// 应答方派生出的会话密钥指纹（16 个十六进制字符）；发起方据此交叉校验，
  /// 两边指纹一致才说明没有中间人。空串表示对端未提供（旧版本），不做校验。
  final String fingerprint;

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'algorithm': algorithm,
        'publicKey': base64Encode(publicKey),
        'salt': base64Encode(salt),
        'fingerprint': fingerprint,
      };

  factory KeyExchangeReply.fromJson(Map<String, dynamic> json) =>
      KeyExchangeReply(
        sessionId: _asStringOr(json['sessionId'], ''),
        algorithm: _asStringOr(json['algorithm'], kE2eeAlgorithm),
        publicKey: _decodeB64(json['publicKey']),
        salt: _decodeB64(json['salt']),
        fingerprint: _asStringOr(json['fingerprint'], ''),
      );
}
