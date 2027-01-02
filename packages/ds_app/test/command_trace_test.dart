import 'dart:async';

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.windows,
        systemVersion: 'Windows 10',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

class _StubControlChannel extends ControlChannel {
  _StubControlChannel(this.reply, {this.delay});

  final CommandReceipt Function() reply;
  final Duration? delay;
  final List<Map<String, dynamic>> sent = <Map<String, dynamic>>[];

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
    sent.add({'command': command.name, ...args});
    if (delay != null) await Future<void>.delayed(delay!);
    return reply();
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
}

MeshRepository _repoWith(ControlChannel channel) {
  final repo = MeshRepository(localDeviceId: 'local', channel: channel);
  repo.upsertPeer(
      PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
  return repo;
}

void main() {
  test('成功回执留下往返记录：命令名、耗时、回读值', () async {
    final repo = _repoWith(_StubControlChannel(
      () => CommandReceipt.ok('音量已调整', const {'volume': 42.0}),
      delay: const Duration(milliseconds: 30),
    ));

    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 40});

    final trace = repo.commandTraceOf('p1');
    expect(trace, isNotNull);
    expect(trace!['command'], 'volumeSet');
    expect(trace['success'], true);
    expect(trace['latencyMs'], isA<int>());
    expect(trace['latencyMs'] as int, greaterThanOrEqualTo(30));
    expect((trace['report'] as Map)['volume'], 42.0);
    expect(trace['at'], isA<int>());
    repo.dispose();
  });

  test('失败回执也留痕，带错误码', () async {
    final repo = _repoWith(_StubControlChannel(
      () => const CommandReceipt(
        success: false,
        errorCode: 'denied',
        message: '权限不足',
      ),
    ));
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});

    final trace = repo.commandTraceOf('p1')!;
    expect(trace['success'], false);
    expect(trace['errorCode'], 'denied');
    expect(trace.containsKey('report'), false);
    repo.dispose();
  });

  test('后一次下发覆盖前一次的记录（每个对端只留最近一条）', () async {
    var n = 0;
    final repo = _repoWith(_StubControlChannel(() {
      n++;
      return CommandReceipt.ok('ok', {'volume': 10.0 + n});
    }));
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 20});
    expect((repo.commandTraceOf('p1')!['report'] as Map)['volume'], 12.0);
    repo.dispose();
  });

  test('对端解绑后记录随之清空（不留孤儿）', () async {
    final repo = _repoWith(_StubControlChannel(() => CommandReceipt.ok()));
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});
    expect(repo.commandTraceOf('p1'), isNotNull);

    repo.removePeer('p1');
    expect(repo.commandTraceOf('p1'), isNull);
    repo.dispose();
  });

  test('诊断快照带出该段，且只含仍在册对端', () async {
    final repo = _repoWith(
        _StubControlChannel(() => CommandReceipt.ok('ok', {'volume': 33.0})));
    await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 30});

    final snapshot = await DiagnosticCollector(repo).collect();
    expect(snapshot.commandTraces, hasLength(1));
    expect(snapshot.commandTraces.single['peerId'], 'p1');

    final text = diagnosticSnapshotToText(snapshot);
    expect(text, contains('## 最近下发命令（1）'));
    expect(text, contains('volumeSet → 成功'));
    repo.dispose();
  });

  test('链没通也留一条失败记录（用户点了就该能查到为什么）', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    final receipt =
        await repo.sendCommand('p1', DeviceCommand.volumeSet, {'volume': 10});
    expect(receipt.success, isFalse);
    final trace = repo.commandTraceOf('p1')!;
    expect(trace['success'], false);
    expect(trace['errorCode'], 'failed');
    repo.dispose();
  });
}
