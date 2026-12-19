import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_app/audit/audit_log.dart';

AuditEntry _entry({
  required int timestamp,
  String target = 'p1',
  AuditResult result = AuditResult.success,
  String action = 'act',
}) =>
    AuditEntry(
      timestamp: timestamp,
      actorDeviceId: 'local',
      targetDeviceId: target,
      action: action,
      result: result,
      channel: 'lan',
    );

void main() {
  test('追加记录最新在前', () {
    final log = AuditLog();
    log.add(_entry(timestamp: 1));
    log.add(_entry(timestamp: 2));
    expect(log.entries.first.timestamp, 2);
    expect(log.entries.last.timestamp, 1);
  });

  test('lastFailedFor 取最近失败，按对端隔离，无失败返回 null', () {
    final log = AuditLog();
    log.add(_entry(timestamp: 1, target: 'p1', result: AuditResult.success));
    log.add(_entry(timestamp: 2, target: 'p1', result: AuditResult.failed));
    log.add(_entry(timestamp: 3, target: 'p1', result: AuditResult.failed));
    log.add(_entry(timestamp: 4, target: 'p2', result: AuditResult.failed));

    final failedP1 = log.lastFailedFor('p1');
    expect(failedP1?.timestamp, 3);
    expect(log.lastFailedFor('p2')?.timestamp, 4);
    expect(log.lastFailedFor('p3'), isNull);
  });

  test('超出容量上限淘汰最旧记录', () {
    final log = AuditLog();
    for (var i = 1; i <= maxAuditEntries + 1; i++) {
      log.add(_entry(timestamp: i));
    }
    expect(log.entries.length, maxAuditEntries);
    // 最旧的 timestamp=1 已被淘汰，最新的在头部。
    expect(log.entries.first.timestamp, maxAuditEntries + 1);
    expect(log.entries.any((e) => e.timestamp == 1), isFalse);
  });

  test('clear 清空全部记录', () {
    final log = AuditLog();
    log.add(_entry(timestamp: 1));
    log.clear();
    expect(log.entries, isEmpty);
  });

  test('该对端无 failed 结果时 lastFailedFor 返回 null', () {
    final log = AuditLog();
    log.add(_entry(timestamp: 1, target: 'p1', result: AuditResult.success));
    log.add(_entry(timestamp: 2, target: 'p1', result: AuditResult.denied));
    expect(log.lastFailedFor('p1'), isNull);
  });

  test('记录列表返回不可变视图，外部修改抛错', () {
    final log = AuditLog();
    log.add(_entry(timestamp: 1));
    expect(
      () => log.entries.add(_entry(timestamp: 2)),
      throwsUnsupportedError,
    );
  });
}
