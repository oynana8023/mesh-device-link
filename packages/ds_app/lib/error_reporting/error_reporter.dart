import 'package:ds_protocol/ds_protocol.dart';

/// 归一化后的错误记录：与具体通道（审计面板 / 后端 / 文件）解耦。
class ErrorReport {
  /// 可读错误摘要。
  final String message;

  /// 堆栈，可为空。
  final String? stackTrace;

  /// 来源区分：框架错误（`flutter`）、平台分派错误（`platform`）等。
  final String source;

  /// 记录时间（Unix 毫秒）。
  final int timestampMs;

  const ErrorReport({
    required this.message,
    required this.source,
    this.stackTrace,
    this.timestampMs = 0,
  });
}

/// 错误上报通道抽象：实现类负责把 [ErrorReport] 落到具体通道。
///
/// 新增后端 / 文件上报时实现本接口并注入聚合通道即可；本层不假设网络可达，
/// 也不伪造上报成功。
abstract class ErrorReporter {
  void report(ErrorReport report);
}

/// 多通道聚合：把同一条记录转发给全部已注册通道。
class CompositeErrorReporter implements ErrorReporter {
  final List<ErrorReporter> _reporters;

  /// 已注册通道只读视图。
  List<ErrorReporter> get reporters => List.unmodifiable(_reporters);

  CompositeErrorReporter(List<ErrorReporter> reporters)
      : _reporters = List<ErrorReporter>.from(reporters);

  /// 追加一个上报通道（未来后端 / 文件上报接入点）。
  void add(ErrorReporter reporter) => _reporters.add(reporter);

  @override
  void report(ErrorReport report) {
    for (final reporter in _reporters) {
      // 单条上报通道异常不连累其余通道；错误上报链路自身必须可兜底。
      try {
        reporter.report(report);
      } catch (_) {
        // 忽略：其余通道继续写入。
      }
    }
  }
}

/// 空实现兜底：不记录、不转发。
class NoopErrorReporter implements ErrorReporter {
  const NoopErrorReporter();

  @override
  void report(ErrorReport report) {}
}

/// 审计面板通道：把错误记录转成审计条目，经 [sink] 回写审计列表。
///
/// 不直接持有仓库，避免子域反向依赖聚合根；审计条目的组装内聚在此。
class AuditErrorReporter implements ErrorReporter {
  /// 审计条目写入回调（由仓库注入，转发到 `addAudit`）。
  final void Function(AuditEntry) sink;

  /// 本机设备 ID，错误条目归入本机。
  final String localDeviceId;

  const AuditErrorReporter({
    required this.sink,
    required this.localDeviceId,
  });

  @override
  void report(ErrorReport report) {
    final summary = report.stackTrace == null || report.stackTrace!.isEmpty
        ? report.message
        : '${report.message}\n${report.stackTrace}';
    final timestamp = report.timestampMs == 0
        ? DateTime.now().millisecondsSinceEpoch
        : report.timestampMs;
    sink(
      AuditEntry(
        timestamp: timestamp,
        actorDeviceId: localDeviceId,
        targetDeviceId: localDeviceId,
        action: 'uncaught.error',
        permission: null,
        result: AuditResult.failed,
        errorCode: report.source,
        channel: 'local',
        summary: summary,
        requestId: 'err-${DateTime.now().microsecondsSinceEpoch}',
      ),
    );
  }
}
