import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:material_ui/material_ui.dart';

class _StubChannel extends ControlChannel {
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
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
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

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

MeshRepository _repo({MethodChannel? bridge}) {
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: _StubChannel(),
    platformBridge: bridge,
  );
  repo.upsertPeer(PeerSession(
    device: _peer('p1'),
    status: ConnectionStatus.connected,
  ));
  repo.selectPeer('p1');
  repo.upsertTransfer(FileTransferTask(
    taskId: 'rx-1',
    name: 'photo.jpg',
    remotePath: '/inbox/photo.jpg',
    direction: TransferDirection.download,
    status: TransferStatus.done,
    totalBytes: 10,
    transferredBytes: 10,
  ));
  return repo;
}

Widget _app(Widget home) => MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: home,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('收到的文件带「打开」，点了交给原生打开', (tester) async {
    final calls = <Map<String, Object?>>[];
    const channelName = 'devicemesh/open-path-ui';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      calls.add({
        'method': call.method,
        ...?(call.arguments as Map?)?.cast<String, Object?>()
      });
      return const StandardMethodCodec().encodeSuccessEnvelope(true);
    });

    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(repository: _repo(bridge: bridge)),
    )));
    await _settle(tester);

    expect(find.text('打开'), findsOneWidget);
    await tester.tap(find.text('打开'));
    await _settle(tester);

    expect(calls.single['method'], 'openPath');
    expect(calls.single['path'], '/inbox/photo.jpg');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('原生打不开时如实提示，不假装已打开', (tester) async {
    const channelName = 'devicemesh/open-path-ui-fail';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    messenger.setMockMessageHandler(
        channelName,
        (message) async =>
            const StandardMethodCodec().encodeSuccessEnvelope(false));

    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(Scaffold(
      body: FilesPage(repository: _repo(bridge: bridge)),
    )));
    await _settle(tester);

    await tester.tap(find.text('打开'));
    await _settle(tester);

    expect(find.textContaining('没有能打开它的应用'), findsOneWidget);
  });
}
