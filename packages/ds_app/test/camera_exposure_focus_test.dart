import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_ui/ds_ui.dart' show AppPlatformKind;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 记录 `setCameraControls` 下发的原生桥桩。
class _ControlsBridge {
  _ControlsBridge(this.channelName, {this.reply}) {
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

  Map<String, Object?>? get lastArgs {
    final hits = calls.where((e) => e.key == 'setCameraControls').toList();
    if (hits.isEmpty) return null;
    final args = hits.last.value;
    return args is Map ? args.cast<String, Object?>() : null;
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

  test('曝光 / 对焦设置往返：默认全自动、缺字段回落默认', () {
    const fresh = AppSettings();
    expect(fresh.cameraAutoExposure, isTrue);
    expect(fresh.cameraAutoFocus, isTrue);
    expect(fresh.cameraExposureMs, 15);
    expect(fresh.cameraFocusDip, 0);

    final legacy = AppSettings.fromJson(const {});
    expect(legacy.cameraAutoExposure, isTrue);
    expect(legacy.cameraFocusDip, 0);

    final round = AppSettings.fromJson(
      const AppSettings()
          .copyWith(
            cameraAutoExposure: false,
            cameraExposureMs: 40,
            cameraAutoFocus: false,
            cameraFocusDip: 2.5,
          )
          .toJson(),
    );
    expect(round.cameraAutoExposure, isFalse);
    expect(round.cameraExposureMs, 40);
    expect(round.cameraFocusDip, 2.5);
  });

  test('下发时把毫秒换算成纳秒，并带上自动标志', () async {
    final bridge = _ControlsBridge(
      'devicemesh/camera-controls',
      reply: (m, a) => {
        'success': true,
        'message': '曝光手动 15ms / 对焦自动',
        'data': {'applied': false},
      },
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
      settings:
          const AppSettings(cameraAutoExposure: false, cameraExposureMs: 15),
    );

    await repo.applyCameraControls();

    final args = bridge.lastArgs!;
    expect(args['autoExposure'], isFalse);
    expect(args['exposureNs'], 15000000);
    expect(args['autoFocus'], isTrue);
    expect(repo.cameraControlHint, '曝光手动 15ms / 对焦自动');
  });

  test('平台回 unsupported 时把原因原样透出，不显示成成功', () async {
    final bridge = _ControlsBridge(
      'devicemesh/camera-controls-unsupported',
      reply: (m, a) => {
        'success': false,
        'errorCode': 'unsupported',
        'message': 'Windows 端手动曝光/对焦尚未接入',
      },
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    await repo.applyCameraControls();

    expect(repo.cameraControlHint, 'Windows 端手动曝光/对焦尚未接入');
  });

  test('无桥接时留原因，不伪造成功', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    await repo.applyCameraControls();
    expect(repo.cameraControlHint, isNotEmpty);
  });

  test('改模式与数值会落盘并触发下发；越界值被夹住', () async {
    final bridge = _ControlsBridge('devicemesh/camera-controls-clamp');
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.setCameraAutoExposure(false);
    repo.setCameraExposureMs(0); // 夹到 1ms
    repo.setCameraAutoFocus(false);
    repo.setCameraFocusDip(-3); // 夹到 0
    await Future<void>.delayed(Duration.zero);

    expect(repo.settings.cameraAutoExposure, isFalse);
    expect(repo.settings.cameraExposureMs, 1);
    expect(repo.settings.cameraAutoFocus, isFalse);
    expect(repo.settings.cameraFocusDip, 0);

    repo.setCameraExposureMs(1000); // 夹到 200ms
    repo.setCameraFocusDip(99); // 夹到 10
    // 重复设置同值不下发。
    final before =
        bridge.calls.where((e) => e.key == 'setCameraControls').length;
    repo.setCameraExposureMs(200);
    await Future<void>.delayed(Duration.zero);

    expect(repo.settings.cameraExposureMs, 200);
    expect(repo.settings.cameraFocusDip, 10);
    expect(
      bridge.calls.where((e) => e.key == 'setCameraControls').length,
      before,
    );
  });

  testWidgets('Windows 平台也摆出曝光 / 对焦入口（硬件控制走 IAMCameraControl）', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final repo = MeshRepository(
      localDeviceId: 'pc',
      platform: AppPlatformKind.desktop,
    );
    addTearDown(repo.dispose);
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: const Locale('zh'),
      home: Scaffold(body: SettingsPage(repository: repo)),
    ));
    // 设置页内容较长，先滚到这一项再断言（不靠"刚好露出来"）。
    await tester.scrollUntilVisible(find.text('曝光自动'), 80,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('曝光自动'), findsOneWidget);
    expect(find.text('对焦自动'), findsOneWidget);
  });
}
