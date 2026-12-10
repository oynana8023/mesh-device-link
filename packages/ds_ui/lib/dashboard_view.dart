import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';
import 'dashboard_data.dart';
import 'ds_toggle.dart';
import 'glass_panel.dart';
import 'metric_card.dart';
import 'process_tile.dart';
import 'section_header.dart';

/// 双端复用的看板骨架：本机概览指标网格 + 进程列表 + 配对设备 + 自启设置。
///
/// 数据全部由调用方映射注入；组件自身不生成演示读数，未接入的分区传空列表。
class DashboardView extends StatelessWidget {
  /// 端标识标题，如 "DeviceMesh · Android"。
  final String title;

  final List<MetricData> metrics;
  final List<ProcessData> processes;
  final List<PeerData> peers;
  final List<BluetoothData> bluetooths;

  /// 开机自启开关状态（默认关闭，由用户决定）。
  final bool autoStart;
  final ValueChanged<bool> onAutoStartChanged;
  final VoidCallback? onPairPressed;

  const DashboardView({
    super.key,
    required this.title,
    required this.metrics,
    required this.processes,
    required this.peers,
    this.bluetooths = const [],
    required this.autoStart,
    required this.onAutoStartChanged,
    this.onPairPressed,
  });

  @override
  Widget build(BuildContext context) {
    return DSBackgroundGradient(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: Text(title),
          actions: [
            IconButton(
              tooltip: '配对设备',
              onPressed: onPairPressed,
              icon: const Icon(Icons.add_link),
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final crossCount = constraints.maxWidth > 900
                ? 3
                : constraints.maxWidth > 560
                    ? 2
                    : 2;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionHeader(title: '本机概览'),
                  GridView.count(
                    crossAxisCount: crossCount,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 1.3,
                    children: [
                      for (final m in metrics)
                        MetricCard(
                          label: m.label,
                          value: m.value,
                          unit: m.unit,
                          icon: m.icon,
                          accent: m.accent,
                          ratio: m.ratio,
                          subtitle: m.subtitle,
                        ),
                    ],
                  ),
                  SectionHeader(title: '后台进程'),
                  if (processes.isEmpty)
                    const _EmptyHint(text: '暂无进程数据，接入采集通道后展示')
                  else
                    ...processes.map((p) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ProcessTile(
                            name: p.name,
                            pid: p.pid,
                            cpuPercent: p.cpuPercent,
                            memoryMb: p.memoryMb,
                            foreground: p.foreground,
                            packageName: p.packageName,
                          ),
                        )),
                  SectionHeader(title: '蓝牙外设'),
                  if (bluetooths.isEmpty)
                    const _EmptyHint(text: '暂无已连接的蓝牙设备')
                  else
                    ...bluetooths.map((b) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _BluetoothRow(device: b),
                        )),
                  SectionHeader(title: '已配对设备'),
                  if (peers.isEmpty)
                    const _EmptyHint(text: '还没有已配对设备，点击右上角扫码或输入配对码')
                  else
                    ...peers.map((p) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _PeerRow(peer: p),
                        )),
                  SectionHeader(title: '设置'),
                  _SettingsCard(
                    autoStart: autoStart,
                    onChanged: onAutoStartChanged,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PeerRow extends StatelessWidget {
  final PeerData peer;

  const _PeerRow({required this.peer});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(
            peer.online ? Icons.devices : Icons.devices_outlined,
            color: peer.online ? DSTheme.success : DSTheme.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(peer.name, style: theme.textTheme.titleMedium),
                Text(peer.deviceId, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          Text(
            peer.online ? '在线' : '离线',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: peer.online ? DSTheme.success : DSTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _BluetoothRow extends StatelessWidget {
  final BluetoothData device;

  const _BluetoothRow({required this.device});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = device.batteryPercent != null
        ? '${device.kind} · 电量 ${device.batteryPercent}%'
        : device.kind;
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(
            Icons.bluetooth,
            color:
                device.connected ? DSTheme.primary : DSTheme.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(device.name, style: theme.textTheme.titleMedium),
                Text(subtitle, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          Text(
            device.connected ? '已连接' : '未连接',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: device.connected
                  ? DSTheme.success
                  : DSTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  final bool autoStart;
  final ValueChanged<bool> onChanged;

  const _SettingsCard({required this.autoStart, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DSToggle(
            label: '开机自动启动',
            value: autoStart,
            onChanged: onChanged,
          ),
          const SizedBox(height: 6),
          Text(
            '是否随系统启动由你决定；关闭后不写入自启项，卸载时一并清理。',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;

  const _EmptyHint({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 18, color: DSTheme.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
