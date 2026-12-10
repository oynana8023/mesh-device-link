import 'package:material_ui/material_ui.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

import 'mesh_repository.dart';
import 'touchpad_screen.dart';

IconData _metricIcon(String key) {
  if (key.startsWith('cpu')) return Icons.memory;
  if (key.startsWith('gpu')) return Icons.graphic_eq;
  if (key.startsWith('memory')) return Icons.storage;
  if (key.startsWith('fan')) return Icons.rotate_right;
  if (key.startsWith('battery')) return Icons.battery_full;
  if (key.startsWith('disk') || key.startsWith('storage'))
    return Icons.sd_storage;
  if (key.contains('temperature')) return Icons.thermostat;
  if (key.startsWith('network')) return Icons.wifi;
  if (key.startsWith('power')) return Icons.bolt;
  return Icons.insights;
}

Color _metricAccent(String key) {
  if (key.startsWith('cpu')) return DSTheme.primary;
  if (key.startsWith('gpu')) return DSTheme.lavender;
  if (key.startsWith('memory')) return DSTheme.mint;
  if (key.startsWith('fan')) return DSTheme.peach;
  if (key.startsWith('battery')) return DSTheme.success;
  return DSTheme.seedColor;
}

String _formatValue(double value) => value.truncateToDouble() == value
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(1);

String _bluetoothKindLabel(BluetoothKind kind) => switch (kind) {
      BluetoothKind.headset => '耳机',
      BluetoothKind.speaker => '音箱',
      BluetoothKind.input => '输入设备',
      BluetoothKind.other => '其他',
      BluetoothKind.unknown => '未知',
    };

String _deviceTypeLabel(DeviceType type) => switch (type) {
      DeviceType.windows => 'Windows 电脑',
      DeviceType.android => 'Android 手机',
      DeviceType.unknown => '未知设备',
    };

String _transferStatusLabel(TransferStatus status) => switch (status) {
      TransferStatus.queued => '排队中',
      TransferStatus.transferring => '传输中',
      TransferStatus.paused => '已暂停',
      TransferStatus.done => '已完成',
      TransferStatus.failed => '失败',
      TransferStatus.canceled => '已取消',
    };

MetricData _toMetricData(TelemetryMetric m) => MetricData(
      label: m.label ?? m.key,
      value: _formatValue(m.value),
      unit: m.unit,
      icon: _metricIcon(m.key),
      accent: _metricAccent(m.key),
      ratio: m.unit == '%' ? m.value / 100 : null,
    );

class OverviewPage extends StatelessWidget {
  final MeshRepository repository;

  const OverviewPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final info = context.responsive(repository.platform);
    final peer = repository.selectedPeer;
    final peerId = peer?.device.deviceId;
    // 本机指标来自本机采集分区；对端进程 / 蓝牙 / 媒体跟随当前选中对端。
    final metrics = repository
        .metricsOf(repository.localDeviceId)
        .map(_toMetricData)
        .toList();
    final processes = peer == null
        ? <ProcessData>[]
        : repository
            .processesOf(peer.device.deviceId)
            .map((p) => ProcessData(
                  name: p.name,
                  pid: p.pid,
                  cpuPercent: p.cpuPercent,
                  memoryMb: p.memoryMb,
                  foreground: p.foreground,
                  packageName: p.packageName,
                ))
            .toList();
    final bluetooth = peer == null
        ? <BluetoothData>[]
        : repository
            .bluetoothOf(peer.device.deviceId)
            .map((b) => BluetoothData(
                  name: b.name,
                  kind: _bluetoothKindLabel(b.kind),
                  connected: b.connected,
                  batteryPercent: b.batteryPercent,
                ))
            .toList();
    final summary = peerId == null ? null : repository.summaryOf(peerId);
    final media = peerId == null ? null : repository.mediaOf(peerId);
    final link = repository.linkStatus;
    final canControl = link == MeshLinkStatus.online &&
        peerId != null &&
        (peer?.online ?? false);
    final busy = peerId != null && repository.hasInFlight(peerId);

    final sideBySide = info.twoColumnContent;
    // 双栏时主列收窄，网格最多两列，避免卡片被挤扁。
    final mainColumns =
        sideBySide && info.metricColumns > 2 ? 2 : info.metricColumns;

