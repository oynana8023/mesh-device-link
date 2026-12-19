import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

PeerDevice _device({required bool online}) => PeerDevice(
      deviceId: 'p1',
      info: const DeviceInfo(
        deviceId: 'p1',
        displayName: '手机',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: online,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.relay,
    );

void main() {
  group('PeerSession 在线判定（会话聚合层）', () {
    test('设备离线时任何状态均不在线', () {
      for (final status in ConnectionStatus.values) {
        final session =
            PeerSession(device: _device(online: false), status: status);
        expect(session.online, false, reason: 'status=$status');
      }
    });

    test('设备在线：connected / relay 视为在线，connecting / disconnected 不在线', () {
      expect(
          PeerSession(
                  device: _device(online: true),
                  status: ConnectionStatus.connected)
              .online,
          true);
      expect(
          PeerSession(
                  device: _device(online: true), status: ConnectionStatus.relay)
              .online,
          true);
      expect(
          PeerSession(
                  device: _device(online: true),
                  status: ConnectionStatus.connecting)
              .online,
          false);
      expect(
          PeerSession(
                  device: _device(online: true),
                  status: ConnectionStatus.disconnected)
              .online,
          false);
    });
  });

  group('PeerSession 序列化往返与兜底', () {
    test('设备 / 状态 / 能力往返保持', () {
      final session = PeerSession(
        device: _device(online: true),
        capability: const DeviceCapability(),
        status: ConnectionStatus.relay,
      );
      final restored = PeerSession.fromJson(session.toJson());
      expect(restored.device.deviceId, 'p1');
      expect(restored.status, ConnectionStatus.relay);
      expect(restored.capability, isNotNull);
    });

    test('脏 JSON 缺设备字段回落兜底会话，不抛异常', () {
      final session = PeerSession.fromJson(const <String, dynamic>{
        'status': 'bogus',
      });
      expect(session.device.deviceId, '');
      expect(session.status, ConnectionStatus.disconnected);
      expect(session.online, false);
    });

    test('脏 capability / peripheral 非 Map 回落 null，不抛异常', () {
      final session = PeerSession.fromJson(const <String, dynamic>{
        'device': {
          'deviceId': 'p1',
          'info': {'deviceId': 'p1', 'displayName': 'x', 'type': 'android'},
          'online': true,
        },
        'capability': 'not-a-map',
        'peripheral': 42,
      });
      expect(session.capability, isNull);
      expect(session.peripheral, isNull);
    });

    test('lastHeartbeatAt 负值 / 非数字回落 null', () {
      final base = {
        'device': {'deviceId': 'p1'}
      };
      expect(
        PeerSession.fromJson({...base, 'lastHeartbeatAt': -5}).lastHeartbeatAt,
        isNull,
      );
      expect(
        PeerSession.fromJson({...base, 'lastHeartbeatAt': 'abc'})
            .lastHeartbeatAt,
        isNull,
      );
    });

    test('copyWith 部分覆盖保留其余字段，online 翻位生效', () {
      final session = PeerSession(
        device: _device(online: false),
        capability: const DeviceCapability(),
        status: ConnectionStatus.connected,
      );

      final updated = session.copyWith(status: ConnectionStatus.relay);
      expect(updated.status, ConnectionStatus.relay);
      expect(updated.capability, isNotNull);
      expect(updated.device.deviceId, 'p1');

      final flipped = updated.copyWith(online: true);
      expect(flipped.device.online, isTrue);
      expect(flipped.online, isTrue);
    });
  });
}
