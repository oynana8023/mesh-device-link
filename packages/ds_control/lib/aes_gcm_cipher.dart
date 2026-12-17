import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// AES-256-GCM 会话对称加密后端。
///
/// 与同步 [SecureCipher] 透传抽象不同：底层密码学原语为异步，本类直接暴露
/// 异步 seal / open，供未来加密通道接线时 `await` 使用。密钥由会话层（密钥交换
/// / HKDF 派生）注入，本类只负责 AEAD 加解密与字节序列化，不持有任何长期凭据。
///
/// 序列化格式（与算法 [SecretBox] 对齐）：
/// `nonce(12 字节) || cipherText || mac(16 字节)`，解密时按长度还原拆包。
///
/// 注意：密钥交换（ECDH P-256）在纯 Dart 兜底后端尚未实现，需平台密码学后端
/// （Android Keystore / Windows DPAPI / 系统 Crypto）承接；真机握手链路待验。
class AesGcmSessionCipher {
  AesGcmSessionCipher._(this._algorithm, this._secretKey);

  final AesGcm _algorithm;
  final SecretKey _secretKey;

  /// 用 32 字节密钥材料构造 AES-256-GCM；长度不符抛 [ArgumentError]。
  factory AesGcmSessionCipher(List<int> keyBytes) {
    if (keyBytes.length != 32) {
      throw ArgumentError(
        'AES-256 密钥需 32 字节，实际 ${keyBytes.length}',
      );
    }
    return AesGcmSessionCipher._(
      AesGcm.with256bits(),
      SecretKeyData(keyBytes),
    );
  }

  /// 加密明文，返回 `nonce || cipherText || mac` 拼接字节。
  Future<Uint8List> seal(Uint8List plaintext) async {
    final box = await _algorithm.encrypt(plaintext, secretKey: _secretKey);
    final nonce = box.nonce;
    final mac = box.mac.bytes;
    final out = Uint8List(nonce.length + box.cipherText.length + mac.length);
    var offset = 0;
    out.setAll(offset, nonce);
    offset += nonce.length;
    out.setAll(offset, box.cipherText);
    offset += box.cipherText.length;
    out.setAll(offset, mac);
    return out;
  }

  /// 解密 `nonce || cipherText || mac` 拼接字节；MAC 校验失败抛 [SecretBoxAuthenticationError]。
  Future<Uint8List> open(Uint8List sealed) async {
    const nonceLength = 12;
    const macLength = 16;
    if (sealed.length < nonceLength + macLength) {
      throw ArgumentError('密文长度不足：缺少 nonce 或 MAC');
    }
    final nonce = sealed.sublist(0, nonceLength);
    final mac = sealed.sublist(sealed.length - macLength);
    final cipherText = sealed.sublist(nonceLength, sealed.length - macLength);
    final box = SecretBox(
      cipherText,
      nonce: nonce,
      mac: Mac(mac),
    );
    final plain = await _algorithm.decrypt(box, secretKey: _secretKey);
    return Uint8List.fromList(plain);
  }
}
