import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:pointycastle/export.dart' as pc;

import 'aes_gcm_cipher.dart';
import 'e2ee_key_exchange.dart';

/// 会话密钥派生的信息串版本；改算法或 info 布局时必须跟着升。
///
/// 双方用同一个 info，且 info 里绑定了**两端公钥的排序拼接**：万一有人在中间
/// 换掉公钥，两边算出的 info 就不一致、密钥对不上，握手直接失败而不是静默接上。
const String kE2eeInfoPrefix = 'device-mesh/e2ee/1';

/// 握手的四种状态。
enum E2eeHandshakeState {
  /// 还没开始协商。
  idle,

  /// 已发出 / 已收到 offer，等对方回公钥。
  pending,

  /// 密钥已派生，可以加密收发。
  established,

  /// 协商失败（算法不支持 / 公钥非法 / 应答被篡改）。
  failed,
}

/// 一次已完成的 E2EE 会话：AEAD + 密钥指纹。
///
/// 指纹是**会话密钥 SHA-256 的前 8 字节**，两端可人工比对：两边显示一致，
/// 说明中间没人换密钥。
class E2eeSession {
  E2eeSession._(this._cipher, this.fingerprint, this.peerFingerprintHint);

  final AesGcmSessionCipher _cipher;

  /// 本会话密钥指纹（16 个十六进制字符）。
  final String fingerprint;

  /// 对端声明的指纹；为空表示对端没提供，不做交叉校验。
  final String? peerFingerprintHint;

  /// 两端指纹是否一致；对端没给时返回 null（未知，不当作通过）。
  bool? get fingerprintMatches {
    final peer = peerFingerprintHint;
    if (peer == null || peer.isEmpty) return null;
    return peer.toUpperCase() == fingerprint.toUpperCase();
  }

  /// 加密；返回 `nonce || cipherText || mac`。
  Future<Uint8List> seal(Uint8List plaintext) => _cipher.seal(plaintext);

  /// 解密；MAC 校验失败 / 被篡改返回 null（调用方按不可信处理）。
  Future<Uint8List?> open(Uint8List sealedBytes) async {
    try {
      return await _cipher.open(sealedBytes);
    } catch (_) {
      return null;
    }
  }

  /// 把任意 JSON 载荷加密成可塞进信封的 base64 字符串。
  Future<String> sealJson(Object? payload) async {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    return base64Encode(await _cipher.seal(bytes));
  }

  /// 解密信封里的字符串；解不开返回 null。
  Future<Object?> openJson(String sealedBase64) async {
    final raw = _decodeBase64(sealedBase64);
    if (raw.isEmpty) return null;
    final plain = await open(raw);
    if (plain == null || plain.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(plain));
    } catch (_) {
      return null;
    }
  }
}

