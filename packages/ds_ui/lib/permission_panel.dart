import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'l10n/ui_localizations.dart';
import 'glass_panel.dart';

/// 按等级分组的授权面板：选择基础 / 二级 / 全部档位，二次确认后应用。
///
/// 档位与权限位的映射见 [PermissionLevel] 与 `permissionsForLevel`；
/// 远程关机在任何档位都不开放（架构红线）。
class PermissionPanel extends StatelessWidget {
  final PermissionSet granted;
  final ValueChanged<PermissionLevel> onApplyLevel;

  const PermissionPanel({
    super.key,
    required this.granted,
    required this.onApplyLevel,
  });

  @override
  Widget build(BuildContext context) {
    final current = granted.level;
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final level in PermissionLevel.values)
            _LevelTile(
              level: level,
              selected: current == level,
              onTap: () => _confirm(context, level),
            ),
          const SizedBox(height: 8),
          _GrantedGroups(granted: granted),
        ],
      ),
    );
  }

  void _confirm(BuildContext context, PermissionLevel level) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.confirmTitle(level.label)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(level.description),
            const SizedBox(height: 8),
            Text(
              _riskHint(level, strings),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: DSTheme.danger,
                  ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              onApplyLevel(level);
            },
            child: Text(strings.confirmAuthorize),
          ),
        ],
      ),
    );
  }

  String _riskHint(PermissionLevel level, UiStringsDictionary strings) =>
      switch (level) {
        PermissionLevel.basic => strings.riskBasic,
        PermissionLevel.standard => strings.riskStandard,
        PermissionLevel.full => strings.riskFull,
      };
}

/// 单档选项卡片。
class _LevelTile extends StatelessWidget {
  final PermissionLevel level;
  final bool selected;
  final VoidCallback onTap;

  const _LevelTile({
    required this.level,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = selected ? DSTheme.primary : DSTheme.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: GlassPanel(
        onTap: onTap,
        pressedFeedback: true,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: accent,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(level.label, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    level.description,
                    style: theme.textTheme.labelSmall,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 当前已授权权限按等级分组的只读标签。
class _GrantedGroups extends StatelessWidget {
  final PermissionSet granted;

  const _GrantedGroups({required this.granted});

  @override
  Widget build(BuildContext context) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final byLevel = <PermissionLevel, List<Permission>>{};
    for (final permission in granted.values) {
      final level = levelOfPermission(permission);
      byLevel.putIfAbsent(level, () => []).add(permission);
    }

    if (byLevel.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: DSTheme.glassOf(context)),
        const SizedBox(height: 6),
        for (final entry in byLevel.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${entry.key.label}${strings.grantedSuffix}',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final permission in entry.value)
                      _PermissionChip(
                          label: strings.permissionLabel(permission)),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PermissionChip extends StatelessWidget {
  final String label;

  const _PermissionChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: DSTheme.glassOf(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}
