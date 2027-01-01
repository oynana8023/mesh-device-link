import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

PeerDevice _peer(
  String id, {
  PermissionSet? permissions,
  bool online = true,
}) =>
    PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: online,
      permissions: permissions ?? PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 只记录调用、按 [reply] 回值的原生桥桩。
class _Bridge {
  _Bridge(this.channelName, {this.reply}) {
    _messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    channel =
        MethodChannel(channelName, const StandardMethodCodec(), _messenger);
    _messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      calls.add(MapEntry(call.method, call.arguments));
      final value = reply?.call(call.method, call.arguments);
      if (value == null) return null;
      return const StandardMethodCodec().encodeSuccessEnvelope(value);
    });
  }

  final String channelName;
  final Object? Function(String method, Object? args)? reply;
  late final TestDefaultBinaryMessenger _messenger;
  late final MethodChannel channel;
  final List<MapEntry<String, Object?>> calls = [];

  List<String> get methods => calls.map((e) => e.key).toList();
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
    final reply = await handler(message);
    return reply;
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

class _StubControlChannel extends ControlChannel {
  _StubControlChannel(this._reply);

  final CommandReceipt Function() _reply;
  final List<Map<String, Object?>> sent = [];

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async {
    sent.add({'command': command.name, 'to': peerId, ...args});
    return _reply();
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'to': peerId, 'kind': kind, 'payload': payload});
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('writeLocalClipboard：原生回 true 才返回 true，空文本与无桥直接 false', () async {
    final bridge = _Bridge('devicemesh/clip-write-ok', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: bridge.channel,
    );

    expect(await repo.writeLocalClipboard('hello'), isTrue);
    final call = bridge.calls.single;
    expect(call.key, 'setClipboard');
    expect((call.value as Map)['text'], 'hello');

    // 空文本不进原生（清了剪贴板对用户是破坏性操作，不能顺手做）。
    expect(await repo.writeLocalClipboard(''), isFalse);
    expect(bridge.calls, hasLength(1));

    final bare = MeshRepository(localDeviceId: 'local');
    expect(await bare.writeLocalClipboard('hello'), isFalse);
    repo.dispose();
    bare.dispose();
  });

  test('writeLocalClipboard：原生回 false / 不回值都当成失败，不假报成功', () async {
    final denied =
        _Bridge('devicemesh/clip-write-deny', reply: (m, a) => false);
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: denied.channel,
    );
    expect(await repo.writeLocalClipboard('hello'), isFalse);
    repo.dispose();

    final silent = _Bridge('devicemesh/clip-write-silent');
    final repo2 = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: silent.channel,
    );
    expect(await repo2.writeLocalClipboard('hello'), isFalse);
    repo2.dispose();
  });

  test('handleNativeClipboardChanged：开关开才推、同文本去重、无权限对端不推', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      settings: const AppSettings(clipboardSync: true),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.applyPermissionLevel('p1', PermissionLevel.full);
    // 只授查看的对端不该收到剪贴板内容。
    repo.upsertPeer(
        PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));

    repo.handleNativeClipboardChanged({'text': 'first copy', 'timestamp': 1});
    await Future<void>.delayed(Duration.zero);
    final first = control.sent
        .where((e) => e['kind'] == MeshMessageKind.clipboard)
        .toList();
    expect(first, hasLength(1));
    final payload = (first.single['payload'] as Map).cast<String, Object?>();
    expect(payload['text'], 'first copy');
    expect(payload['deviceId'], 'local');
    expect(first.single['to'], 'p1');

    // 同一条内容再报一次（监听线程抖动 / 我们自己写回）：不再推。
    repo.handleNativeClipboardChanged({'text': 'first copy', 'timestamp': 2});
    await Future<void>.delayed(Duration.zero);
    expect(
      control.sent.where((e) => e['kind'] == MeshMessageKind.clipboard),
      hasLength(1),
    );

    // 空白内容不推。
    repo.handleNativeClipboardChanged({'text': '   '});
    await Future<void>.delayed(Duration.zero);
    expect(
      control.sent.where((e) => e['kind'] == MeshMessageKind.clipboard),
      hasLength(1),
    );

    // 开关关闭后一切不推。
    final offControl = _StubControlChannel(() => CommandReceipt.ok());
    final offRepo = MeshRepository(
      localDeviceId: 'local',
      channel: offControl,
      settings: const AppSettings(clipboardSync: false),
    );
    offRepo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    offRepo.applyPermissionLevel('p1', PermissionLevel.full);
    offRepo.handleNativeClipboardChanged({'text': 'second copy'});
    await Future<void>.delayed(Duration.zero);
    expect(offControl.sent, isEmpty);

    repo.dispose();
    offRepo.dispose();
  });

  test('入站剪贴板写进本机剪贴板，且不会被监听当成新复制反弹回去', () async {
    final bridge =
        _Bridge('devicemesh/clip-inbound-write', reply: (m, a) => true);
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: bridge.channel,
      settings: const AppSettings(clipboardSync: true),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.applyPermissionLevel('p1', PermissionLevel.full);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.clipboard,
      'payload': const ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'p1',
        kind: ClipboardKind.text,
        text: 'from peer',
      ).toJson(),
    });
    await Future<void>.delayed(Duration.zero);

    expect(repo.clipboard.single.text, 'from peer');
    final write = bridge.calls.single;
    expect(write.key, 'setClipboard');
    expect((write.value as Map)['text'], 'from peer');

    // 原生随后报"剪贴板变了"（其实就是我们刚写的）：不再推回去。
    repo.handleNativeClipboardChanged({'text': 'from peer'});
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.where((e) => e['kind'] == MeshMessageKind.clipboard),
        isEmpty);

    repo.dispose();
  });

  test('开关关闭时不写本机剪贴板，只入库', () async {
    final bridge =
        _Bridge('devicemesh/clip-inbound-off', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: bridge.channel,
      settings: const AppSettings(clipboardSync: false),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.applyPermissionLevel('p1', PermissionLevel.full);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.clipboard,
      'payload': const ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'p1',
        kind: ClipboardKind.text,
        text: 'quiet',
      ).toJson(),
    });
    await Future<void>.delayed(Duration.zero);

    expect(repo.clipboard.single.text, 'quiet');
    expect(bridge.methods, isNot(contains('setClipboard')));
    repo.dispose();
  });

  test('bootstrapClipboardSync 与设置变更都会调 clipboardWatch，参数跟开关走', () async {
    final bridge = _Bridge('devicemesh/clip-watch', reply: (m, a) => null);
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: bridge.channel,
      settings: const AppSettings(clipboardSync: true),
    );

    repo.bootstrapClipboardSync();
    await Future<void>.delayed(Duration.zero);
    expect(bridge.methods, contains('clipboardWatch'));
    expect((bridge.calls.last.value as Map)['enabled'], isTrue);

    repo.updateSettings(const AppSettings(clipboardSync: false));
    await Future<void>.delayed(Duration.zero);
    // updateSettings 还会顺带下发托盘行为，按方法名筛出 clipboardWatch 再断言。
    final watchCalls =
        bridge.calls.where((e) => e.key == 'clipboardWatch').toList();
    expect((watchCalls.last.value as Map)['enabled'], isFalse);
    expect(bridge.methods.where((m) => m == 'clipboardWatch'), hasLength(2));

    repo.dispose();
  });
}
