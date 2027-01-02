/// 接收端「命令白名单」条目。
///
/// 设计要点（安全边界）：
/// - **路径与参数都存在接收端**，对端只能通过 `id` 选择条目，无法传入任意命令。
///   这样即使对端被攻破、或快捷动作被恶意配置，最多也只能跑用户自己列出的那几个程序。
/// - `id` 用短标识（如 `backup`），方便在发送端的快捷动作里手填；
///   不暴露本机绝对路径给对端（path 属本机隐私，不进能力帧）。
/// - 只允许可执行文件（`.exe`）；脚本 / 命令解释器一律拒绝——那等于把 shell 交出去。
import 'enum_decode.dart';

class CommandWhitelistEntry {
  /// 短标识，对端用它指定要执行哪一条；唯一。
  final String id;

  /// 展示名（接收端设置页与发送端提示都用它）。
  final String label;

  /// 可执行文件绝对路径（仅存接收端本地）。
  final String path;

  /// 固定参数（不来自对端，防止参数注入）。
  final List<String> args;

  const CommandWhitelistEntry({
    required this.id,
    required this.label,
    required this.path,
    this.args = const [],
  });

  /// 标识是否合法：非空、无空格与控制字符，长度 ≤ 32。
  ///
  /// 限制成「一个词」是有意的：它会出现在对端输入框里，含糊的标识只会让人填错。
  static bool isValidId(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 32) return false;
    if (trimmed != value) return false;
    for (final unit in trimmed.codeUnits) {
      if (unit <= 0x20 || unit == 0x7F) return false;
    }
    return true;
  }

  /// 是不是可执行文件（只有 .exe 允许执行）。
  static bool isExecutablePath(String value) {
    final lower = value.trim().toLowerCase();
    return lower.endsWith('.exe') && lower.length > 4;
  }

  /// 这条配置本身是否可用（供设置页校验与原生二次校验）。
  bool get isUsable =>
      isValidId(id) && path.trim().isNotEmpty && isExecutablePath(path);

  CommandWhitelistEntry copyWith({
    String? id,
    String? label,
    String? path,
    List<String>? args,
  }) =>
      CommandWhitelistEntry(
        id: id ?? this.id,
        label: label ?? this.label,
        path: path ?? this.path,
        args: args ?? this.args,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'path': path,
        'args': args,
      };

  factory CommandWhitelistEntry.fromJson(Map<String, dynamic> json) =>
      CommandWhitelistEntry(
        id: asStringOrNull(json['id']) ?? '',
        label: asStringOrNull(json['label']) ?? '',
        path: asStringOrNull(json['path']) ?? '',
        args: (json['args'] is List ? json['args'] as List : const [])
            .whereType<String>()
            .toList(),
      );
}
