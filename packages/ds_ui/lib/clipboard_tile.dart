import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 跨设备剪贴板条目行。
class ClipboardTile extends StatelessWidget {
  final ClipboardEntry entry;
  final VoidCallback? onTap;

  /// 设备展示名；为空时回落内部 deviceId。
  final String? sourceLabel;

  const ClipboardTile({
    super.key,
    required this.entry,
    this.onTap,
    this.sourceLabel,
  });

  IconData get _icon => switch (entry.kind) {
        ClipboardKind.text => Icons.text_fields,
        ClipboardKind.image => Icons.image_outlined,
        ClipboardKind.link => Icons.link,
        ClipboardKind.unknown => Icons.content_paste,
      };

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final body = entry.preview ?? entry.text ?? strings.clipboardImage;

    return GlassPanel(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: DSTheme.lavender.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_icon, color: DSTheme.lavender, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(body,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                    '${sourceLabel ?? entry.deviceId} · ${_formatTime(entry.timestamp)}',
                    style: theme.textTheme.labelSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