    final mainChildren = <Widget>[
      _LinkBanner(repository: repository),
      if (peer != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              ConnectionBadge(
                online: peer.online,
                channel: peer.device.channel,
                latencyMs: repository.latencyOf(peer.device.deviceId),
              ),
              const Spacer(),
              if (summary != null)
                _SummaryChip(text: _formatUptime(summary.uptimeMs)),
            ],
          ),
        ),
      const SectionHeader(title: '本机概览'),
      if (metrics.isEmpty)
        const _EmptyHint(text: '暂无遥测数据，接入采集通道后展示')
      else
        GridView.count(
          crossAxisCount: mainColumns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: info.tightHeight ? 1.15 : 1.3,
          children: metrics
              .map((m) => MetricCard(
                    label: m.label,
                    value: m.value,
                    unit: m.unit,
                    icon: m.icon,
                    accent: m.accent,
                    ratio: m.ratio,
                    subtitle: m.subtitle,
                  ))
              .toList(),
        ),
      const SectionHeader(title: '趋势'),
      _TrendSection(repository: repository, peerId: peerId),
      const SectionHeader(title: '媒体'),
      MediaControlBar(
        state: media,
        busy: busy,
        onPrev: canControl
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPrevious)
            : null,
        onPlayPause: canControl
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPlayPause)
            : null,
        onNext: canControl
            ? () =>
                _dispatch(context, repository, peerId, DeviceCommand.mediaNext)
            : null,
        onMute: canControl
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaMuteToggle)
            : null,
      ),
      const SectionHeader(title: '快捷动作'),
      GlassPanel(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => TouchpadScreen(repository: repository),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          children: [
            const Icon(Icons.touch_app_outlined, color: DSTheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child:
                  Text('触摸板模式', style: Theme.of(context).textTheme.titleMedium),
            ),
            const Icon(Icons.chevron_right, color: DSTheme.textSecondary),
          ],
        ),
      ),
      const SizedBox(height: 12),
      QuickActionPanel(
        actions: repository.quickActions,
        onShortcut: canControl
            ? (chord) => _dispatch(context, repository, peerId,
                DeviceCommand.sendShortcut, {'chord': chord.toJson()})
            : null,
        onQuickAction: canControl
            ? (action) => _dispatch(
                context,
                repository,
                peerId,
                DeviceCommand.runQuickAction,
                {'actionId': action.id, 'target': action.target})
            : null,
      ),
    ];

    final sideChildren = <Widget>[
      const SectionHeader(title: '后台进程'),
      if (processes.isEmpty)
        const _EmptyHint(text: '暂无进程数据')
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
      const SectionHeader(title: '蓝牙外设'),
      if (bluetooth.isEmpty)
        const _EmptyHint(text: '暂无已连接的蓝牙设备')
      else
        ...bluetooth.map((b) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _BluetoothRow(device: b),
            )),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: mainChildren,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 300,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sideChildren,
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [...mainChildren, ...sideChildren],
            ),
    );
  }

  /// 下发命令并按回执呈现提示：失败 / 超时 / 无响应给出可见反馈，成功不打扰。
  static Future<void> _dispatch(
    BuildContext context,
    MeshRepository repository,
    String? peerId,
    DeviceCommand command, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (peerId == null) return;
    final receipt = await repository.sendCommand(peerId, command, args);
    if (!context.mounted) return;
    final message = _receiptMessage(receipt);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// 回执 → 可读提示文案；成功返回 null（不弹提示）。
  static String? _receiptMessage(CommandReceipt receipt) =>
      receiptMessage(receipt);
}

/// 关键指标趋势曲线区块：仅展示已有样本的指标。
class _TrendSection extends StatelessWidget {
  final MeshRepository repository;
  final String? peerId;

  const _TrendSection({required this.repository, this.peerId});

  static const _watchKeys = [
    'cpu.usage',
    'cpu.temperature',
    'gpu.usage',
    'memory.used',
    'fan.speed',
  ];

