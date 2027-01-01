import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一条来自 p1 的入站通知（appName 消息 / 标题提醒）。
Map<String, Object?> _notificationMessage({
  String from = 'p1',
  String appName = '消息',
  String title = '提醒',
  String body = '今晚八点开会',
  int timestamp = 1700000000000,
}) =>
    {
      'from': from,
      'kind': MeshMessageKind.notification,
      // 必须显式是 Map<String, dynamic>：仓库按该类型判 payload，
      // toJson() 回的是 Map<String, Object?>，否则会被当成空 payload 丢掉。
      'payload': Map<String, dynamic>.from(DeviceNotification(
        timestamp: timestamp,
        deviceId: from,
        appName: appName,
        title: title,
        body: body,
      ).toJson()),
    };

/// 只记录调用、按 [reply] 回值的原生桥桩（与 clipboard_sync_test 同构）。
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

  /// 最近一次 showLocalNotification 的入参。
  Map<Object?, Object?> get lastNotificationArgs {
    final entry = calls.lastWhere(
      (e) => e.key == 'showLocalNotification',
      orElse: () => const MapEntry<String, Object?>('none', null),
    );
    return entry.value is Map ? entry.value! as Map<Object?, Object?> : {};
  }

  List<String> get methods => calls.map((e) => e.key).toList();

  int get notificationCount =>
      calls.where((e) => e.key == 'showLocalNotification').length;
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
        displayName: '小明的手机',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

