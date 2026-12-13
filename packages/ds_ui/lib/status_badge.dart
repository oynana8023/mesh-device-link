import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'l10n/ui_localizations.dart';

/// 连接状态徽标：在线 / 离线 + 通道类型 + 可选延迟。
class ConnectionBadge extends StatelessWidget {
  final bool online;
  final ChannelMode channel;
  final int? latencyMs;

  const ConnectionBadge({
    super.key,
    required this.online,
    this.channel = ChannelMode.unknown,
    this.latencyMs,
  });

  Color get _color {
    if (!online) return DSTheme.danger;
    return channel == ChannelMode.relay ? DSTheme.warning : DSTheme.mint;
  }

  @override
  Widget build(BuildContext context) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final label = strings.channelBadgeLabel(channel, online: online);
    final latency = latencyMs;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: _color)),
          if (online && latency != null) ...[
            const SizedBox(width: 6),
            Text('${latency}ms',
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: DSTheme.textSecondary)),
          ],
        ],
      ),
    );
  }
}
