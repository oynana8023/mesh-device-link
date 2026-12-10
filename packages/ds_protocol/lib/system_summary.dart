/// 整机概览摘要（看板顶部概览条模型）。
class SystemSummary {
  /// 开机以来运行时长（毫秒）。
  final int uptimeMs;

  /// 1 分钟平均负载；不支持为 null。
  final double? loadAverage1m;

  /// 5 分钟平均负载；不支持为 null。
  final double? loadAverage5m;

  /// 当前活跃网络连接数；未知为 null。
  final int? activeConnections;

  const SystemSummary({
    this.uptimeMs = 0,
    this.loadAverage1m,
    this.loadAverage5m,
    this.activeConnections,
  });

  Map<String, dynamic> toJson() => {
        'uptimeMs': uptimeMs,
        'loadAverage1m': loadAverage1m,
        'loadAverage5m': loadAverage5m,
        'activeConnections': activeConnections,
      };

  factory SystemSummary.fromJson(Map<String, dynamic> json) => SystemSummary(
        uptimeMs: (json['uptimeMs'] as num? ?? 0).toInt(),
        loadAverage1m: (json['loadAverage1m'] as num?)?.toDouble(),
        loadAverage5m: (json['loadAverage5m'] as num?)?.toDouble(),
        activeConnections: json['activeConnections'] as int?,
      );
}
