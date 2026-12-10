import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';

/// 对端通知条目行（只读，不含回复 / 删除入口）。
class NotificationTile extends StatelessWidget {
  final DeviceNotification notification;

  /// 设备展示名；为空时回落内部 deviceId。
  final String? sourceLabel;

  const NotificationTile(
      {super.key, required this.notification, this.sourceLabel});

  IconData get _icon => switch (notification.kind) {
        NotificationKind.message => Icons.chat_bubble_outline,
        NotificationKind.call => Icons.call_outlined,
        NotificationKind.alert => Icons.warning_amber_outlined,
        NotificationKind.media => Icons.play_circle_outline,
        NotificationKind.other => Icons.notifications_none,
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

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: DSTheme.peach.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(_icon, color: DSTheme.peach, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(notification.title,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    Text(_formatTime(notification.timestamp),
                        style: theme.textTheme.labelSmall),
                  ],
                ),
                if (notification.body.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(notification.body,
                      style: theme.textTheme.labelSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ],
                const SizedBox(height: 2),
                Text(
                    '${notification.appName} · ${sourceLabel ?? notification.deviceId}',
                    style: theme.textTheme.labelSmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