/// E2EE 握手：ECDH P-256 + HKDF-SHA256 + AES-256-GCM，**纯 Dart 实现**。
///
/// 为什么不用平台密钥库：一次会话的临时密钥不需要静态保管，而 `cryptography`
/// 包在 VM 上的 ECDH 是 `UnimplementedError`（它把曲线运算交给平台插件），
/// 所以曲线运算改用 `pointycastle`（纯 Dart），密钥派生 HKDF 同样纯 Dart，
/// AEAD 沿用已有的 [AesGcmSessionCipher]。好处是：Android / Windows / 桌面
/// 测试环境跑的是同一套代码，同一套测试，不需要各写一份原生实现。
///
/// 流程（A = 发起方，B = 应答方）：
/// 1. A `createOffer()`：生成临时密钥对，发出公钥 + 16 字节 salt（放进 commit）。
/// 2. B `acceptOffer(offer)`：生成自己的密钥对，回 reply（公钥 + 同一 salt），
///    本地先派生出会话密钥。
/// 3. A `completeWithReply(reply)`：校验 sessionId 与 salt，派生同一把密钥。
class E2eeHandshake {
  E2eeHandshake({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  E2eeHandshakeState _state = E2eeHandshakeState.idle;
  String? _error;
  String? _sessionId;
  pc.ECPrivateKey? _privateKey;
  Uint8List? _salt;
  Uint8List? _localPublicBytes;
  E2eeSession? _session;

  E2eeHandshakeState get state => _state;
  String? get error => _error;
  E2eeSession? get session => _session;
  bool get established => _state == E2eeHandshakeState.established;

  /// 本机临时公钥原始字节（64 字节；未发起时为 null）。
  Uint8List? get localPublicKey => _localPublicBytes;

  /// 发起握手：生成临时密钥对并产出 offer 信令。
  Future<KeyExchangeOffer?> createOffer({String? sessionId}) async {
    if (_state == E2eeHandshakeState.pending) {
      _fail('握手已在进行中，不能重复发起');
      return null;
    }
    try {
      _sessionId = sessionId ?? _newSessionId();
      _salt = _randomBytes(16);
      final material = _newKeyMaterial(_random);
      _privateKey = material.privateKey;
      _localPublicBytes = _encodePublic(material.publicKey);
      _state = E2eeHandshakeState.pending;
      _error = null;
      _session = null;
      return KeyExchangeOffer(
        sessionId: _sessionId!,
        algorithm: kE2eeAlgorithm,
        publicKey: _localPublicBytes!,
        commit: _salt!,
      );
    } catch (e) {
      _fail('生成临时密钥对失败：$e');
      return null;
    }
  }

  /// 应答握手：收 offer → 生成本机密钥对 → 派生会话密钥 → 产出 reply。
  Future<KeyExchangeReply?> acceptOffer(KeyExchangeOffer offer) async {
    if (offer.algorithm != kE2eeAlgorithm) {
      _fail('对端算法不受支持：${offer.algorithm}');
      return null;
    }
    if (offer.publicKey.isEmpty) {
      _fail('对端 offer 缺少公钥');
      return null;
    }
    final peerKey = _decodePublic(offer.publicKey);
    if (peerKey == null) {
      _fail('对端公钥非法（长度 ${offer.publicKey.length}，要求 64 字节且点在 P-256 上）');
      return null;
    }
    try {
      _sessionId = offer.sessionId;
      _salt = offer.commit.isEmpty ? _randomBytes(16) : offer.commit;
      final material = _newKeyMaterial(_random);
      _privateKey = material.privateKey;
      _localPublicBytes = _encodePublic(material.publicKey);
      if (!await _derive(peerKey)) return null;
      _state = E2eeHandshakeState.established;
      return KeyExchangeReply(
        sessionId: offer.sessionId,
        algorithm: kE2eeAlgorithm,
        publicKey: _localPublicBytes!,
        salt: _salt!,
        fingerprint: _session?.fingerprint ?? '',
      );
    } catch (e) {
      _fail('应答握手失败：$e');
      return null;
    }
  }

  /// 发起方完成握手：校验应答后用对端公钥派生会话密钥。
  Future<bool> completeWithReply(KeyExchangeReply reply) async {
    if (_state != E2eeHandshakeState.pending) {
      _fail('当前状态不接受应答（${_state.name}）');
      return false;
    }
    if (reply.sessionId != _sessionId) {
      _fail('应答的 sessionId 不匹配');
      return false;
    }
    if (reply.algorithm != kE2eeAlgorithm) {
      _fail('对端算法不受支持：${reply.algorithm}');
      return false;
    }
    // 应答方回的 salt 必须与 offer 承诺一致，否则是有人在改握手。
    if (reply.salt.isNotEmpty &&
        _salt != null &&
        !_bytesEqual(reply.salt, _salt!)) {
      _fail('应答 salt 与 offer 承诺不一致');
      return false;
    }
    final peerKey = _decodePublic(reply.publicKey);
    if (peerKey == null) {
      _fail('对端公钥非法（长度 ${reply.publicKey.length}，要求 64 字节且点在 P-256 上）');
      return false;
    }
    if (!await _derive(peerKey)) return false;
    // 交叉校验：对端声明的指纹必须和我们算出来的一致，否则说明中间人换了公钥。
    final peerFingerprint = reply.fingerprint;
    if (peerFingerprint.isNotEmpty) {
      final mine = _session?.fingerprint ?? '';
      if (peerFingerprint.toUpperCase() != mine.toUpperCase()) {
        _fail('双方会话指纹不一致（对端 $peerFingerprint，本机 $mine）');
        return false;
      }
    }
    _state = E2eeHandshakeState.established;
    _error = null;
    return true;
  }

  /// 清掉会话（链路断开 / 切对端时调用）。
  void reset() {
    _state = E2eeHandshakeState.idle;
    _error = null;
    _sessionId = null;
    _privateKey = null;
    _salt = null;
    _localPublicBytes = null;
    _session = null;
  }

  Future<bool> _derive(pc.ECPublicKey peerKey) async {
    final privateKey = _privateKey;
    final localBytes = _localPublicBytes;
    if (privateKey == null || localBytes == null || _salt == null) {
      _fail('本地密钥对缺失，无法派生会话密钥');
      return false;
    }
    try {
      final peerBytes = _encodePublic(peerKey);
      final agreement = pc.ECDHBasicAgreement()..init(privateKey);
      final shared = agreement.calculateAgreement(peerKey);
      final sharedBytes = _bigIntToBytes(shared, 32);
      final first =
          _compareBytes(localBytes, peerBytes) <= 0 ? localBytes : peerBytes;
      final second = identical(first, localBytes) ? peerBytes : localBytes;
      final info = utf8.encode(
        '$kE2eeInfoPrefix|${_b64(first)}|${_b64(second)}',
      );
      final derivator = pc.HKDFKeyDerivator(pc.SHA256Digest())
        ..init(pc.HkdfParameters(sharedBytes, 32, _salt!, info));
      final keyBytes = derivator.process(sharedBytes);
      final fingerprint = await _fingerprint(keyBytes);
      _session = E2eeSession._(
        AesGcmSessionCipher(keyBytes),
        fingerprint,
        null,
      );
      return true;
    } catch (e) {
      _fail('派生会话密钥失败：$e');
      return false;
    }
  }

  Future<String> _fingerprint(List<int> keyBytes) async {
    final digest = await Sha256().hash(keyBytes);
    final hex = digest.bytes
        .take(8)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return hex.toUpperCase();
  }

  void _fail(String reason) {
    _state = E2eeHandshakeState.failed;
    _error = reason;
  }

  String _newSessionId() {
    final bytes = _randomBytes(8);
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Uint8List _randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }
}

/// P-256 临时密钥对（pointycastle 类型不对外暴露，避免上层被绑到库上）。
class _KeyMaterial {
  _KeyMaterial(this.privateKey, this.publicKey);

  final pc.ECPrivateKey privateKey;
  final pc.ECPublicKey publicKey;
}

_KeyMaterial _newKeyMaterial(Random random) {
  final curve = pc.ECCurve_prime256v1();
  final seed = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    seed[i] = random.nextInt(256);
  }
  final rnd = pc.FortunaRandom()..seed(pc.KeyParameter(seed));
  final generator = pc.ECKeyGenerator()
    ..init(pc.ParametersWithRandom(pc.ECKeyGeneratorParameters(curve), rnd));
  final pair = generator.generateKeyPair();
  return _KeyMaterial(pair.privateKey, pair.publicKey);
}

/// 公钥编码固定为未压缩点去掉首字节：`x(32) || y(32)`，共 64 字节。
///
/// 两端必须用同一种编码，否则各算各的 info，密钥永远对不上。
Uint8List _encodePublic(pc.ECPublicKey key) {
  final point = key.Q;
  if (point == null || point.isInfinity) {
    throw ArgumentError('公钥点无效');
  }
  final out = Uint8List(64);
  out.setRange(0, 32, _bigIntToBytes(point.x!.toBigInteger()!, 32));
  out.setRange(32, 64, _bigIntToBytes(point.y!.toBigInteger()!, 32));
  return out;
}

/// 还原对端公钥；长度不对 / 点不在曲线上返回 null 并记原因。
pc.ECPublicKey? _decodePublic(Uint8List bytes) {
  if (bytes.length != 64) {
    return null;
  }
  final curve = pc.ECCurve_prime256v1();
  try {
    final x = _bytesToBigInt(bytes.sublist(0, 32));
    final y = _bytesToBigInt(bytes.sublist(32, 64));
    final point = curve.curve.createPoint(x, y, false);
    if (point.isInfinity) return null;
    // 严格校验：点必须真的在 P-256 曲线上，否则算出来的共享密钥是无意义的数。
    if (!_isOnP256(x, y)) return null;
    return pc.ECPublicKey(point, curve);
  } catch (_) {
    return null;
  }
}

Uint8List _bigIntToBytes(BigInt value, int length) {
  final out = Uint8List(length);
  var v = value;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xFF)).toInt();
    v = v >> 8;
  }
  return out;
}

