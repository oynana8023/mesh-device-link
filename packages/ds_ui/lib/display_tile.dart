import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'l10n/ui_localizations.dart';
import 'app_theme.dart';
import 'glass_panel.dart';

/// 显示器条目：名称、分辨率、主屏标记、可选亮度。
class DisplayTile extends StatelessWidget {
  final DisplayInfo display;

  const DisplayTile({super.key, required this.display});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final resolution = display.widthPx > 0 && display.heightPx > 0
        ? '${display.widthPx} × ${display.heightPx}'
        : strings.unknownResolution;
    final brightness = display.brightnessPercent;

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: DSTheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.monitor, color: DSTheme.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        display.name.isEmpty
                            ? strings.unnamedDisplay
                            : display.name,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (display.primary) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: DSTheme.mint.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(strings.primaryTag,
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: DSTheme.mint)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(resolution, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          if (brightness != null)
            Text(
              strings.brightnessLabel(brightness.toStringAsFixed(0)),
              style: theme.textTheme.bodyMedium,
            ),
        ],
      ),
    );
  }
}
