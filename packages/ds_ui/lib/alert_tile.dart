import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';

/// 告警事件条目。
class AlertTile extends StatelessWidget {
  final AlertEvent event;

  /// 设备展示名；为空时回落内部 deviceId。
  final String? sourceLabel;

  const AlertTile({super.key, required this.event, this.sourceLabel});

  Color get _color => switch (event.level) {
        AlertLevel.info => DSTheme.primary,
        AlertLevel.warning => DSTheme.warning,
        AlertLevel.critical => DSTheme.danger,
      };

  String get _levelLabel => switch (event.level) {
        AlertLevel.info => '信息',
        AlertLevel.warning => '警告',
        AlertLevel.critical => '严重',
      };

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.month}/${dt.day} $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(event.message, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  '${sourceLabel ?? event.deviceId} · ${_formatTime(event.timestamp)}',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: _color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _levelLabel,
              style: theme.textTheme.labelSmall?.copyWith(color: _color),
            ),
          ),
        ],
      ),
    );
  }
}
