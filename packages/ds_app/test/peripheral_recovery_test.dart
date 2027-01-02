import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id, {bool online = true}) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: online,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

/// 可切换回执结果的控制通道，并记录下发过的命令名。
class _StubChannel extends ControlChannel {
  _StubChannel();

  bool ok = true;
  final List<DeviceCommand> sent = [];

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
    sent.add(command);
    return ok
        ? CommandReceipt.ok()
        : CommandReceipt.failed(CommandError.failed);
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

class _Link {
  _Link(this.repo, this.channel);

  final MeshRepository repo;
  final _StubChannel channel;
}

/// 建一个已激活的外设会话；退避压到 50ms 以便测试秒级内完成。
Future<_Link> _activeRepo() async {
  final channel = _StubChannel();
  final repo = MeshRepository(
    localDeviceId: 'local',
    channel: channel,
    recoveryPolicy: const RecoveryPolicy(
      maxAttempts: 3,
      baseDelayMs: 50,
      backoffFactor: 2,
      maxDelayMs: 400,
    ),
  );
  repo.upsertPeer(
      PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
  await repo.startPeripheral(
    role: PeripheralRole.speaker,
    direction: PeripheralStreamDirection.sink,
    peerId: 'p1',
  );
  channel.sent.clear();
  return _Link(repo, channel);
}

void main() {
  test('对端掉线：会话进重连态，但不白发命令、不消耗重试次数', () async {
    final l = await _activeRepo();
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    expect(
      l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!.state,
      PeripheralStreamState.reconnecting,
    );

    await Future<void>.delayed(const Duration(milliseconds: 150));
    // 链路断着发命令必然失败，不该拿它当「重连失败」把会话判死。
    expect(l.channel.sent, isEmpty);
    expect(
      l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!.state,
      PeripheralStreamState.reconnecting,
    );
    expect(
        l.repo.peripheralRecoveryLabelOf('p1', PeripheralRole.speaker), isNull);
    l.repo.dispose();
  });

  test('对端重新上线：先真发 peripheralStart，成功才恢复 active', () async {
    final l = await _activeRepo();
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    l.channel.ok = true;
    l.repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(
      l.channel.sent.where((c) => c == DeviceCommand.peripheralStart),
      isNotEmpty,
      reason: '恢复不能只改状态，必须重发启动命令',
    );
    expect(
      l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!.state,
      PeripheralStreamState.active,
    );
    expect(
        l.repo.peripheralRecoveryLabelOf('p1', PeripheralRole.speaker), isNull);
    l.repo.dispose();
  });

  test('在线但重发失败：退避重试，次数到上限后落 error 并写明重试次数', () async {
    final l = await _activeRepo();
    l.channel.ok = false;
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    // 对端回来但采集已停：每次重发都被拒，50 + 100 + 200ms 后到上限。
    l.repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await Future<void>.delayed(const Duration(milliseconds: 800));

    final session = l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!;
    expect(session.state, PeripheralStreamState.error);
    expect(session.errorMessage, contains('3'));
    expect(session.errorMessage, contains('停止自动恢复'));
    l.repo.dispose();
  });

  test('手动立即重试：能从 error 拉回重连态并真的再发一次', () async {
    final l = await _activeRepo();
    l.channel.ok = false;
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    l.repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(
      l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!.state,
      PeripheralStreamState.error,
    );

    l.channel.ok = true;
    l.channel.sent.clear();
    final ok = await l.repo
        .retryPeripheralNow(peerId: 'p1', role: PeripheralRole.speaker);
    expect(ok, isTrue);
    expect(l.channel.sent, contains(DeviceCommand.peripheralStart));
    expect(
      l.repo.peripheralSessionOf('p1', PeripheralRole.speaker)!.state,
      PeripheralStreamState.active,
    );
    l.repo.dispose();
  });

  test('用户主动停止后不会再自动爬起来', () async {
    final l = await _activeRepo();
    await l.repo.stopPeripheral();
    l.channel.sent.clear();
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(l.channel.sent, isEmpty);
    expect(l.repo.peripheralSessionOf('p1', PeripheralRole.speaker), isNull);
    l.repo.dispose();
  });

  test('移出对端后恢复定时器一并作废，不留空转任务', () async {
    final l = await _activeRepo();
    l.repo.upsertPeer(PeerSession(
        device: _peer('p1', online: false),
        status: ConnectionStatus.disconnected));
    l.repo.removePeer('p1');
    l.channel.sent.clear();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(l.channel.sent, isEmpty);
    // dispose 后不应还有待触发计时器（否则 flutter_test 会报 pending timer）。
    l.repo.dispose();
  });
}
