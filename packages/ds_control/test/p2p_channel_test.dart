import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('帧编解码', () {
    test('encodeFrame 输出 JSON 并以换行结尾，decodeFrame 可还原', () {
      const payload = {'kind': 'telemetry', 'value': 42};
      final frame = encodeFrame(payload);
      expect(frame.endsWith('\n'), isTrue);
      expect(decodeFrame(frame.trim()), payload);
    });

    test('空串 / 非 JSON / 非对象解码返回 null', () {
      expect(decodeFrame(''), isNull);
      expect(decodeFrame('   '), isNull);
      expect(decodeFrame('{not-json'), isNull);
      expect(decodeFrame('[1,2,3]'), isNull);
    });

    test('FrameDecoder 分块到达时补齐残片并切出多帧', () {
      final decoder = FrameDecoder();
      expect(decoder.addChunk('{"a":1}\n{"b":2}'), hasLength(1));
      expect(decoder.addChunk('\n{"c":3}\n'), hasLength(2));
      expect(decoder.drain(), isEmpty);
    });

    test('脏帧被丢弃，合法帧保留', () {
      final decoder = FrameDecoder();
      final frames = decoder.addChunk('{bad}\n{"ok":true}\n');
      expect(frames, hasLength(1));
      expect(frames.first['ok'], isTrue);
    });

    test('超长帧（超 16 KiB）被丢弃', () {
      final big = '{"blob":"${'x' * (maxFrameBytes + 1)}"}';
      expect(decodeFrame(big), isNull);
    });

    test('流式缓冲累计超上限即清空脏流，不撑内存，恢复后合法帧可解出', () {
      final decoder = FrameDecoder();
      // 两段无换行残片累计超单帧上限，整段丢弃。
      decoder.addChunk('{"blob":"${'x' * (maxFrameBytes ~/ 2)}"');
      final dropped = decoder.addChunk('${'x' * (maxFrameBytes ~/ 2 + 1)}"');
      expect(dropped, isEmpty);
      expect(decoder.drain(), isEmpty);

      // 脏流清空后，后续合法帧正常进入缓冲并解出。
      final frames = decoder.addChunk('{"ok":true}\n');
      expect(frames, hasLength(1));
      expect(frames.first['ok'], isTrue);
    });
  });

  group('P2pDirectChannel', () {
    test('sendCommand 定向发送，ack 回传后返回成功回执', () async {
      String? to;
      String? kind;
      Map<String, dynamic>? payload;
      final channel = P2pDirectChannel(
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
      channel.dispose();
    });

    test('超时未收到回执返回 timeout 失败回执', () async {
      final channel = P2pDirectChannel(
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

    test('未接入发送出口时 sendTo 抛 StateError', () async {
      final channel = P2pDirectChannel(deviceId: 'self');
      expect(channel.sendTo('peer', 'ping', {}), throwsStateError);
      channel.dispose();
    });

    test('dispose 时在途命令以失败回执收口', () async {
      final channel = P2pDirectChannel(
        deviceId: 'self',
        sender: (p, k, pl) async {},
      );
      final future = channel.sendCommand(DeviceCommand.volumeSet, {}, 'peer-1');
      channel.dispose();
      final receipt = await future;
      expect(receipt.success, isFalse);
      expect(receipt.errorCode, CommandError.failed);
    });

    test('回执唤醒未知 requestId 与重复回执均静默忽略', () async {
      Map<String, dynamic>? payload;
      final channel = P2pDirectChannel(
        deviceId: 'self',
        sender: (p, k, pl) async {
          payload = pl is Map<String, dynamic> ? pl : <String, dynamic>{};
        },
      );

      expect(() => channel.handleAck('missing', CommandReceipt.ok()),
          returnsNormally);

      final future = channel.sendCommand(DeviceCommand.ringPhone, {}, 'peer-1');
      await Future.delayed(const Duration(milliseconds: 5));
      final requestId = parseCommandPayload(payload!)!.requestId;

      channel.handleAck(requestId, CommandReceipt.ok());
      final receipt = await future;
      expect(receipt.success, isTrue);

      expect(() => channel.handleAck(requestId, CommandReceipt.ok()),
          returnsNormally);
      expect(
          () => channel.handleAck(
              'missing-again', CommandReceipt.failed(CommandError.failed)),
          returnsNormally);
      channel.dispose();
    });

    test('attachSender 晚接发送出口：注入后命令可定向发出并等回执', () async {
      final channel = P2pDirectChannel(deviceId: 'self');
      Map<String, dynamic>? payload;
      channel.attachSender((p, k, pl) async {
        payload = pl is Map<String, dynamic> ? pl : <String, dynamic>{};
      });

      final future = channel.sendCommand(
        DeviceCommand.ringPhone,
        {},
        'peer-1',
      );
      await Future.delayed(const Duration(milliseconds: 5));
      final requestId = parseCommandPayload(payload!)!.requestId;
      channel.handleAck(requestId, CommandReceipt.ok('已响铃'));
      final receipt = await future;
      expect(receipt.success, isTrue);
      channel.dispose();
    });

    test('sendCommand 未接发送出口时抛 StateError，不悬挂在途 completer', () async {
      final channel = P2pDirectChannel(deviceId: 'self');
      await expectLater(
        channel.sendCommand(DeviceCommand.ringPhone, {}, 'peer-1'),
        throwsStateError,
      );
      // 异常路径已清理在途登记，未知回执静默忽略。
      expect(
          () => channel.handleAck('x', CommandReceipt.ok()), returnsNormally);
      channel.dispose();
    });

    test('注入的能力声明透传给 channel.capability', () {
      final capability = DeviceCapability(
        supportedCommands: const [DeviceCommand.ringPhone],
        features: const ['fileBrowse'],
      );
      final channel = P2pDirectChannel(
        deviceId: 'self',
        capability: capability,
        sender: (p, k, pl) async {},
      );
      expect(
          channel.capability.supportsCommand(DeviceCommand.ringPhone), isTrue);
      expect(channel.capability.supportsFeature('fileBrowse'), isTrue);
      expect(channel.capability.supportedCommands, hasLength(1));
      channel.dispose();
    });

    test('dispose 后投递遥测 / 状态静默忽略，不向已关流抛错', () {
      final channel = P2pDirectChannel(deviceId: 'self');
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

    test('遥测与状态正常透出到对应流，statusValue 随状态更新', () async {
      final channel = P2pDirectChannel(deviceId: 'self');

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
  });
}