MeshRepository _repo(MethodChannel? bridge) {
  final repo = MeshRepository(
    localDeviceId: 'local',
    platformBridge: bridge,
  );
  repo.upsertPeer(
      PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
  // 读通知属于 full 档才有的权限，默认档位收不到通知帧。
  repo.applyPermissionLevel('p1', PermissionLevel.full);
  // 通知同步开关默认关闭（隐私优先），本机弹窗要先由用户打开。
  repo.updateSettings(repo.settings.copyWith(notifySync: true));
  return repo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('showLocalNotification：桥回 true 才为 true，入参带 title/body', () async {
    final bridge = _Bridge('devicemesh/notify-ok', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    expect(
      await repo.showLocalNotification(title: '微信', body: '晚上开会'),
      isTrue,
    );
    // updateSettings 会顺带同步自启动/剪贴板监听，这里只锁通知这一条。
    expect(bridge.methods, contains('showLocalNotification'));
    expect(bridge.lastNotificationArgs['title'], '微信');
    expect(bridge.lastNotificationArgs['body'], '晚上开会');
  });

  test('showLocalNotification：桥回 null 与无桥一律 false，不抛异常', () async {
    final bridge = _Bridge('devicemesh/notify-null', reply: (m, a) => null);
    expect(
      await _repo(bridge.channel)
          .showLocalNotification(title: '微信', body: '晚上开会'),
      isFalse,
    );
    expect(
      await _repo(null).showLocalNotification(title: '微信', body: '晚上开会'),
      isFalse,
    );
  });

  test('showLocalNotification：标题正文都空时不打扰原生', () async {
    final bridge = _Bridge('devicemesh/notify-empty', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    expect(await repo.showLocalNotification(title: '  ', body: ''), isFalse);
    expect(bridge.notificationCount, 0);
  });

  test('入站通知：title 带应用名与来源设备，body 拼接标题与正文', () async {
    final bridge = _Bridge('devicemesh/notify-inbound', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    repo.handleInboxMessage(_notificationMessage());
    await Future<void>.delayed(Duration.zero);

    expect(repo.notifications.single.title, '提醒');
    expect(bridge.notificationCount, 1);
    expect(bridge.lastNotificationArgs['title'], '消息 · 小明的手机');
    expect(bridge.lastNotificationArgs['body'], '提醒\n今晚八点开会');
  });

  test('入站通知：同一条 5 秒内只弹一次，换应用后重新弹', () async {
    final bridge = _Bridge('devicemesh/notify-dedup', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    repo.handleInboxMessage(_notificationMessage());
    repo.handleInboxMessage(_notificationMessage());
    repo.handleInboxMessage(_notificationMessage(appName: '短信', title: '验证码'));
    await Future<void>.delayed(Duration.zero);

    // 前两条同 key 合并，第三条换应用名字故重新弹。
    expect(bridge.notificationCount, 2);
    expect(bridge.lastNotificationArgs['title'], '短信 · 小明的手机');
    // 应用内列表也按同一条通知合并（重复推送不该堆两条），故 2 条。
    expect(repo.notifications.length, 2);
    expect(repo.notifications.first.appName, '短信');
  });

  test('入站通知：notifySync 关闭时只入库不弹窗', () async {
    final bridge = _Bridge('devicemesh/notify-off', reply: (m, a) => true);
    final repo = _repo(bridge.channel);
    repo.updateSettings(repo.settings.copyWith(notifySync: false));

    repo.handleInboxMessage(_notificationMessage());
    await Future<void>.delayed(Duration.zero);

    expect(repo.notifications.length, 1);
    expect(bridge.notificationCount, 0);
  });

  test('入站通知：无正文时 body 回落为标题，不显示空行', () async {
    final bridge = _Bridge('devicemesh/notify-nobody', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    repo.handleInboxMessage(_notificationMessage(body: '  '));
    await Future<void>.delayed(Duration.zero);

    expect(bridge.lastNotificationArgs['body'], '提醒');
  });

  test('入站通知：对端没给读通知权限时不入库也不弹窗', () async {
    final bridge = _Bridge('devicemesh/notify-denied', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    // 只给基础档：不含 readNotification，通知帧应被守卫拦下。
    repo.applyPermissionLevel('p1', PermissionLevel.basic);

    repo.handleInboxMessage(_notificationMessage());
    await Future<void>.delayed(Duration.zero);

    expect(repo.notifications, isEmpty);
    expect(bridge.notificationCount, 0);
  });

  test('滑动窗口限流：窗口内最多 6 条弹窗，超出的静默压制', () async {
    final bridge = _Bridge('devicemesh/notify-limit', reply: (m, a) => true);
    final repo = _repo(bridge.channel);

    // 10 个不同应用各推一条：全部入库，但弹窗只放行上限 6 条。
    for (var i = 0; i < 10; i++) {
      repo.handleInboxMessage(
          _notificationMessage(appName: '应用$i', title: '标题$i'));
    }
    await Future<void>.delayed(Duration.zero);

    expect(repo.notifications.length, 10);
    expect(bridge.notificationCount, 6);
  });

  test('滑动窗口限流：窗口过期后放开，并把压制的条数以「另有 N 条」补上', () async {
    final bridge =
        _Bridge('devicemesh/notify-limit-open', reply: (m, a) => true);
    final repo = _repo(bridge.channel)
      ..localNotificationWindowMs = 600000
      ..localNotificationWindowMax = 2;

    // 前两条正常弹，第三条被压制（窗口内已达上限）。
    repo.handleInboxMessage(_notificationMessage(appName: 'A', title: 'a1'));
    repo.handleInboxMessage(_notificationMessage(appName: 'B', title: 'b1'));
    repo.handleInboxMessage(_notificationMessage(appName: 'C', title: 'c1'));
    await Future<void>.delayed(Duration.zero);
    expect(bridge.notificationCount, 2);

    // 把窗口缩成 0：所有已记录时刻都算过期（`nowMs - stamp >= 0` 恒真），
    // 于是下一条必然放行——不用等真实时间，测试在并行跑时也不会抖。
    repo.localNotificationWindowMs = 0;
    repo.handleInboxMessage(_notificationMessage(appName: 'D', title: 'd1'));
    await Future<void>.delayed(Duration.zero);

    expect(bridge.notificationCount, 3);
    expect(
      bridge.lastNotificationArgs['body'].toString(),
      startsWith('另有 1 条通知'),
    );
  });
}
