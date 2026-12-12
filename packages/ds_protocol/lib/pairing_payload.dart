/// 配对扫码载荷：把对端设备标识、配对码与直连地址编码进一个可扫码的 URI。
///
/// 格式：`dm-mesh://pair?peer=<设备ID>&code=<6位数字>&endpoint=<host:port>`
/// 二维码图像由 UI / 原生侧生成；本模型只负责载荷的编码与解析，脏数据或
/// 非配对码返回 null，不抛异常。
import 'pairing_code.dart';

class PairingPayload {
  /// 固定协议名，避免与 http / https 混淆。
  static const String scheme = 'dm-mesh';

  /// 固定主机段，标识配对动作。
  static const String host = 'pair';

  /// 目标对端设备 ID。
  final String peerId;

  /// 6 位数字配对码。
  final String code;

  /// 可选直连地址（`host:port`）；中继发现时为 null。
  final String? endpoint;

  const PairingPayload({
    required this.peerId,
    required this.code,
    this.endpoint,
  });

  /// 编码为可扫码 URI 字符串。
  String encode() {
    final params = <String, String>{
      'peer': peerId,
      'code': code,
      if (endpoint != null) 'endpoint': endpoint!,
    };
    return Uri(
      scheme: scheme,
      host: host,
      queryParameters: params,
    ).toString();
  }

  /// 解析扫码 / 粘贴得到的字符串；格式不符或配对码非法返回 null。
  static PairingPayload? decode(String input) {
    final uri = Uri.tryParse(input.trim());
    if (uri == null || uri.scheme != scheme || uri.host != host) return null;
    final peer = uri.queryParameters['peer'];
    final code = uri.queryParameters['code'];
    if (peer == null || peer.isEmpty) return null;
    if (code == null || !PairingCode.isValid(code)) return null;
    return PairingPayload(
      peerId: peer,
      code: code,
      endpoint: uri.queryParameters['endpoint'],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PairingPayload &&
      other.peerId == peerId &&
      other.code == code &&
      other.endpoint == endpoint;

  @override
  int get hashCode => Object.hash(peerId, code, endpoint);
}
