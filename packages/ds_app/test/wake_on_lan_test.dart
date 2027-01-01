import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MAC 解析', () {
    test('认冒号、横线、无分隔、点分与大写', () {
      for (final raw in <String>[
        '00:E0:4C:AD:45:FB',
        '00-E0-4C-AD-45-FB',
        '00E04CAD45FB',
        '00e0.4cad.45fb',
        '00 E0 4C AD 45 FB',
      ]) {
        expect(MacAddress.tryParse(raw)?.canonical, '00:e0:4c:ad:45:fb',
            reason: raw);
      }
    });

    test('长度不对、非十六进制、全 0、组播位一律拒绝', () {
      expect(MacAddress.tryParse('00:E0:4C:AD:45'), isNull);
      expect(MacAddress.tryParse('00:E0:4C:AD:45:ZZ'), isNull);
      expect(MacAddress.tryParse('00:00:00:00:00:00'), isNull);
      expect(MacAddress.tryParse('01:E0:4C:AD:45:FB'), isNull);
      expect(MacAddress.tryParse(null), isNull);
      expect(MacAddress.tryParse(''), isNull);
    });

    test('相等按字节比，不按字符串形态', () {
      expect(MacAddress.tryParse('00-E0-4C-AD-45-FB'),
          MacAddress.tryParse('00e04cad45fb'));
      ;
      expect(
          MacAddress.tryParse('00-E0-4C-AD-45-FB') ==
              MacAddress.tryParse('00-E0-4C-AD-45-FC'),
          isFalse);
    });
  });

  group('魔术包', () {
    final mac = MacAddress.tryParse('00:E0:4C:AD:45:FB')!;

    test('6 个 0xFF + MAC 重复 16 次 = 102 字节', () {
      final packet = buildMagicPacket(mac);
      expect(packet.length, 102);
      expect(packet.sublist(0, 6), List<int>.filled(6, 0xff));
      ;
      for (var i = 0; i < 16; i++) {
        expect(packet.sublist(6 + i * 6, 12 + i * 6), mac.bytes);
      }
    });

    test('带 SecureOn 密码时接 6 字节在末尾', () {
      final packet =
          buildMagicPacket(mac, secureOnPassword: <int>[1, 2, 3, 4, 5, 6]);
      expect(packet.length, 108);
      expect(packet.sublist(102), <int>[1, 2, 3, 4, 5, 6]);
    });

    test('密码长度不是 6 就不拼（固件不认半截密码）', () {
      expect(
          buildMagicPacket(mac, secureOnPassword: <int>[1, 2, 3]).length, 102);
    });
  });

  group('定向广播推导', () {
    test('按 /24 推广播地址', () {
      expect(directedBroadcastFrom('192.168.1.37'), '192.168.1.255');
      expect(directedBroadcastFrom('10.0.5.9'), '10.0.5.255');
    });

    test('非法或非 IPv4 一律 null，不乱发', () {
      expect(directedBroadcastFrom(null), isNull);
      expect(directedBroadcastFrom(''), isNull);
      expect(directedBroadcastFrom('not-an-ip'), isNull);
      expect(directedBroadcastFrom('fe80::1'), isNull);
    });
  });

  group('发送', () {
    final mac = MacAddress.tryParse('00:E0:4C:AD:45:FB')!;

    test('每个地址连发 repeat 次，端口默认 9', () async {
      final sent = <String>[];
      final ports = <int>[];
      final service = WakeOnLanService(
        repeat: 3,
        interval: Duration.zero,
        sender: (address, port, payload) async {
          sent.add(address);
          ports.add(port);
          expect(payload.length, 102);
        },
      );
      final result = await service.wake(
        mac: mac,
        addresses: const <String>['255.255.255.255', '192.168.1.255'],
      );
      expect(result.ok, isTrue);
      expect(result.sent, 6);
      expect(sent.where((a) => a == '255.255.255.255').length, 3);
      expect(sent.where((a) => a == '192.168.1.255').length, 3);
      expect(ports.every((p) => p == 9), isTrue);
      expect(result.addresses, <String>['255.255.255.255', '192.168.1.255']);
    });

    test('地址去重、丢掉非法地址', () async {
      final sent = <String>[];
      final service = WakeOnLanService(
        repeat: 1,
        interval: Duration.zero,
        sender: (address, port, payload) async => sent.add(address),
      );
      final result = await service.wake(
        mac: mac,
        addresses: const <String>[
          '255.255.255.255',
          '255.255.255.255',
          'not-an-ip',
          '',
        ],
      );
      expect(result.sent, 1);
      expect(sent, <String>['255.255.255.255']);
    });

    test('一个合法地址都没有时明确失败，不瞎发', () async {
      var called = false;
      final service = WakeOnLanService(
        sender: (address, port, payload) async => called = true,
      );
      final result = await service.wake(mac: mac, addresses: const ['x']);
      expect(result.ok, isFalse);
      expect(result.error, 'no-target');
      expect(called, isFalse);
    });

    test('全部发送都抛异常时返回失败并带上原因', () async {
      final service = WakeOnLanService(
        repeat: 2,
        interval: Duration.zero,
        sender: (address, port, payload) async =>
            throw const SocketException('broadcast denied'),
      );
      final result =
          await service.wake(mac: mac, addresses: const ['255.255.255.255']);
      expect(result.ok, isFalse);
      expect(result.sent, 0);
      expect(result.error, contains('SocketException'));
    });

    test('部分地址失败但发出去过就算成功（次数如实）', () async {
      final service = WakeOnLanService(
        repeat: 1,
        interval: Duration.zero,
        sender: (address, port, payload) async {
          if (address.startsWith('192.168')) {
            throw const SocketException('unreachable');
          }
        },
      );
      final result = await service.wake(
        mac: mac,
        addresses: const ['255.255.255.255', '192.168.1.255'],
      );
      expect(result.ok, isTrue);
      expect(result.sent, 1);
    });
  });

  group('仓库接线', () {
    HardwareInfo hardwareWith(List<Map<String, dynamic>> networks) =>
        HardwareInfo.fromJson(<String, dynamic>{'networks': networks});

    test('优先挑真网卡，跳过 WAN Miniport / 虚拟 / 蓝牙', () {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
      );
      repo.upsertPeer(PeerSession(
        device: PeerDevice(
          deviceId: 'peer-1',
          info: const DeviceInfo(
              deviceId: 'peer-1',
              displayName: 'Windows 电脑',
              type: DeviceType.windows,
              systemVersion: ''),
          online: true,
          permissions: PermissionSet.defaults(),
          hardware: hardwareWith(<Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'WAN Miniport (IP)',
              'macAddress': 'CE:5F:20:52:41:53',
              'kind': 'unknown',
            },
            <String, dynamic>{
              'name': 'Wifi6 802.11ax USB Adapter',
              'macAddress': '68:8F:C9:62:C4:E2',
              'kind': 'wifi',
              'connected': false,
            },
            <String, dynamic>{
              'name': 'Realtek PCIe GbE Family Controller',
              'macAddress': '00:E0:4C:AD:45:FB',
              'kind': 'ethernet',
              'connected': true,
            },
          ]),
        ),
        status: ConnectionStatus.connected,
      ));
      ;
      expect(repo.peerMacAddress('peer-1')?.canonical, '00:e0:4c:ad:45:fb');
      repo.dispose();
    });

    test('对端没上报硬件时没有 MAC', () {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
      );
      repo.upsertPeer(PeerSession(
        device: PeerDevice(
          deviceId: 'peer-1',
          info: const DeviceInfo(
              deviceId: 'peer-1',
              displayName: 'Windows 电脑',
              type: DeviceType.windows,
              systemVersion: ''),
          online: true,
          permissions: PermissionSet.defaults(),
        ),
        status: ConnectionStatus.connected,
      ));
      ;
      expect(repo.peerMacAddress('peer-1'), isNull);
      repo.dispose();
    });

    test('广播目标 = 全局广播 + 对端地址推出来的定向广播', () {
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
      );
      repo.upsertPeer(PeerSession(
        device: PeerDevice(
          deviceId: 'peer-1',
          info: const DeviceInfo(
              deviceId: 'peer-1',
              displayName: 'Windows 电脑',
              type: DeviceType.windows,
              systemVersion: ''),
          online: true,
          permissions: PermissionSet.defaults(),
          address: '192.168.1.37:37022',
        ),
        status: ConnectionStatus.connected,
      ));
      ;
      expect(repo.wakeAddressesFor('peer-1'),
          <String>['255.255.255.255', '192.168.1.255']);
      repo.dispose();
    });

    test('没有 MAC 时 wakePeer 直接失败并留审计', () async {
      var called = false;
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
        wakeOnLan: WakeOnLanService(
          sender: (address, port, payload) async => called = true,
        ),
      );
      repo.upsertPeer(PeerSession(
        device: PeerDevice(
          deviceId: 'peer-1',
          info: const DeviceInfo(
              deviceId: 'peer-1',
              displayName: 'Windows 电脑',
              type: DeviceType.windows,
              systemVersion: ''),
          online: false,
          permissions: PermissionSet.defaults(),
        ),
      ));
      ;
      final result = await repo.wakePeer('peer-1');
      expect(result.ok, isFalse);
      expect(result.error, 'no-mac');
      expect(called, isFalse);
      final entry = repo.audits.firstWhere((a) => a.action == 'power.wake');
      expect(entry.result, AuditResult.failed);
      repo.dispose();
    });

    test('有 MAC 时按广播地址发出去，并留 success 审计', () async {
      final sent = <String>[];
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: _StubChannel(),
        wakeOnLan: WakeOnLanService(
          repeat: 1,
          interval: Duration.zero,
          sender: (address, port, payload) async => sent.add(address),
        ),
      );
      repo.upsertPeer(PeerSession(
        device: PeerDevice(
          deviceId: 'peer-1',
          info: const DeviceInfo(
            deviceId: 'peer-1',
            displayName: 'Windows 电脑',
            type: DeviceType.windows,
            systemVersion: '',
          ),
          online: false,
          permissions: PermissionSet.defaults(),
          address: '192.168.1.37:37022',
          hardware: hardwareWith(<Map<String, dynamic>>[
            <String, dynamic>{
              'name': 'Realtek PCIe GbE Family Controller',
              'macAddress': '00:E0:4C:AD:45:FB',
              'kind': 'ethernet',
              'connected': true,
            },
          ]),
        ),
      ));
      final result = await repo.wakePeer('peer-1');
      expect(result.ok, isTrue);
      expect(sent, <String>['255.255.255.255', '192.168.1.255']);
      final entry = repo.audits.firstWhere((a) => a.action == 'power.wake');
      expect(entry.result, AuditResult.success);
      expect(entry.summary, contains('00:e0:4c:ad:45:fb'));
      repo.dispose();
    });
  });
}
