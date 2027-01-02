import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> trace() => {
        'peerId': 'p1',
        'command': 'volumeSet',
        'success': true,
        'latencyMs': 87,
        'report': {'volume': 42.0},
        'requestId': 'req-1',
        'at': 1700000000000,
      };

  test('命令往返段结构化往返不丢字段', () {
    final snapshot = DiagnosticSnapshot(
      capturedAt: 1700000000000,
      platform: 'desktop',
      local: const {'deviceId': 'local'},
      commandTraces: [trace()],
    );
    final restored = DiagnosticSnapshot.fromJson(snapshot.toJson());
    expect(restored.commandTraces, hasLength(1));
    final one = restored.commandTraces.single;
    expect(one['command'], 'volumeSet');
    expect(one['latencyMs'], 87);
    expect((one['report'] as Map)['volume'], 42.0);
  });

  test('旧日志缺该段时回落空列表（向后兼容）', () {
    final json = DiagnosticSnapshot(
      capturedAt: 1,
      platform: 'android',
      local: const {},
    ).toJson()
      ..remove('commandTraces');
    final restored = DiagnosticSnapshot.fromJson(json);
    expect(restored.commandTraces, isEmpty);
  });

  test('文本段：成功带回读、失败带错误码', () {
    final snapshot = DiagnosticSnapshot(
      capturedAt: 1700000000000,
      platform: 'desktop',
      local: const {},
      commandTraces: [
        trace(),
        {
          'peerId': 'p2',
          'command': 'displayBrightnessSet',
          'success': false,
          'errorCode': 'unsupported',
          'latencyMs': 412,
        },
      ],
    );
    final text = diagnosticSnapshotToText(snapshot);
    expect(text, contains('## 最近下发命令（2）'));
    expect(text, contains('volumeSet → 成功'));
    expect(text, contains('往返 87ms'));
    expect(text, contains('回读 volume=42.0'));
    expect(text, contains('（unsupported）'));
    expect(text, contains('无回读'));
  });

  test('文本段空态写「无」', () {
    final text = diagnosticSnapshotToText(DiagnosticSnapshot(
      capturedAt: 1,
      platform: 'android',
      local: const {},
    ));
    expect(text, contains('## 最近下发命令（0）'));
  });
}
