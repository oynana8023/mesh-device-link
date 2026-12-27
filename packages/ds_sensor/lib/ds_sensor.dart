import 'package:ds_protocol/ds_protocol.dart';

export 'sensor_keys.dart';
export 'history_buffer.dart';

/// 采集器抽象。
///
/// 各平台（Windows / Android）实现此接口，把系统状态映射为
/// 标准 [TelemetryMetric]。平台不支持的指标直接不返回，不抛假数据。
abstract class SensorCollector {
  /// 采集当前快照。
  Future<List<TelemetryMetric>> collect();

  /// 平台能力声明：哪些指标键可用，供 UI 决定展示哪些卡片。
  List<String> supportedKeys();

  /// 进程 / 应用列表（看板进程列表）。默认空，平台按需覆写。
  Future<List<ProcessEntry>> collectProcesses() async => const [];

  /// 已连接蓝牙 / 外设列表。默认空，平台按需覆写。
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];

  /// 最近活跃通知（只读）。默认空，平台按需覆写。
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  /// 当前主剪贴板条目；无内容或读取受限返回 null。默认 null。
  Future<ClipboardEntry?> collectClipboard() async => null;

  /// 当前活跃媒体会话状态；无会话返回 null。默认 null。
  Future<MediaState?> collectMediaState() async => null;

  /// 整机概览摘要（运行时长 / 平均负载 / 活动连接）。默认空概要，
  /// 平台按需覆写；读不到的字段留空，不估算填充。
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

/// 空采集器：无系统权限 / 占位环境下返回空快照，不编造读数。
class EmptySensorCollector implements SensorCollector {
  const EmptySensorCollector();

  @override
  Future<List<TelemetryMetric>> collect() async => const [];

  @override
  List<String> supportedKeys() => const [];

  @override
  Future<List<ProcessEntry>> collectProcesses() async => const [];

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}
