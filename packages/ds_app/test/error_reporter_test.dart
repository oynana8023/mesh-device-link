import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_app/error_reporting/error_reporter.dart';
import 'package:ds_protocol/ds_protocol.dart';

class _CaptureReporter implements ErrorReporter {
  final List<ErrorReport> reports = [];
  @override
  void report(ErrorReport report) => reports.add(report);
}

class _ThrowingReporter implements ErrorReporter {
  @override
  void report(ErrorReport report) => throw StateError('channel down');
}

void main() {
  test('Composite 把记录转发到全部已注册通道', () {
    final first = _CaptureReporter();
    final second = _CaptureReporter();
    final composite = CompositeErrorReporter([first, second]);

    composite.report(const ErrorReport(message: 'boom', source: 'platform'));

    expect(first.reports.single.message, 'boom');
    expect(second.reports.single.source, 'platform');
  });

  test('单个通道抛错不连累其余通道继续上报', () {
    final good = _CaptureReporter();
    final composite = CompositeErrorReporter([_ThrowingReporter(), good]);

    expect(
      () => composite.report(const ErrorReport(message: 'x', source: 'local')),
      returnsNormally,
    );
    expect(good.reports.single.message, 'x');
  });

  test('Composite 可追加新通道', () {
    final composite = CompositeErrorReporter(const [NoopErrorReporter()]);
    final capture = _CaptureReporter();
    composite.add(capture);

    composite.report(const ErrorReport(message: 'x', source: 'flutter'));

    expect(capture.reports.single.message, 'x');
  });

  test('AuditErrorReporter 经 sink 生成失败审计条目并保留来源与摘要', () {
    AuditEntry? entry;
    final reporter = AuditErrorReporter(
      sink: (e) => entry = e,
      localDeviceId: 'local',
    );

    reporter.report(
      const ErrorReport(
        message: '崩溃',
        source: 'platform',
        stackTrace: 'at frame#1',
        timestampMs: 1000,
      ),
    );

    expect(entry, isNotNull);
    final e = entry!;
    expect(e.result, AuditResult.failed);
    expect(e.channel, 'local');
    expect(e.errorCode, 'platform');
    expect(e.targetDeviceId, 'local');
    expect(e.summary, contains('崩溃'));
    expect(e.summary, contains('at frame#1'));
  });

  test('NoopErrorReporter 不记录也不抛错', () {
    const noop = NoopErrorReporter();
    expect(() => noop.report(const ErrorReport(message: 'x', source: 'x')),
        returnsNormally);
  });

  test('Composite reporters 为只读视图，外部增删不影响内部通道', () {
    final composite = CompositeErrorReporter(const [NoopErrorReporter()]);
    expect(composite.reporters, hasLength(1));
    expect(
      () => composite.reporters.add(_CaptureReporter()),
      throwsUnsupportedError,
    );
    expect(composite.reporters, hasLength(1));
  });

  test('AuditErrorReporter 无堆栈时摘要只保留 message，不拼接换行', () {
    AuditEntry? entry;
    final reporter = AuditErrorReporter(
      sink: (e) => entry = e,
      localDeviceId: 'local',
    );

    reporter.report(const ErrorReport(
      message: '纯消息',
      source: 'platform',
      timestampMs: 1000,
    ));

    expect(entry, isNotNull);
    expect(entry!.summary, '纯消息');
    expect(entry!.summary, isNot(contains('\n')));
  });

  test('仓库注入自定义通道后，未捕获错误同时走自定义通道与默认审计通道', () {
    final capture = _CaptureReporter();
    final repo = MeshRepository(localDeviceId: 'local', errorReporter: capture);

    repo.recordUncaughtError('链路异常', stackTrace: 'at a.b', source: 'flutter');

    expect(capture.reports.single.message, '链路异常');
    expect(capture.reports.single.source, 'flutter');
    // 默认审计通道仍在：仓库审计列表可读到该失败记录。
    expect(repo.audits, isNotEmpty);
    expect(repo.audits.first.result, AuditResult.failed);
  });
}
