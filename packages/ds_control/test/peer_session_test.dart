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
  });
}
