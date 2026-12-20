import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

void main() {
  group('退避时长', () {
    test('首次重连返回初始值，随后增长并封顶上限', () {
      const initial = Duration(seconds: 1);
      const max = Duration(seconds: 10);
      expect(backoffDelay(0, initial, max, 2), initial);
      expect(backoffDelay(1, initial, max, 2), const Duration(seconds: 2));
      expect(backoffDelay(2, initial, max, 2), const Duration(seconds: 4));
      // 超过上限封顶。
      expect(backoffDelay(9, initial, max, 2), max);
    });

    test('attempt 为负或零时回落初始时长，不放大', () {
      const initial = Duration(seconds: 1);
      const max = Duration(seconds: 10);
      expect(backoffDelay(0, initial, max, 2), initial);
      expect(backoffDelay(-3, initial, max, 2), initial);
    });
  });

  group('回调装配', () {
    test('bindHandlers 不传的回调保持原值，传了才覆盖', () {
      final link = P2pTcpLink.client(host: '127.0.0.1', port: 1);
      expect(link.onFrame, isNull);
      expect(link.onStatus, isNull);

      void frame(Map<String, dynamic> _) {}
      void status(ConnectionStatus _) {}
      link.bindHandlers(onFrame: frame);
      expect(link.onFrame, same(frame));
      expect(link.onStatus, isNull);

      link.bindHandlers(onStatus: status);
      expect(link.onFrame, same(frame));
      expect(link.onStatus, same(status));
      link.dispose();
    });
  });

  group('本地回环链路', () {
    test('服务端监听与客户端建链后帧双向往返', () async {
      final serverFrames = <Map<String, dynamic>>[];
      final clientFrames = <Map<String, dynamic>>[];

      final server = P2pTcpLink.server(
        port: 0,
        onFrame: serverFrames.add,
      );
      await server.start();
      final port = server.boundPort!;

      final client = P2pTcpLink.client(
        host: InternetAddress.loopbackIPv4.host,
        port: port,
        onFrame: clientFrames.add,
      );
      await client.start();

      // 等待双向连接就绪。
      await Future.delayed(const Duration(milliseconds: 120));
      expect(client.status, ConnectionStatus.connected);

      await client.sendFrame({'kind': 'ping', 'seq': 1});
      await server.sendFrame({'kind': 'pong', 'seq': 1});
      await Future.delayed(const Duration(milliseconds: 120));

      expect(serverFrames, [
        {'kind': 'ping', 'seq': 1},
      ]);
      expect(clientFrames, [
        {'kind': 'pong', 'seq': 1},
      ]);

      await client.dispose();
      await server.dispose();
    });

    test('tcpLinkSender 出站帧信封携带本机 from', () async {
      final serverFrames = <Map<String, dynamic>>[];
      final server = P2pTcpLink.server(port: 0, onFrame: serverFrames.add);
      await server.start();

      final client = P2pTcpLink.client(
        host: InternetAddress.loopbackIPv4.host,
        port: server.boundPort!,
      );
      await client.start();
      await Future.delayed(const Duration(milliseconds: 120));

      await client.tcpLinkSender('client-id')(
          'peer', MeshMessageKind.capability, {
        'features': ['x']
      });
      await Future.delayed(const Duration(milliseconds: 120));

      expect(serverFrames.single['from'], 'client-id');
      expect(serverFrames.single['kind'], MeshMessageKind.capability);
      expect(serverFrames.single['payload'], {
        'features': ['x']
      });

      await client.dispose();
      await server.dispose();
    });

    test('未连接时 sendFrame 返回 false，不抛异常', () async {
      final link = P2pTcpLink.client(host: '127.0.0.1', port: 1);
      final ok = await link.sendFrame({'kind': 'ping'});
      expect(ok, isFalse);
      await link.dispose();
    });

    test('dispose 后状态回到 disconnected', () async {
      final server = P2pTcpLink.server(port: 0);
      await server.start();
      expect(server.status, ConnectionStatus.connected);
      await server.dispose();
      expect(server.status, ConnectionStatus.disconnected);
    });
  });
}
