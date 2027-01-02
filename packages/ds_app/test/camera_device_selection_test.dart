import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只记录调用、按 [reply] 回值的原生桥桩（同 echo_cancellation_test 写法）。
class _CameraBridge {
  _CameraBridge(this.channelName, {this.reply}) {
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

  List<MapEntry<String, Object?>> callsOf(String method) =>
      calls.where((e) => e.key == method).toList();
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

  group('CameraDeviceInfo 解析', () {
    test('裸列表与包装对象都能解析，脏条目丢弃', () {
      final wrapped = CameraDeviceInfo.parseList({
        'devices': [
          {'id': 'cam0', 'label': '后置摄像头（0）', 'facing': 'back'},
          {'id': '', 'label': '无名条目'},
          'notamap',
          {'label': '缺 id'},
          {'id': 'cam1', 'label': '外接', 'facing': 'external', 'active': true},
        ],
      });
      expect(wrapped, hasLength(2));
      expect(wrapped.map((e) => e.id), ['cam0', 'cam1']);
      expect(wrapped[1].active, isTrue);

      final bare = CameraDeviceInfo.parseList([
        {'id': 'usb', 'label': 'USB Camera'},
      ]);
      expect(bare.single.label, 'USB Camera');
      // 拿不到东西时必须是空列表，不能抛。
      expect(CameraDeviceInfo.parseList(null), isEmpty);
      expect(CameraDeviceInfo.parseList('nope'), isEmpty);
    });

    test('displayName 把朝向与使用中标记拼上', () {
      const plain = CameraDeviceInfo(id: 'a', label: 'USB Camera');
      expect(plain.displayName, 'USB Camera');
      const tagged = CameraDeviceInfo(
        id: 'b',
        label: '前置摄像头（1）',
        facing: 'front',
        active: true,
      );
      expect(tagged.displayName, '前置摄像头（1） · 前置 / 使用中');
    });

    test('toJson / fromJson 往返不丢字段', () {
      const info = CameraDeviceInfo(
        id: 'id-1',
        label: '设备',
        facing: 'external',
        active: true,
      );
      final round = CameraDeviceInfo.fromJson(info.toJson());
      expect(round.id, 'id-1');
      expect(round.label, '设备');
      expect(round.facing, 'external');
      expect(round.active, isTrue);
      // 缺字段回落空串 / false，不抛。
      final empty = CameraDeviceInfo.fromJson(const {});
      expect(empty.id, isEmpty);
      expect(empty.active, isFalse);
    });
  });

  test('设置往返：cameraDevice 缺字段回落空串，选了能存住', () {
    expect(const AppSettings().cameraDevice, isEmpty);
    expect(AppSettings.fromJson(const {}).cameraDevice, isEmpty);
    final json =
        const AppSettings().copyWith(cameraDevice: 'USB Camera').toJson();
    expect(AppSettings.fromJson(json).cameraDevice, 'USB Camera');
  });

  test('刷新摄像头清单：解析回包、按已选标记 active', () async {
    final bridge = _CameraBridge(
      'devicemesh/camera-list',
      reply: (method, args) => method == 'listCameras'
          ? {
              'devices': [
                {'id': 'cam0', 'label': '后置摄像头（0）', 'facing': 'back'},
                {'id': 'cam1', 'label': '外接摄像头（2）', 'facing': 'external'},
              ],
              'ok': true,
              'detail': '',
            }
          : null,
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
      settings: const AppSettings(cameraDevice: 'cam1'),
    );

    await repo.refreshCameraDevices();

    expect(repo.cameraDevices.map((e) => e.id), ['cam0', 'cam1']);
    expect(repo.cameraDevices[1].active, isTrue);
    expect(repo.cameraDevices[0].active, isFalse);
    expect(repo.cameraDeviceHint, isEmpty);
    expect(bridge.callsOf('listCameras'), hasLength(1));
  });

  test('原生没实现 / 抛错时置空并留原因，不伪造清单', () async {
    // reply 返回 null = 桥接未实现（PlatformException 之外的常见形态）。
    final bridge =
        _CameraBridge('devicemesh/camera-none', reply: (m, a) => null);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );
    await repo.refreshCameraDevices();
    expect(repo.cameraDevices, isEmpty);
    expect(repo.cameraDeviceHint, isNotEmpty);

    // 原生回了空列表 + detail：原因取原生给的，不被覆盖。
    final empty = _CameraBridge(
      'devicemesh/camera-empty',
      reply: (m, a) => {
        'devices': <Object?>[],
        'ok': true,
        'detail': '未检测到摄像头',
      },
    );
    final repo2 = MeshRepository(
      localDeviceId: 'local',
      platformBridge: empty.channel,
    );
    await repo2.refreshCameraDevices();
    expect(repo2.cameraDevices, isEmpty);
    expect(repo2.cameraDeviceHint, '未检测到摄像头');

    // 无桥接（桌面测试环境）不能抛。
    final bare = MeshRepository(localDeviceId: 'local');
    await bare.refreshCameraDevices();
    expect(bare.cameraDevices, isEmpty);
  });

  test('选定摄像头写进设置并记审计，选回默认也记', () async {
    final bridge = _CameraBridge(
      'devicemesh/camera-select',
      reply: (m, a) => m == 'listCameras'
          ? {
              'devices': [
                {'id': 'cam0', 'label': '后置摄像头（0）'},
              ],
            }
          : null,
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );
    await repo.refreshCameraDevices();

    repo.setCameraDevice('cam0');
    expect(repo.settings.cameraDevice, 'cam0');
    expect(repo.audits.first.action, 'capture.cameraDevice');
    expect(repo.audits.first.summary, contains('后置摄像头（0）'));

    // 重复设置同一个不该再记一条。
    final before = repo.audits.length;
    repo.setCameraDevice('cam0');
    expect(repo.audits.length, before);

    repo.setCameraDevice('');
    expect(repo.settings.cameraDevice, isEmpty);
    expect(repo.audits.first.summary, contains('默认'));
  });
}
