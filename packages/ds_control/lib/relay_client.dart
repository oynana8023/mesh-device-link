import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ds_protocol/ds_protocol.dart';

/// 中继 / 信令客户端异常：携带可读错误信息，供上层呈现错误态。
class RelayException implements Exception {
  final String message;
  RelayException(this.message);

  @override
  String toString() => 'RelayException: $message';
}

/// 心跳在线判定 TTL，与服务端 `HEARTBEAT_TTL_MS` 对齐（30 秒）。
const Duration relayOnlineTtl = Duration(seconds: 30);

/// 依据条目 `online` 字段与 `lastSeen` 判定在线；字段缺失时按心跳 TTL 兜底。
///
/// 负时间戳与未来时间戳视为不可信：对端条目可被伪造巨大 `lastSeen` 实现永不
/// 超时，故未来心跳不纳入在线判定，直接判离线。
bool relayPeerIsOnline(Map<String, dynamic> entry, int? lastSeen) {
  final raw = entry['online'];
  if (raw is bool) return raw;
  if (lastSeen == null || lastSeen < 0) return false;
  final now = DateTime.now().millisecondsSinceEpoch;
  if (lastSeen > now) return false;
  return now - lastSeen <= relayOnlineTtl.inMilliseconds;
}

/// 解析服务端返回的 peer 条目为 [PeerDevice]。
///
/// 服务端条目形如：`{ deviceId, info, online, lastSeen }`。字段缺失时按协议模型
/// 兜底（未知类型、默认仅查看遥测），不编造设备名与能力，也不硬编码在线。
PeerDevice peerDeviceFromRelay(Map<String, dynamic> entry) {
  final info = entry['info'];
  final baseInfo = info is Map<String, dynamic> ? info : <String, dynamic>{};
  final deviceId = asStringOrNull(entry['deviceId']) ??
      asStringOrNull(baseInfo['deviceId']) ??
      '';
  final lastSeen =
      entry['lastSeen'] is num ? (entry['lastSeen'] as num).toInt() : null;
  // 补齐设备标识，确保身份信息在反序列化前已有兜底值。
  final infoMap = <String, dynamic>{...baseInfo, 'deviceId': deviceId};
  return PeerDevice.fromJson({
    'deviceId': deviceId,
    'info': infoMap,
    'online': relayPeerIsOnline(entry, lastSeen),
    'permissions': baseInfo['permissions'],
    'lastHeartbeatAt': lastSeen,
    'channel': 'relay',
  });
}

/// 零依赖中继客户端：对接 `apps/relay` 的 HTTP 长轮询信令服务。
///
/// 职责：注册本机、心跳保活、拉取在线设备列表、收发信令 / 中继消息。
/// 所有请求带超时；网络 / 服务端异常统一抛 [RelayException]，由调用方
/// 落错误态，不在客户端内伪造成功或在线设备。
class RelayClient {
  RelayClient({
    required this.baseUrl,
    required this.deviceId,
    this.info = const <String, dynamic>{},
    this.token,
    Duration requestTimeout = const Duration(seconds: 8),
  }) : _requestTimeout = requestTimeout;

  /// 中继服务根地址，如 `http://192.168.1.10:8760`。
  final String baseUrl;

  /// 本机稳定设备 ID。
  final String deviceId;

  /// 本机对外展示信息（名称 / 类型 / 版本等）。
  final Map<String, dynamic> info;

  /// 可选共享密钥；非空时随请求带 `Authorization: Bearer` 头。
  final String? token;

  final Duration _requestTimeout;
  HttpClient? _client;

  /// 注入鉴权头（配置了 token 时）。
  void _applyAuth(HttpClientRequest request) {
    final t = token;
    if (t != null && t.isNotEmpty) {
      request.headers.set('Authorization', 'Bearer $t');
    }
  }

  HttpClient _ensureClient() => _client ??= HttpClient();

  /// 关闭底层连接，释放资源。
  void dispose() {
    _client?.close(force: true);
    _client = null;
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final uri = Uri.parse('$baseUrl$path');
    HttpClientRequest? request;
    HttpClientResponse? response;
    try {
      request = await _ensureClient().postUrl(uri).timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      _applyAuth(request);
      request.write(jsonEncode(body));
      response = await request.close().timeout(_requestTimeout);
      return await _readBody(response);
    } on TimeoutException {
      throw RelayException('请求超时（$path）');
    } on SocketException catch (e) {
      throw RelayException('网络不可达：${e.message}');
    } finally {
      response?.drain<void>();
    }
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Duration? timeout,
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    HttpClientResponse? response;
    try {
      final request =
          await _ensureClient().getUrl(uri).timeout(timeout ?? _requestTimeout);
      _applyAuth(request);
      response = await request.close().timeout(timeout ?? _requestTimeout);
      return await _readBody(response);
    } on TimeoutException {
      throw RelayException('请求超时（$path）');
    } on SocketException catch (e) {
      throw RelayException('网络不可达：${e.message}');
    } finally {
      response?.drain<void>();
    }
  }

  Future<Map<String, dynamic>> _readBody(HttpClientResponse response) async {
    final raw = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RelayException('服务端返回 ${response.statusCode}：$raw');
    }
    if (raw.trim().isEmpty) return <String, dynamic>{};
    return decodeRelayBody(raw);
  }

  /// 解析中继响应体；非合法 JSON 归一化为 [RelayException]，
  /// 非对象（数组 / 标量）回落空对象，不把 [FormatException] 冒泡到链路。
  static Map<String, dynamic> decodeRelayBody(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      throw RelayException('服务端响应非合法 JSON');
    }
  }

  /// 注册本机到中继。重复注册为刷新信息，服务端幂等。
  Future<void> register() => _postJson('/register', {
        'deviceId': deviceId,
        'info': info,
      });

  /// 上报心跳保活。
  Future<void> heartbeat() => _postJson('/heartbeat', {
        'deviceId': deviceId,
        'info': info,
      });

  /// 拉取在线设备列表（排除本机）。
  Future<List<PeerDevice>> fetchPeers() async {
    final res =
        await _getJson('/peers?deviceId=${Uri.encodeComponent(deviceId)}');
    final list = res['peers'];
    if (list is! List) return const [];
    return list
        .map((e) => peerDeviceFromRelay(
            e is Map<String, dynamic> ? e : <String, dynamic>{}))
        .toList();
  }

  /// 发送一条信令 / 中继消息到对端。
  Future<void> sendSignal({
    required String to,
    String kind = 'signal',
    Object? payload,
  }) =>
      _postJson('/signal', {
        'from': deviceId,
        'to': to,
        'kind': kind,
        'payload': payload,
      });

  /// 长轮询拉取本机收件箱；无消息时由服务端挂起至超时返回空列表。
  ///
  /// 长轮询超时放宽到 28 秒，避免在服务端 25 秒窗口内被本地中断。
  Future<List<Map<String, dynamic>>> pollInbox() async {
    final res = await _getJson(
      '/signal?deviceId=${Uri.encodeComponent(deviceId)}',
      timeout: const Duration(seconds: 28),
    );
    final messages = res['messages'];
    if (messages is! List) return const [];
    return messages
        .map((e) => e is Map<String, dynamic> ? e : <String, dynamic>{})
        .toList();
  }
}
