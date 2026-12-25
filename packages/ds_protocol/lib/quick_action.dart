import 'enum_decode.dart';

/// 快捷动作类型。
enum QuickActionKind {
  /// 组合快捷键
  shortcut,

  /// 启动本机应用 / 可执行文件
  launchApp,

  /// 打开网址
  openUrl,

  /// 运行本地脚本 / 命令（受控白名单）
  runCommand,
}

/// 一组组合键修饰键。
class ShortcutChord {
  final bool ctrl;
  final bool alt;
  final bool shift;
  final bool meta;

  /// 主键，如 `c`、`tab`、`d`、`enter`。
  final String key;

  const ShortcutChord({
    this.ctrl = false,
    this.alt = false,
    this.shift = false,
    this.meta = false,
    required this.key,
  });

  /// 修饰键顺序规范化后的可读串，如 `ctrl+shift+p`。
  String get label {
    final parts = <String>[
      if (ctrl) 'ctrl',
      if (alt) 'alt',
      if (shift) 'shift',
      if (meta) 'meta',
      key,
    ];
    return parts.join('+');
  }

  Map<String, dynamic> toJson() => {
        'ctrl': ctrl,
        'alt': alt,
        'shift': shift,
        'meta': meta,
        'key': key,
      };

  factory ShortcutChord.fromJson(Map<String, dynamic> json) => ShortcutChord(
        ctrl: asBoolOr(json['ctrl'], false),
        alt: asBoolOr(json['alt'], false),
        shift: asBoolOr(json['shift'], false),
        meta: asBoolOr(json['meta'], false),
        key: asStringOrNull(json['key']) ?? '',
      );
}

/// 用户自定义的一键快捷动作。
class QuickAction {
  final String id;
  final String label;
  final QuickActionKind kind;

  /// 组合键（kind 为 shortcut 时）。
  final ShortcutChord? shortcut;

  /// 目标：应用路径 / 网址 / 命令（其余 kind 时）。
  final String? target;

  /// 图标提示名，供 UI 选择图标。
  final String? iconHint;

  const QuickAction({
    required this.id,
    required this.label,
    required this.kind,
    this.shortcut,
    this.target,
    this.iconHint,
  });

  QuickAction copyWith({
    String? id,
    String? label,
    QuickActionKind? kind,
    ShortcutChord? shortcut,
    String? target,
    String? iconHint,
  }) =>
      QuickAction(
        id: id ?? this.id,
        label: label ?? this.label,
        kind: kind ?? this.kind,
        shortcut: shortcut ?? this.shortcut,
        target: target ?? this.target,
        iconHint: iconHint ?? this.iconHint,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'kind': kind.name,
        'shortcut': shortcut?.toJson(),
        'target': target,
        'iconHint': iconHint,
      };

  factory QuickAction.fromJson(Map<String, dynamic> json) => QuickAction(
        id: asStringOrNull(json['id']) ?? '',
        label: asStringOrNull(json['label']) ?? '',
        kind: decodeEnum(
          QuickActionKind.values,
          asStringOrNull(json['kind']),
          QuickActionKind.shortcut,
        ),
        shortcut: json['shortcut'] is Map
            ? ShortcutChord.fromJson(
                (json['shortcut'] as Map).cast<String, dynamic>())
            : null,
        target: asStringOrNull(json['target']),
        iconHint: asStringOrNull(json['iconHint']),
      );
}
