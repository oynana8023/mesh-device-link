import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'ds_toggle.dart';
import 'glass_panel.dart';

/// 外设角色中文标签。
String peripheralRoleLabel(PeripheralRole role) => switch (role) {
      PeripheralRole.camera => '外置摄像头',
      PeripheralRole.microphone => '外置麦克风',
      PeripheralRole.speaker => '外置喇叭',
      PeripheralRole.radio => '收音机扩展',
    };

IconData _roleIcon(PeripheralRole role) => switch (role) {
      PeripheralRole.camera => Icons.videocam,
      PeripheralRole.microphone => Icons.mic,
      PeripheralRole.speaker => Icons.volume_up,
      PeripheralRole.radio => Icons.radio,
    };

/// 外设复用角色卡片：展示角色可用性与连接开关。
class PeripheralCard extends StatelessWidget {
  final PeripheralRole role;
  final bool available;
  final bool active;
  final ValueChanged<bool>? onToggle;

  const PeripheralCard({
    super.key,
    required this.role,
    this.available = false,
    this.active = false,
    this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = available ? DSTheme.mint : DSTheme.textSecondary;

    return GlassPanel(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(_roleIcon(role), color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(peripheralRoleLabel(role),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  available ? '设备可用' : '当前设备不支持',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
          DSToggle(
            value: active && available,
            onChanged: available ? onToggle : null,
          ),
        ],
      ),
    );
  }
}
