import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只记录调用、按 [reply] 回值的原生桥桩。
class _EchoBridge {
  _EchoBridge(this.channelName, {this.reply}) {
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

  List<MapEntry<String, Object?>> get echoCalls =>
      calls.where((e) => e.key == 'setEchoCancellation').toList();

  /// 最近一次下发的开关值；没下发过返回 null。
  bool? get lastEnabled {
    if (echoCalls.isEmpty) return null;
    final args = echoCalls.last.value;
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

  test('启动同步默认下发「开」', () async {
    final bridge = _EchoBridge('devicemesh/echo-boot', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.bootstrapEchoCancellation();
    await Future<void>.delayed(Duration.zero);

    expect(bridge.lastEnabled, isTrue);
  });

  test('落盘是「关」时启动同步下发关，不是无脑开', () async {
    final bridge =
        _EchoBridge('devicemesh/echo-boot-off', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
      settings: const AppSettings(echoCancellation: false),
    );

    repo.bootstrapEchoCancellation();
    await Future<void>.delayed(Duration.zero);

    expect(bridge.lastEnabled, isFalse);
  });

  test('设置里切换开关会立刻下发到原生', () async {
    final bridge = _EchoBridge('devicemesh/echo-toggle', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.updateSettings(repo.settings.copyWith(echoCancellation: false));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isFalse);
    expect(repo.settings.echoCancellation, isFalse);

    repo.updateSettings(repo.settings.copyWith(echoCancellation: true));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.lastEnabled, isTrue);
    expect(bridge.echoCalls, hasLength(2));
  });

  test('设置往返：缺字段回落默认开，改了能存住', () {
    const fresh = AppSettings();
    expect(fresh.echoCancellation, isTrue);
    expect(fresh.copyWith(echoCancellation: false).echoCancellation, isFalse);
    // 旧版本落盘的 JSON 里没有这个键，不允许因此变成关。
    final legacy = AppSettings.fromJson(const {});
    expect(legacy.echoCancellation, isTrue);
    final round =
        AppSettings.fromJson(fresh.copyWith(echoCancellation: false).toJson());
    expect(round.echoCancellation, isFalse);
  });
}
