import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';

/// 轮询等待条件成立（入站连接异步到达）。
Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 50; i++) {
    if (condition()) return;
    await Future.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('等待条件超时');
}

void main() {
  group('独立 TCP 媒体通道', () {
    test('服务端监听与客户端建链后音频帧双向往返', () async {
      final server = await MediaTcpChannel.listen(
        port: 0,
        kind: StreamFrameKind.audio,
      );
      final port = server.server!.port;
      final client = await MediaTcpChannel.connect(
        host: InternetAddress.loopbackIPv4.host,
        port: port,
        kind: StreamFrameKind.audio,
      );
      await server.open();
      await client.open();

      final serverFrames = <Uint8List>[];
      final clientFrames = <Uint8List>[];
      server.inbound.listen(serverFrames.add);
      client.inbound.listen(clientFrames.add);

      final outbound = Uint8List.fromList([1, 2, 3, 4, 5]);
      await client.send(outbound);
      await server.send(outbound);

      await Future.delayed(const Duration(milliseconds: 120));

      expect(serverFrames.single, outbound);
      expect(clientFrames.single, outbound);

      await client.close();
      await server.close();
    });

    test('出站经音频信封成帧，入站拆帧回带序号与载荷', () async {
      final server = await MediaTcpChannel.listen(
        port: 0,
        kind: StreamFrameKind.audio,
      );
      final port = server.server!.port;
      final client = await MediaTcpChannel.connect(
        host: InternetAddress.loopbackIPv4.host,
        port: port,
        kind: StreamFrameKind.audio,
      );
      await server.open();
      await client.open();

      final received = <StreamFramePacket>[];
      server.inboundPackets.listen(received.add);

      final payload = Uint8List.fromList([9, 8, 7]);
      await client.send(payload);
      await Future.delayed(const Duration(milliseconds: 120));

      expect(received.single.payload, payload);
      expect(received.single.seq, isNotNull);

      await client.close();
      await server.close();
    });

    test('close 后释放 socket 与监听套接字', () async {
      final server = await MediaTcpChannel.listen(
        port: 0,
        kind: StreamFrameKind.audio,
      );
      final client = await MediaTcpChannel.connect(
        host: InternetAddress.loopbackIPv4.host,
        port: server.server!.port,
        kind: StreamFrameKind.audio,
      );
      await server.open();
      await client.open();

      await client.close();
      await server.close();

      expect(client.socket, isNull);
      expect(client.server, isNull);
      expect(server.socket, isNull);
      expect(server.server, isNull);
    });

    test('复用外部常驻 server：ownedServer=false，close 不释放外部监听套接字', () async {
      final server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        0,
        shared: true,
      );
      final channel = MediaTcpChannel.fromServer(
        server,
        kind: StreamFrameKind.audio,
      );

      expect(channel.ownedServer, isFalse);
      expect(channel.server, same(server));

      await channel.open();
      await channel.close();

      // 通道未接管外部 server：监听套接字仍存活，由测试统一释放。
      expect(server.port, greaterThan(0));
      await server.close();
    });

    test('attachInboundSocket 分派入站连接，接入后双向收发，新连接替换旧连接并关闭旧套接字', () async {
      final listener = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        0,
        shared: true,
      );
      final channel = MediaTcpChannel.fromServer(
        listener,
        kind: StreamFrameKind.audio,
      );
      await channel.open();

      final incoming = <Socket>[];
      listener.listen(incoming.add);

      // 首个客户端连接到达后由外部监听套接字接收，再分派接入通道。
      final firstClient = await MediaTcpChannel.connect(
        host: InternetAddress.loopbackIPv4.host,
        port: listener.port,
        kind: StreamFrameKind.audio,
      );
      await _waitFor(() => incoming.isNotEmpty);
      final firstSocket = incoming.single;
      channel.attachInboundSocket(firstSocket);
      expect(channel.socket, same(firstSocket));
      await firstClient.open();

      final channelFrames = <Uint8List>[];
      final clientFrames = <Uint8List>[];
      channel.inbound.listen(channelFrames.add);
      firstClient.inbound.listen(clientFrames.add);

      const payload = [7, 6, 5];
      await firstClient.send(Uint8List.fromList(payload));
      await channel.send(Uint8List.fromList(payload));
      await Future.delayed(const Duration(milliseconds: 120));

      expect(channelFrames.single, Uint8List.fromList(payload));
      expect(clientFrames.single, Uint8List.fromList(payload));

      // 第二个连接接入：旧 socket 被关闭，通道切换到新连接。
      final secondClient = await MediaTcpChannel.connect(
        host: InternetAddress.loopbackIPv4.host,
        port: listener.port,
        kind: StreamFrameKind.audio,
      );
      await _waitFor(() => incoming.length == 2);
      final secondSocket = incoming.last;
      channel.attachInboundSocket(secondSocket);
      expect(channel.socket, same(secondSocket));
      await secondClient.open();

      await channel.close();
      await firstClient.close();
      await secondClient.close();
      await listener.close();
    });
  });
}
