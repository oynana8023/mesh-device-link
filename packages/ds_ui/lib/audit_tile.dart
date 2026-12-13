import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/app_strings.dart';
import 'l10n/ui_localizations.dart';

/// 操作审计条目（只读）：动作、结果徽标、发起 / 被控、时间与通道。
class AuditTile extends StatelessWidget {
  final AuditEntry entry;

  /// 发起方 / 被控方展示名（应用层回落本机或设备标识）。
  final String? actorLabel;
  final String? targetLabel;

  const AuditTile({
    super.key,
    required this.entry,
    this.actorLabel,
    this.targetLabel,
  });

  Color get _resultColor => switch (entry.result) {
        AuditResult.success => DSTheme.success,
        AuditResult.denied => DSTheme.warning,
        AuditResult.failed => DSTheme.danger,
      };

  String _formatTime(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final actionLabel = strings.auditActionLabel(entry.action);
    final resultLabel = strings.auditResultLabel(entry.result);
    final target = targetLabel ?? entry.targetDeviceId;
    final time = _formatTime(entry.timestamp);

    final subtitle = <String>[
      if (target.isNotEmpty) target,
      if (time.isNotEmpty) time,
      if (entry.channel != 'unknown' && entry.channel.isNotEmpty)
        entry.channel == 'lan'
            ? AppStrings.channelLan
            : AppStrings.channelRelay,
    ];
    final detail = <String>[
      if (entry.errorCode != null && entry.errorCode!.isNotEmpty)
        '${AppStrings.errorPrefix}${entry.errorCode}',
      if (entry.summary != null && entry.summary!.isNotEmpty) entry.summary!,
    ];

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        actionLabel,
                        style: theme.textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: _resultColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(resultLabel,
                          style: theme.textTheme.labelSmall
                              ?.copyWith(color: _resultColor)),
                    ),
                  ],
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle.join(' · '), style: theme.textTheme.labelSmall),
                ],
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(detail.join(' · '),
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: DSTheme.textSecondary)),
                ],
              ],
            ),
          ),
          Icon(Icons.receipt_long, color: DSTheme.textSecondary, size: 18),
        ],
      ),
    );
  }
}
