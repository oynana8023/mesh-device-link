import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

class _StubChannel extends ControlChannel {
  final List<Map<String, dynamic>> sent = [];

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'kind': kind, 'payload': payload});
  }
}

class _FakeMessenger implements BinaryMessenger {
  final Map<String, MessageHandler> _handlers = {};

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    callback?.call(data);
  }

  @override
  Future<ByteData?> send(String channel, ByteData? message) async {
    final handler = _handlers[channel];
    if (handler == null) return null;
    return handler(message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (handler == null) {
      _handlers.remove(channel);
    } else {
      _handlers[channel] = handler;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('openLocalPath：把路径原样交给原生，回 true/false 如实透出', () async {
    const channelName = 'devicemesh/open-path';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final recorded = <Map<String, Object?>>[];
    var nativeReply = true;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      recorded.add({
        'method': call.method,
        'args': (call.arguments as Map?)?.cast<String, Object?>() ?? {},
      });
      return const StandardMethodCodec().encodeSuccessEnvelope(nativeReply);
    });

    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      platformBridge: bridge,
    );

    expect(await repo.openLocalPath('/tmp/mesh_inbox/a.txt'), isTrue);
    expect(recorded.single['method'], 'openPath');
    expect((recorded.single['args'] as Map)['path'], '/tmp/mesh_inbox/a.txt');

    nativeReply = false;
    expect(await repo.openLocalPath('/tmp/mesh_inbox/b.txt'), isFalse);

    // 空路径不进原生（Android 上 "" 会被当成相对路径，可能打开工作目录）。
    expect(await repo.openLocalPath(''), isFalse);
    expect(recorded, hasLength(2));

    repo.dispose();
  });

  test('openLocalPath：无桥 / 原生不回值一律 false', () async {
    final bare = MeshRepository(localDeviceId: 'local');
    expect(await bare.openLocalPath('/tmp/a.txt'), isFalse);
    bare.dispose();

    const channelName = 'devicemesh/open-path-silent';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    messenger.setMockMessageHandler(channelName, (message) async => null);
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      platformBridge: bridge,
    );
    expect(await repo.openLocalPath('/tmp/a.txt'), isFalse);
    repo.dispose();
  });
}
