import 'dart:typed_data';

/// 端到端加解密抽象。
///
/// 实现侧可接入 AES-GCM / ChaCha20-Poly1305 等真实算法；协议与通道层只依赖
/// 本契约。默认 [PlainCipher] 为透传占位，不提供加密——接入真实加密后端前，
/// 业务不应声称链路已加密。
abstract class SecureCipher {
  /// 是否提供真实加密；透传实现为 false。
  bool get isEncrypted;

  /// 加密明文，返回密文。
  Uint8List seal(Uint8List plaintext);

  /// 解密密文，返回明文。
  Uint8List open(Uint8List ciphertext);
}

/// 透传占位：字节原样返回，不加密。
///
/// 仅用于尚未接入原生加密后端的环境；所有读写异常在此层收敛，不向启动
/// 链路抛出。接入 Keystore / DPAPI 派生密钥后以加密实现替换本类即可。
class PlainCipher implements SecureCipher {
  const PlainCipher();

  @override
  bool get isEncrypted => false;

  @override
  Uint8List seal(Uint8List plaintext) => Uint8List.fromList(plaintext);

  @override
  Uint8List open(Uint8List ciphertext) => Uint8List.fromList(ciphertext);
}
