import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

/// 本地 loopback 桩：按路径返回预设 JSON，并记录收到的 POST 请求体。
class _Stub {
  _Stub(this.server, this.baseUrl, this.bodies);

  final HttpServer server;
  final String baseUrl;
  final List<Map<String, dynamic>> bodies;

  Future<void> close() => server.close(force: true);
}

Future<_Stub> _startStub(
  Map<String, Object?> responses, {
  Map<String, int> statusCodes = const {},
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final bodies = <Map<String, dynamic>>[];
  server.listen((req) async {
    final raw = await utf8.decoder.bind(req).join();
    if (raw.trim().isNotEmpty) {
      bodies.add(jsonDecode(raw) as Map<String, dynamic>);
    }
    final resp = responses[req.uri.path] ?? const {'ok': true};
    req.response.statusCode = statusCodes[req.uri.path] ?? 200;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(resp));
    await req.response.close();
  });
  return _Stub(server, 'http://127.0.0.1:${server.port}', bodies);
}

void main() {
  test('fetchPeers 解析 peers 列表为 PeerDevice，在线标识透传', () async {
    final stub = await _startStub({
      '/peers': {
        'peers': [
          {
            'deviceId': 'p1',
            'online': true,
            'info': {'displayName': '电脑'}
          },
          {'deviceId': 'p2', 'online': false},
        ],
      },
    });
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    final peers = await client.fetchPeers();
    expect(peers.length, 2);
    expect(peers[0].deviceId, 'p1');
    expect(peers[0].info.displayName, '电脑');
    expect(peers[0].online, isTrue);
    expect(peers[1].deviceId, 'p2');
    expect(peers[1].online, isFalse);

    client.dispose();
    await stub.close();
  });

  test('fetchPeers 的 peers 字段非 List 时回落空列表', () async {
    final stub = await _startStub({
      '/peers': {'peers': 'not-a-list'},
    });
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    expect(await client.fetchPeers(), isEmpty);

    client.dispose();
    await stub.close();
  });

  test('pollInbox 解析 messages 列表，保留原始信封字段', () async {
    final stub = await _startStub({
      '/signal': {
        'messages': [
          {
            'from': 'p1',
            'kind': 'clipboard',
            'payload': {'text': 'hi'}
          },
        ],
      },
    });
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    final messages = await client.pollInbox();
    expect(messages.length, 1);
    expect(messages.first['from'], 'p1');
    expect(messages.first['kind'], 'clipboard');

    client.dispose();
    await stub.close();
  });

  test('pollInbox 的 messages 字段非 List 时回落空列表', () async {
    final stub = await _startStub({
      '/signal': {'messages': 7},
    });
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    expect(await client.pollInbox(), isEmpty);

    client.dispose();
    await stub.close();
  });

  test('sendSignal 投递时携带 from / to / kind / payload', () async {
    final stub = await _startStub(const {});
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    await client.sendSignal(
      to: 'peer-1',
      kind: 'relay',
      payload: {'x': 1},
    );

    final body = stub.bodies.last;
    expect(body['from'], 'self');
    expect(body['to'], 'peer-1');
    expect(body['kind'], 'relay');
    expect(body['payload'], {'x': 1});

    client.dispose();
    await stub.close();
  });

  test('register / heartbeat 携带本机 deviceId 与 info 信息', () async {
    final stub = await _startStub(const {});
    final client = RelayClient(
      baseUrl: stub.baseUrl,
      deviceId: 'self',
      info: const {'displayName': '我的手机'},
    );

    await client.register();
    final registered = stub.bodies.last;
    expect(registered['deviceId'], 'self');
    expect(registered['info'], {'displayName': '我的手机'});

    await client.heartbeat();
    final heartbeat = stub.bodies.last;
    expect(heartbeat['deviceId'], 'self');
    expect(heartbeat['info'], {'displayName': '我的手机'});

    client.dispose();
    await stub.close();
  });

  test('服务端返回非 2xx 时归一化为 RelayException，错误信息携带状态码', () async {
    final stub = await _startStub(
      {
        '/register': {'error': 'boom'}
      },
      statusCodes: {'/register': 500},
    );
    final client = RelayClient(baseUrl: stub.baseUrl, deviceId: 'self');

    await expectLater(
      client.register(),
      throwsA(isA<RelayException>().having(
        (e) => e.message,
        'message',
        contains('500'),
      )),
    );

    client.dispose();
    await stub.close();
  });

  test('连接被拒绝（无监听端口）归一化为网络不可达 RelayException', () async {
    // 127.0.0.1:1 无服务监听，连接抛出 SocketException，由客户端归类为不可达。
    final client = RelayClient(
      baseUrl: 'http://127.0.0.1:1',
      deviceId: 'self',
    );

    await expectLater(
      client.register(),
      throwsA(isA<RelayException>().having(
        (e) => e.message,
        'message',
        contains('网络不可达'),
      )),
    );

    client.dispose();
  });

  test('服务端挂起不响应时按 requestTimeout 归一化为超时 RelayException', () async {
    final hung = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    // 接受连接但不回写、不关闭响应，触发本地请求超时。
    hung.listen((_) {});
    addTearDown(() => hung.close(force: true));

    final client = RelayClient(
      baseUrl: 'http://127.0.0.1:${hung.port}',
      deviceId: 'self',
      requestTimeout: const Duration(milliseconds: 120),
    );

    await expectLater(
      client.register(),
      throwsA(isA<RelayException>().having(
        (e) => e.message,
        'message',
        contains('超时'),
      )),
    );

    client.dispose();
  });
}
