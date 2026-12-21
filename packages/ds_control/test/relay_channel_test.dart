import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  test('sendCommand 定向发送命令，ack 回传后返回成功回执', () async {
    String? to;
    String? kind;
    Map<String, dynamic>? payload;
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) async {
        to = p;
        kind = k;
        payload = pl is Map<String, dynamic> ? pl : <String, dynamic>{};
      },
    );

    final future = channel.sendCommand(DeviceCommand.ringPhone, {}, 'peer-1');
    await Future.delayed(const Duration(milliseconds: 5));

    expect(to, 'peer-1');
    expect(kind, MeshMessageKind.command);
    final parsed = parseCommandPayload(payload!);
    expect(parsed, isNotNull);

    channel.handleAck(parsed!.requestId, CommandReceipt.ok('已响铃'));
    final receipt = await future;
    expect(receipt.success, isTrue);
    expect(receipt.message, '已响铃');
    channel.dispose();
  });

  test('超时未收到回执返回 timeout 失败回执', () async {
    final channel = RelayChannel(
      deviceId: 'self',
      commandTimeout: const Duration(milliseconds: 50),
      sender: (p, k, pl) async {},
    );

    final receipt = await channel.sendCommand(
      DeviceCommand.ringPhone,
      {},
      'peer-1',
    );
    expect(receipt.success, isFalse);
    expect(receipt.errorCode, CommandError.timeout);
    channel.dispose();
  });

  test('回执唤醒未知 requestId 与重复回执均静默忽略', () async {
    Map<String, dynamic>? payload;
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) async {
        payload = pl is Map<String, dynamic> ? pl : <String, dynamic>{};
      },
    );

    // 不存在的在途命令：静默丢弃，不抛异常。
    expect(() => channel.handleAck('missing', CommandReceipt.ok()),
        returnsNormally);

    final future = channel.sendCommand(DeviceCommand.ringPhone, {}, 'peer-1');
    await Future.delayed(const Duration(milliseconds: 5));
    final requestId = parseCommandPayload(payload!)!.requestId;

    // 首次回执唤醒在途命令。
    channel.handleAck(requestId, CommandReceipt.ok());
    final receipt = await future;
    expect(receipt.success, isTrue);

    // 重复回执：pending 已移除，静默忽略，不再二次 complete。
    expect(() => channel.handleAck(requestId, CommandReceipt.ok()),
        returnsNormally);
    expect(
        () => channel.handleAck(
            'missing-again', CommandReceipt.failed(CommandError.failed)),
        returnsNormally);
  });

  test('dispose 后投递遥测 / 状态静默忽略，不向已关流抛错', () {
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) async {},
    );
    channel.dispose();

    const packet = TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [],
    );
    expect(() => channel.emitTelemetry(packet), returnsNormally);
    expect(
        () => channel.setStatus(ConnectionStatus.connected), returnsNormally);
  });

  test('dispose 时在途命令以失败回执收口', () async {
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) async {},
    );
    final future = channel.sendCommand(DeviceCommand.volumeSet, {}, 'peer-1');
    channel.dispose();
    final receipt = await future;
    expect(receipt.success, isFalse);
    expect(receipt.errorCode, CommandError.failed);
  });

  test('发送出口抛错时 sendCommand 原样透传，不被吞成超时回执', () async {
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) => throw StateError('sender boom'),
    );
    await expectLater(
      channel.sendCommand(DeviceCommand.ringPhone, {}, 'peer-1'),
      throwsStateError,
    );
    expect(() => channel.handleAck('x', CommandReceipt.ok()), returnsNormally);
    channel.dispose();
  });

  test('注入的能力声明透传给 channel.capability', () {
    final capability = DeviceCapability(
      supportedCommands: const [DeviceCommand.ringPhone],
      features: const ['clipboard'],
    );
    final channel = RelayChannel(
      deviceId: 'self',
      capability: capability,
      sender: (p, k, pl) async {},
    );
    expect(channel.capability.supportsCommand(DeviceCommand.ringPhone), isTrue);
    expect(channel.capability.supportsFeature('clipboard'), isTrue);
    channel.dispose();
  });

  test('遥测与状态正常透出到对应流，statusValue 随状态更新', () async {
    final channel = RelayChannel(
      deviceId: 'self',
      sender: (p, k, pl) async {},
    );

    final telemetry = <TelemetryPacket>[];
    final statuses = <ConnectionStatus>[];
    final tSub = channel.telemetry.listen(telemetry.add);
    final sSub = channel.status.listen(statuses.add);

    const packet = TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [],
    );
    channel.emitTelemetry(packet);
    channel.setStatus(ConnectionStatus.connected);

    await Future.delayed(Duration.zero);
    expect(telemetry, [packet]);
    expect(statuses, [ConnectionStatus.connected]);
    expect(channel.statusValue, ConnectionStatus.connected);

    await tSub.cancel();
    await sSub.cancel();
    channel.dispose();
  });
}
