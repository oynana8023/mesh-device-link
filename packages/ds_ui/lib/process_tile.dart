import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';
import 'glass_panel.dart';

/// 看板进程列表条目：名称、PID、CPU / 内存占用、前台后台徽标。
class ProcessTile extends StatelessWidget {
  final String name;
  final int? pid;
  final double cpuPercent;
  final double memoryMb;
  final bool foreground;
  final String? packageName;

  const ProcessTile({
    super.key,
    required this.name,
    this.pid,
    this.cpuPercent = 0,
    this.memoryMb = 0,
    this.foreground = false,
    this.packageName,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = foreground ? DSTheme.primary : DSTheme.textSecondary;
    final subtitle = <String>[
      if (pid != null) 'PID $pid',
      if (packageName != null && packageName!.isNotEmpty) packageName!,
    ].join(' · ');

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              foreground ? Icons.apps : Icons.layers,
              color: accent,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name,
                    style: theme.textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.labelSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${cpuPercent.toStringAsFixed(1)}% CPU',
                  style: theme.textTheme.bodyMedium),
              const SizedBox(height: 2),
              Text('${memoryMb.toStringAsFixed(0)} MB',
                  style: theme.textTheme.labelSmall),
            ],
          ),
        ],
      ),
    );
  }
}