/// P-256 域参数（FIPS 186-4 D.1.2.3）。
final BigInt _p256P = BigInt.parse(
  'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
  radix: 16,
);
final BigInt _p256B = BigInt.parse(
  '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
  radix: 16,
);

/// 校验 (x, y) 是否满足 P-256 方程 `y^2 = x^3 - 3x + b (mod p)`。
bool _isOnP256(BigInt x, BigInt y) {
  if (x.isNegative || y.isNegative) return false;
  if (x >= _p256P || y >= _p256P) return false;
  final left = (y * y) % _p256P;
  final right = (x * x * x - BigInt.from(3) * x + _p256B) % _p256P;
  return left == right;
}

BigInt _bytesToBigInt(List<int> bytes) {
  var value = BigInt.zero;
  for (final b in bytes) {
    value = (value << 8) | BigInt.from(b & 0xFF);
  }
  return value;
}

int _compareBytes(List<int> a, List<int> b) {
  final min = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < min; i++) {
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return a.length.compareTo(b.length);
}

bool _bytesEqual(List<int> a, List<int> b) => _compareBytes(a, b) == 0;

String _b64(List<int> bytes) => base64Encode(bytes);

Uint8List _decodeBase64(String value) {
  if (value.isEmpty) return Uint8List(0);
  try {
    return Uint8List.fromList(base64Decode(value));
  } catch (_) {
    return Uint8List(0);
  }
}