  @override
  Widget build(BuildContext context) {
    final pid = peerId;
    if (pid == null) {
      return const _EmptyHint(text: '暂无历史趋势');
    }
    final series = _watchKeys
        .map((key) => repository.seriesOf(pid, key))
        .where((s) => s.points.isNotEmpty)
        .toList();
    if (series.isEmpty) {
      return const _EmptyHint(text: '采集一段时间后展示趋势曲线');
    }
    return Column(
      children: [
        for (final s in series)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassPanel(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.label ?? s.key,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  TrendChart(
                    values: s.values,
                    color: _metricAccent(s.key),
                    height: 64,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String text;

  const _SummaryChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: DSTheme.glass,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

String _formatUptime(int ms) {
  final minutes = ms ~/ 60000;
  if (minutes < 60) return '运行 ${minutes} 分钟';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return '运行 ${hours} 小时 ${rest} 分';
}

class DevicesPage extends StatelessWidget {
  final MeshRepository repository;

  const DevicesPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final peers = repository.peers;
    final pending = repository.pendingPairings;
    return Column(
      children: [
        SectionHeader(
          title: '设备',
          trailing: IconButton(
            tooltip: '配对 / 手动加入',
            onPressed: () => _openPairing(context),
            icon: const Icon(Icons.person_add),
          ),
        ),
        if (pending.isNotEmpty)
          ...pending.map((req) => _PendingPairingCard(
                request: req,
                onAccept: () => repository.respondPairing(req.requestId, true),
                onDecline: () =>
                    repository.respondPairing(req.requestId, false),
              )),
        if (peers.isEmpty)
          const Expanded(
            child: _CenterEmpty(
              icon: Icons.devices,
              title: '还没有已配对设备',
              hint: '点右上角按钮，用配对码把其他设备加入网格',
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: peers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final session = peers[index];
                final peer = session.device;
                final selected = repository.selectedPeerId == peer.deviceId;
                return GlassPanel(
                  onTap: () => repository.selectPeer(peer.deviceId),
                  accent: selected ? DSTheme.primary : null,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            peer.online
                                ? Icons.devices
                                : Icons.devices_outlined,
                            color: peer.online
                                ? DSTheme.success
                                : DSTheme.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(peer.info.displayName,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                Text(
                                    peer.info.systemVersion.isEmpty
                                        ? _deviceTypeLabel(peer.info.type)
                                        : '${_deviceTypeLabel(peer.info.type)} · ${peer.info.systemVersion}',
                                    style:
                                        Theme.of(context).textTheme.labelSmall),
                              ],
                            ),
                          ),
                          if (selected)
                            Icon(Icons.check_circle,
                                color: DSTheme.primary, size: 20),
                          ConnectionBadge(
                            online: session.online,
                            channel: peer.channel,
                            latencyMs: repository.latencyOf(peer.deviceId),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      PermissionPanel(
                        granted: peer.permissions,
                        onApplyLevel: (level) => repository
                            .applyPermissionLevel(peer.deviceId, level),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void _openPairing(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => PairingDialog(repository: repository),
    );
  }
}

/// 待确认配对邀请卡片：接受以 basic 权限纳入，拒绝则移除。
class _PendingPairingCard extends StatelessWidget {
  final PairingRequest request;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const _PendingPairingCard({
    required this.request,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const Icon(Icons.person_add, color: DSTheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${request.displayName} 请求加入网格',
                    style: Theme.of(context).textTheme.titleMedium),
                Text('配对后默认仅允许查看遥测',
                    style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
          TextButton(onPressed: onDecline, child: const Text('拒绝')),
          ElevatedButton(onPressed: onAccept, child: const Text('接受')),
        ],
      ),
    );
  }
}

class FilesPage extends StatelessWidget {
  final MeshRepository repository;

  const FilesPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final peer = repository.selectedPeer;
    final dir = peer == null ? null : repository.dirOf(peer.device.deviceId);
    final transfers = repository.transfers;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(title: '共享目录（只读）'),
          if (dir == null || dir.entries.isEmpty)
            const _EmptyHint(text: '暂无目录内容，选择对端设备后浏览共享文件')
          else
            ...dir.entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FileBrowseTile(entry: e),
                )),
          const SectionHeader(title: '传输任务'),
          if (transfers.isEmpty)
            const _EmptyHint(text: '暂无文件传输任务')
          else
            ...transfers.map((t) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GlassPanel(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.file_copy, color: DSTheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(t.name,
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(_transferStatusLabel(t.status),
                                  style:
                                      Theme.of(context).textTheme.labelSmall),
                            ],
                          ),
                        ),
                        if (t.progress != null)
                          Text('${(t.progress! * 100).toStringAsFixed(0)}%',
                              style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                )),
          const SectionHeader(title: '剪贴板'),
          if (repository.clipboard.isEmpty)
            const _EmptyHint(text: '跨设备复制的文本 / 链接会出现在这里')
          else
            ...repository.clipboard.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipboardTile(
                    entry: c,
                    sourceLabel: repository.displayNameOf(c.deviceId),
                  ),
                )),
        ],
      ),
    );
  }
}

