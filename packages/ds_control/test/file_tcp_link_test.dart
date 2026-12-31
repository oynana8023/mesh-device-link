import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一条回环链路：服务端 accept 一条，客户端主动连。
Future<(FileTcpLink client, FileTcpLink server, ServerSocket listener)> _pair(
    {int maxFrameBytes = 4 * 1024 * 1024}) async {
  final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = listener.first.then(
      (socket) => FileTcpLink.fromSocket(socket, maxFrameBytes: maxFrameBytes));
  final client = await FileTcpLink.connect(
    host: '127.0.0.1',
    port: listener.port,
    maxFrameBytes: maxFrameBytes,
  );
  final server = await accepted;
  return (client, server, listener);
}

void main() {
  group('FileTcpLink', () {
    test('单帧往返：字节完全一致，长度前缀被剥掉', () async {
      final (client, server, listener) = await _pair();
      addTearDown(() async {
        await client.close();
        await server.close();
        await listener.close();
      });

      final frame =
          Uint8List.fromList(List<int>.generate(70000, (i) => i & 0xFF));
      final received = server.frames.first;
      await client.sendFrame(frame);
      final got = await received.timeout(const Duration(seconds: 5));

      expect(got.length, frame.length);
      expect(got, frame);
    });

    test('连续多帧（含粘包）：按帧边界拆开，顺序不乱', () async {
      final (client, server, listener) = await _pair();
      addTearDown(() async {
        await client.close();
        await server.close();
        await listener.close();
      });

      final frames = [
        for (var i = 0; i < 5; i++)
          Uint8List.fromList(List<int>.filled(1000 + i, i)),
      ];
      final got = <Uint8List>[];
      final done = Completer<void>();
      final sub = server.frames.listen((f) {
        got.add(f);
        if (got.length == frames.length && !done.isCompleted) done.complete();
      });
      addTearDown(sub.cancel);

      // 不等待逐帧 flush，故意让多帧挤进同一次读，考验半包 / 粘包处理。
      for (final f in frames) {
        await client.sendFrame(f);
      }
      await done.future.timeout(const Duration(seconds: 5));

      expect(got.length, frames.length);
      for (var i = 0; i < frames.length; i++) {
        expect(got[i], frames[i], reason: '第 $i 帧不一致');
      }
    });

    test('超长帧在发送侧就被挡下，不写进链路', () async {
      final (client, server, listener) = await _pair(maxFrameBytes: 1024);
      addTearDown(() async {
        await client.close();
        await server.close();
        await listener.close();
      });

      expect(
        () => client.sendFrame(Uint8List(2048)),
        throwsA(isA<StateError>()),
      );
      expect(
          () => client.sendFrame(Uint8List(0)), throwsA(isA<ArgumentError>()));
    });

    test('空帧与已关闭链路拒绝发送', () async {
      final (client, server, listener) = await _pair();
      addTearDown(() async {
        await server.close();
        await listener.close();
      });
      await client.close();
      expect(client.isClosed, isTrue);
      expect(
        () => client.sendFrame(Uint8List(8)),
        throwsA(isA<StateError>()),
      );
    });

    test('对端连接不上：connect 抛错而不是挂住', () async {
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = listener.port;
      await listener.close();
      await expectLater(
        FileTcpLink.connect(
            host: '127.0.0.1', port: port, timeout: const Duration(seconds: 1)),
        throwsA(isA<SocketException>()),
      );
    });
  });
}
