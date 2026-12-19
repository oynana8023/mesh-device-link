import 'package:flutter_test/flutter_test.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  test('命令载荷组包解析往返，非法命令与缺字段被拒绝', () {
    final payload = buildCommandPayload(
      DeviceCommand.ringPhone,
      {'vol': 30},
      'r1',
    );
    final parsed = parseCommandPayload(payload);

    expect(parsed, isNotNull);
    expect(parsed!.command, DeviceCommand.ringPhone);
    expect(parsed.requestId, 'r1');
    expect(parsed.args['vol'], 30);

    // 未知命令名 → null。
    expect(
      parseCommandPayload({'command': 'noSuchCommand', 'requestId': 'x'}),
      isNull,
    );
    // 缺 requestId / 结构非法 → null。
    expect(parseCommandPayload({'command': 'ringPhone'}), isNull);
  });

  test('回执载荷组包解析往返，缺回执结构被拒绝', () {
    final receipt = CommandReceipt.ok('已响铃');
    final payload = buildAckPayload('r1', receipt);
    final parsed = parseAckPayload(payload);

    expect(parsed, isNotNull);
    expect(parsed!.$1, 'r1');
    expect(parsed.$2.success, isTrue);
    expect(parsed.$2.message, '已响铃');

    expect(parseAckPayload({'requestId': 'r1'}), isNull);
  });

  test('命令载荷脏输入：空 requestId / 非 String 命令拒绝，非 Map args 回落空表', () {
    // 空 requestId → null。
    expect(
        parseCommandPayload({'command': 'ringPhone', 'requestId': ''}), isNull);
    // command 非 String → null。
    expect(parseCommandPayload({'command': 123, 'requestId': 'x'}), isNull);
    // args 非 Map 回落空表，不抛异常。
    final ok = parseCommandPayload(
        {'command': 'ringPhone', 'requestId': 'x', 'args': 'bad'});
    expect(ok, isNotNull);
    expect(ok!.args, isEmpty);
  });

  test('回执载荷脏输入：success 非 true 回落 false，非 String 文案回落 null', () {
    final parsed = parseAckPayload({
      'requestId': 'r1',
      'receipt': {'success': 1, 'errorCode': 123, 'message': 456},
    });
    expect(parsed, isNotNull);
    expect(parsed!.$2.success, isFalse);
    expect(parsed.$2.errorCode, isNull);
    expect(parsed.$2.message, isNull);

    // 空 requestId → null。
    expect(parseAckPayload({'requestId': '', 'receipt': {}}), isNull);
  });
}
