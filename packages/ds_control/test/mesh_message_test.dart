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
}
