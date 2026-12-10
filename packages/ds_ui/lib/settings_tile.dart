import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'ds_toggle.dart';
import 'glass_panel.dart';

/// 带副标题的设置开关行；[onChanged] 为 null 时置灰禁用。
class SettingsTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const SettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = onChanged == null;
    final secondary = theme.textTheme.labelSmall;
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: disabled ? DSTheme.textSecondary : null,
                    )),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!,
                      style: secondary?.copyWith(
                        color: disabled ? DSTheme.textSecondary : null,
                      )),
                ],
              ],
            ),
          ),
          DSToggle(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}
