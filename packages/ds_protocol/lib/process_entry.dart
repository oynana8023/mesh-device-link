/// 端侧进程 / 应用条目（看板进程列表模型）。
///
/// 只暴露可见、可读的信息；受保护进程不强行读取。
import 'enum_decode.dart';

class ProcessEntry {
  /// 进程名 / 应用名。
  final String name;

  /// 进程 ID；未知为 null。
  final int? pid;

  /// CPU 占用百分比（0–100）。
  final double cpuPercent;

  /// 内存占用（MB）。
  final double memoryMb;

  /// 是否前台运行。
  final bool foreground;

  /// Android 包名（仅手机端）；Windows 为可执行文件名。
  final String? packageName;

  const ProcessEntry({
    required this.name,
    this.pid,
    this.cpuPercent = 0,
    this.memoryMb = 0,
    this.foreground = false,
    this.packageName,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'pid': pid,
        'cpuPercent': cpuPercent,
        'memoryMb': memoryMb,
        'foreground': foreground,
        'packageName': packageName,
      };

  factory ProcessEntry.fromJson(Map<String, dynamic> json) => ProcessEntry(
        name: asStringOrNull(json['name']) ?? '',
        pid: (json['pid'] is num ? (json['pid'] as num).toInt() : null),
        cpuPercent: asNumOr(json['cpuPercent'], 0).toDouble(),
        memoryMb: asNumOr(json['memoryMb'], 0).toDouble(),
        foreground: asBoolOr(json['foreground'], false),
        packageName: asStringOrNull(json['packageName']),
      );
}
