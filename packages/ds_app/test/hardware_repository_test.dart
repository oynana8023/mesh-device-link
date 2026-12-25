import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: '10.0.19045',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

HardwareInfo _fixture() => const HardwareInfo(
      cpu: CpuSpec(
        modelName: 'Xeon E3-1241 v3',
        physicalCores: 4,
        logicalThreads: 8,
        maxClockMhz: 3500,
      ),
      osCaption: 'Windows 10 Pro',
    );

void main() {
  test('入站硬件快照帧回填到对端设备视图', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.hardware,
      'payload': _fixture().toJson(),
    });

    final peer = repo.peers.first;
    expect(peer.device.hardware, isNotNull);
    expect(peer.device.hardware?.cpu?.modelName, 'Xeon E3-1241 v3');
    expect(peer.device.hardware?.osCaption, 'Windows 10 Pro');
  });

  test('未携带硬件的增量帧保留既有快照，不清成空态', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.hardware,
      'payload': _fixture().toJson(),
    });

    // 后续心跳 / 能力增量帧不带 hardware 字段。
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    expect(repo.peers.first.device.hardware?.cpu?.modelName, 'Xeon E3-1241 v3');
  });

  test('脏硬件帧不抛异常且保持空态', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.hardware,
      'payload': 'not-a-map',
    });
    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.hardware,
      'payload': <String, dynamic>{'cpu': 'broken'},
    });

    expect(repo.peers.first.device.hardware, isNull);
  });

  test('本机硬件快照可回填，空快照清空既有记录', () {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.localHardware, isNull);

    repo.setLocalHardware(_fixture());
    expect(repo.localHardware?.cpu?.modelName, 'Xeon E3-1241 v3');

    repo.setLocalHardware(null);
    expect(repo.localHardware, isNull);
  });
}
