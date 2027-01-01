import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

  List<MapEntry<String, Object?>> get trayCalls =>
      calls.where((e) => e.key == 'setCloseToTray').toList();

  bool? get lastEnabled {
    if (trayCalls.isEmpty) return null;
    final args = trayCalls.last.value;
    if (args is! Map) return null;
    return args['enabled'] as bool?;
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

  test('改设置会把「关闭即收起」下发到原生（true / false 都发）', () async {
    final bridge = _Bridge('devicemesh/tray-close', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.updateSettings(repo.settings.copyWith(closeToTray: false));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isFalse);

    repo.updateSettings(repo.settings.copyWith(closeToTray: true));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isTrue);
    expect(bridge.trayCalls, hasLength(2));
  });

  test('bootstrapCloseToTray 按落盘设置同步一次，默认开', () async {
    final bridge = _Bridge('devicemesh/tray-boot', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.bootstrapCloseToTray();
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isTrue);
  });

  test('落盘设置是关时 bootstrap 下发 false', () async {
    final bridge = _Bridge('devicemesh/tray-boot-off', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
      settings: const AppSettings(closeToTray: false),
    );

    repo.bootstrapCloseToTray();
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isFalse);
  });

  test('无原生桥（桌面 Linux / 测试）时不抛异常，仅静默跳过', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.bootstrapCloseToTray();
    repo.updateSettings(repo.settings.copyWith(closeToTray: false));
    await Future<void>.delayed(Duration.zero);
    expect(repo.settings.closeToTray, isFalse);
  });
}
