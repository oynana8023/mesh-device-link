import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 常用预设组合键，供一键下发。
class PresetShortcut {
  final String label;
  final ShortcutChord chord;
  final IconData icon;

  const PresetShortcut(this.label, this.chord, this.icon);
}

/// 预设快捷键集合（锁屏 / 显示桌面 / 切窗口 / 复制 / 粘贴 / 任务管理器），
/// 标签按当前语言字典在 build 期生成。
List<PresetShortcut> presetShortcuts(UiStringsDictionary strings) => [
      PresetShortcut(strings.presetLock, ShortcutChord(meta: true, key: 'l'),
          Icons.lock_outline),
      PresetShortcut(strings.presetShowDesktop,
          ShortcutChord(meta: true, key: 'd'), Icons.desktop_mac_outlined),
      PresetShortcut(strings.presetSwitchWindow,
          ShortcutChord(alt: true, key: 'tab'), Icons.swap_horiz),
      PresetShortcut(strings.presetCopy, ShortcutChord(ctrl: true, key: 'c'),
          Icons.content_copy),
      PresetShortcut(strings.presetPaste, ShortcutChord(ctrl: true, key: 'v'),
          Icons.content_paste),
      PresetShortcut(strings.presetTaskManager,
          ShortcutChord(ctrl: true, shift: true, key: 'esc'), Icons.speed),
    ];

/// 快捷键 + 自定义动作面板：网格按钮，点击分别回传组合键或快捷动作。
class QuickActionPanel extends StatelessWidget {
  final List<QuickAction> actions;
  final void Function(ShortcutChord chord)? onShortcut;
  final void Function(QuickAction action)? onQuickAction;

  /// 判断某个自定义动作当前是否真的能执行（如命令白名单条目被删掉了）。
  ///
  /// 返回 false 的按钮会置灰并给出 [unavailableHint]，
  /// 而不是让用户点了才发现「什么都没发生」。
  final bool Function(QuickAction action)? isActionRunnable;

  /// 动作不可运行时的提示文案。
  final String? unavailableHint;

  const QuickActionPanel({
    super.key,
    this.actions = const [],
    this.onShortcut,
    this.onQuickAction,
    this.isActionRunnable,
    this.unavailableHint,
  });

  @override
  Widget build(BuildContext context) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final presets = presetShortcuts(strings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final preset in presets)
              _ActionButton(
                label: preset.label,
                icon: preset.icon,
                enabled: onShortcut != null,
                onTap:
                    onShortcut == null ? null : () => onShortcut!(preset.chord),
              ),
          ],
        ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final action in actions)
                Builder(builder: (context) {
                  final runnable = isActionRunnable?.call(action) ?? true;
                  final enabled = onQuickAction != null && runnable;
                  final button = _ActionButton(
                    label: action.label,
                    icon: _iconFor(action),
                    enabled: enabled,
                    onTap: enabled ? () => onQuickAction!(action) : null,
                  );
                  if (runnable || unavailableHint == null) return button;
                  return Tooltip(message: unavailableHint!, child: button);
                }),
            ],
          ),
        ],
      ],
    );
  }

  IconData _iconFor(QuickAction action) => switch (action.kind) {
        QuickActionKind.shortcut => Icons.bolt,
        QuickActionKind.launchApp => Icons.apps_outlined,
        QuickActionKind.openUrl => Icons.link,
        QuickActionKind.runCommand => Icons.terminal_outlined,
      };
}

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool enabled;

  const _ActionButton({
    required this.label,
    required this.icon,
    this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: GlassPanel(
        onTap: enabled ? onTap : null,
        pressedFeedback: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: DSTheme.primary),
            const SizedBox(width: 8),
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