class AlertsPage extends StatelessWidget {
  final MeshRepository repository;

  const AlertsPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final alerts = repository.alerts;
    final notifications = repository.notifications;

    if (alerts.isEmpty && notifications.isEmpty) {
      return const _CenterEmpty(
        icon: Icons.notifications_none,
        title: '暂无提醒',
        hint: '过热、占用异常、电量异常等提醒会出现在这里',
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notifications.isNotEmpty) ...[
            const SectionHeader(title: '设备通知'),
            ...notifications.map((n) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: NotificationTile(
                    notification: n,
                    sourceLabel: repository.displayNameOf(n.deviceId),
                  ),
                )),
          ],
          const SectionHeader(title: '告警事件'),
          if (alerts.isEmpty)
            const _EmptyHint(text: '暂无告警事件')
          else
            ...alerts.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AlertTile(
                    event: e,
                    sourceLabel: repository.displayNameOf(e.deviceId),
                  ),
                )),
        ],
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  final MeshRepository repository;

  const SettingsPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final settings = repository.settings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SectionHeader(title: '通用'),
        SettingsTile(
          title: '开机自动启动',
          subtitle: '是否随系统启动由你决定；卸载时一并清理',
          value: settings.autoStart,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(autoStart: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: '遥测共享',
          subtitle: '允许对端查看本机状态指标',
          value: settings.telemetryShare,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(telemetryShare: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: '局域网可发现',
          subtitle: '允许同网设备搜索到本机',
          value: settings.discoverable,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(discoverable: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: '剪贴板同步',
          subtitle: '跨设备共享剪贴板内容',
          value: settings.clipboardSync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(clipboardSync: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: '通知流转',
          subtitle: '通知跨设备转发',
          value: settings.notifySync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(notifySync: v)),
        ),
        const SizedBox(height: 12),
        RelayUrlField(
          initialValue: settings.relayBaseUrl,
          onSubmitted: (url) => repository.updateSettings(
            settings.copyWith(relayBaseUrl: url.trim()),
          ),
        ),
        const SectionHeader(title: '维护'),
        GlassPanel(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.delete_outline, color: DSTheme.danger),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('卸载应用',
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      repository.platform == AppPlatformKind.desktop
                          ? '桌面卸载随原生侧车落地，当前暂不可用'
                          : '将移除应用、配置与配对记录，并调起系统卸载',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: repository.platform == AppPlatformKind.desktop
                    ? null
                    : () => _confirmUninstall(context),
                child: const Text('卸载'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _confirmUninstall(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('卸载 DeviceMesh？'),
        content: const Text(
          '将移除应用本体、本地配置与本机保存的配对记录。确认后调起系统卸载流程。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              final receipt = await repository.uninstallSelf();
              if (!context.mounted) return;
              Navigator.of(context).pop();
              if (!receipt.success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(receipt.message ?? '卸载暂不可用')),
                );
              }
            },
            child: const Text('确认卸载'),
          ),
        ],
      ),
    );
  }
}

/// 中继 / 信令服务地址输入框：跨网互联时填写，留空仅走局域网自动发现。
class RelayUrlField extends StatefulWidget {
  final String initialValue;
  final ValueChanged<String> onSubmitted;

  const RelayUrlField({
    super.key,
    required this.initialValue,
    required this.onSubmitted,
  });

  @override
  State<RelayUrlField> createState() => _RelayUrlFieldState();
}

class _RelayUrlFieldState extends State<RelayUrlField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('中继 / 信令服务', style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text('跨网互联时填写；留空仅走局域网自动发现', style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: 'http://192.168.1.10:8760',
              isDense: true,
            ),
            onSubmitted: widget.onSubmitted,
          ),
        ],
      ),
    );
  }
}

class PairingDialog extends StatefulWidget {
  final MeshRepository repository;

  const PairingDialog({required this.repository});

  @override
  State<PairingDialog> createState() => _PairingDialogState();
}

class _PairingDialogState extends State<PairingDialog> {
  late final String _myCode;
  final _controller = TextEditingController();
  final _invited = <String>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _myCode = PairingCode.generate();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (!PairingCode.isValid(code)) {
      setState(() => _error = '请输入 6 位数字配对码');
      return;
    }
    widget.repository.inviteByPairingCode(code);
    Navigator.of(context).pop();
  }

  Future<void> _invite(String peerId) async {
    await widget.repository.sendPairingInvite(peerId);
    setState(() => _invited.add(peerId));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peers = widget.repository.peers;
    return AlertDialog(
      title: const Text('配对设备'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('本机配对码', style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          Text(_myCode, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 12),
          const Text('从在线设备中选择一台发起邀请，等待对端确认：'),
          const SizedBox(height: 8),
          if (peers.isEmpty)
            const Text('暂无在线设备，等待局域网 / 中继发现…',
                style: TextStyle(color: DSTheme.textSecondary))
          else
            ...peers.map((session) {
              final peer = session.device;
              final invited = _invited.contains(peer.deviceId);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.devices,
                        color: session.online
                            ? DSTheme.success
                            : DSTheme.textSecondary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(peer.info.displayName,
                              style: theme.textTheme.titleMedium),
                          Text(_deviceTypeLabel(peer.info.type),
                              style: theme.textTheme.labelSmall),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: invited ? null : () => _invite(peer.deviceId),
                      child: Text(invited ? '已邀请' : '邀请'),
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 12),
          const Text('或输入对端配对码：'),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            maxLength: PairingCode.length,
            decoration: InputDecoration(
              hintText: '6 位数字',
              errorText: _error,
              isDense: true,
              counter: const SizedBox.shrink(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(onPressed: _submit, child: const Text('发起邀请')),
      ],
    );
  }
}

class _BluetoothRow extends StatelessWidget {
  final BluetoothData device;

  const _BluetoothRow({required this.device});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.bluetooth,
              color:
                  device.connected ? DSTheme.primary : DSTheme.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(device.name, style: theme.textTheme.titleMedium),
                Text(device.kind, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          Text(device.connected ? '已连接' : '未连接',
              style: theme.textTheme.bodyMedium?.copyWith(
                color:
                    device.connected ? DSTheme.success : DSTheme.textSecondary,
              )),
        ],
      ),
    );
  }
}

/// 链路状态横幅：呈现连接中 / 在线 / 离线 / 错误态，错误态提供重试入口。
class _LinkBanner extends StatelessWidget {
  final MeshRepository repository;

  const _LinkBanner({required this.repository});

  @override
  Widget build(BuildContext context) {
    final status = repository.linkStatus;
    if (status == MeshLinkStatus.disconnected) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final (Color color, IconData icon, String text) = switch (status) {
      MeshLinkStatus.connecting => (
          DSTheme.primary,
          Icons.cloud_sync_outlined,
          '正在建立链路…'
        ),
      MeshLinkStatus.online => (
          DSTheme.success,
          Icons.cloud_done_outlined,
          '链路在线'
        ),
      MeshLinkStatus.offline => (
          DSTheme.peach,
          Icons.cloud_off_outlined,
          '离线，等待自动重连'
        ),
      MeshLinkStatus.error => (
          DSTheme.danger,
          Icons.error_outline,
          repository.linkError ?? '连接失败'
        ),
      MeshLinkStatus.disconnected => (
          DSTheme.textSecondary,
          Icons.cloud_outlined,
          '未连接'
        ),
    };
    final isBusy = status == MeshLinkStatus.connecting;
    final isError = status == MeshLinkStatus.error;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassPanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (isBusy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isError)
              TextButton(
                onPressed: () => repository.startRelayDiscovery(),
                child: const Text('重试'),
              ),
          ],
        ),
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
          const Icon(Icons.info_outline,
              size: 18, color: DSTheme.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _CenterEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;

  const _CenterEmpty({
    required this.icon,
    required this.title,
    required this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: DSTheme.textSecondary),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(hint, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
