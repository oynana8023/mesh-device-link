import 'package:material_ui/material_ui.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import 'l10n/app_strings.dart';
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

String _bluetoothKindLabel(BluetoothKind kind) => bluetoothKindLabel(kind);

String _deviceTypeLabel(DeviceType type) => deviceTypeLabel(type);

String _transferStatusLabel(TransferStatus status) =>
    transferStatusLabel(status);

/// 审计条目设备 ID → 展示名：本机回落「本机」，对端取在册名，否则截断 ID。
String _auditDeviceLabel(MeshRepository repo, String deviceId) {
  if (deviceId.isEmpty) return AppStrings.unknownDevice;
  if (deviceId == repo.localDeviceId) return AppStrings.selfLabel;
  final name = repo.displayNameOf(deviceId);
  if (name != null && name.isNotEmpty) return name;
  return deviceId.length <= 8 ? deviceId : AppStrings.idEllipsis(deviceId);
}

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
    // 概览跟随当前选中设备：选中本机看本机，选中对端看对端；未选中时回落本机。
    final activeId = peerId ?? repository.localDeviceId;
    final metrics = repository.metricsOf(activeId).map(_toMetricData).toList();
    final processes = repository
        .processesOf(activeId)
        .map((p) => ProcessData(
              name: p.name,
              pid: p.pid,
              cpuPercent: p.cpuPercent,
              memoryMb: p.memoryMb,
              foreground: p.foreground,
              packageName: p.packageName,
            ))
        .toList();
    final bluetooth = repository
        .bluetoothOf(activeId)
        .map((b) => BluetoothData(
              name: b.name,
              kind: _bluetoothKindLabel(b.kind),
              connected: b.connected,
              batteryPercent: b.batteryPercent,
            ))
        .toList();
    final displays = repository.displaysOf(activeId);
    final summary = repository.summaryOf(activeId);
    final media = repository.mediaOf(activeId);
    bool canRun(DeviceCommand command) =>
        repository.commandAvailable(peerId, command);
    final busy = peerId != null && repository.hasInFlight(peerId);
    final activeName = peerId == null
        ? repository.localDisplayName
        : peer?.device.info.displayName ?? AppStrings.fallbackName;

    final sideBySide = info.twoColumnContent;
    // 双栏时主列收窄，网格最多两列，避免卡片被挤扁。
    final mainColumns =
        sideBySide && info.metricColumns > 2 ? 2 : info.metricColumns;

    final mainChildren = <Widget>[
      _LinkBanner(repository: repository),
      _DeviceSwitchBar(repository: repository),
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
      SectionHeader(title: activeName),
      if (metrics.isEmpty)
        _EmptyHint(text: _telemetryEmptyHint(peer, peerId, repository))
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
      const SectionHeader(title: AppStrings.sectionTrend),
      _TrendSection(repository: repository, peerId: peerId),
      const SectionHeader(title: AppStrings.sectionMedia),
      MediaControlBar(
        state: media,
        busy: busy,
        onPrev: canRun(DeviceCommand.mediaPrevious)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPrevious)
            : null,
        onPlayPause: canRun(DeviceCommand.mediaPlayPause)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPlayPause)
            : null,
        onNext: canRun(DeviceCommand.mediaNext)
            ? () =>
                _dispatch(context, repository, peerId, DeviceCommand.mediaNext)
            : null,
        onMute: canRun(DeviceCommand.mediaMuteToggle)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaMuteToggle)
            : null,
      ),
      ..._peripheralSection(context, repository, peerId),
      SectionHeader(
        title: AppStrings.quickActionSection,
        trailing: IconButton(
          tooltip: AppStrings.quickActionSectionTooltip,
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => QuickActionEditorDialog(repository: repository),
          ),
          icon: const Icon(Icons.tune, size: 20),
        ),
      ),
      GlassPanel(
        onTap: canRun(DeviceCommand.pointerMove)
            ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TouchpadScreen(repository: repository),
                  ),
                )
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          children: [
            const Icon(Icons.touch_app_outlined, color: DSTheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(AppStrings.touchpadMode,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            const Icon(Icons.chevron_right, color: DSTheme.textSecondary),
          ],
        ),
      ),
      const SizedBox(height: 12),
      QuickActionPanel(
        actions: repository.quickActions,
        onShortcut: canRun(DeviceCommand.sendShortcut)
            ? (chord) => _dispatch(context, repository, peerId,
                DeviceCommand.sendShortcut, {'chord': chord.toJson()})
            : null,
        onQuickAction: canRun(DeviceCommand.runQuickAction)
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
      const SectionHeader(title: AppStrings.sectionProcess),
      if (processes.isEmpty)
        const _EmptyHint(text: AppStrings.emptyProcess)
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
      const SectionHeader(title: AppStrings.sectionBluetooth),
      if (bluetooth.isEmpty)
        const _EmptyHint(text: AppStrings.emptyBluetooth)
      else
        ...bluetooth.map((b) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _BluetoothRow(device: b),
            )),
      const SectionHeader(title: AppStrings.sectionDisplay),
      if (displays.isEmpty)
        const _EmptyHint(text: AppStrings.emptyDisplay)
      else
        ...displays.map((d) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DisplayTile(display: d),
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

/// 外设复用分区：喇叭 / 麦克风 / 摄像头 / 收音机 / 副屏扩展。
///
/// 采集、编码与播放尚未落地，卡片按能力声明与对端在线情况置可用 / 禁用；
/// 未接入角色的开关禁用，不展示假成功。
List<Widget> _peripheralSection(
    BuildContext context, MeshRepository repository, String? peerId) {
  Widget cardFor(PeripheralRole role) {
    final declared =
        repository.localCapability?.peripheralRoles.contains(role) ?? false;
    final available = declared && peerId != null;
    // 区分禁用原因：未选对端 → 先选设备；已连但角色管线未接通 → 如实标注，
    // 避免误读为连接问题。
    final disabledHint = peerId == null
        ? AppStrings.peripheralSelectHint
        : (declared ? null : AppStrings.peripheralNotReady);
    final session =
        peerId == null ? null : repository.peripheralSessionOf(peerId, role);
    final active = session?.isActive ?? false;
    final pending = session?.isPending ?? false;
    final quality = peerId == null ? null : repository.qualityOf(peerId, role);
    return PeripheralCard(
      role: role,
      available: available,
      active: active,
      pending: pending,
      state: session?.state,
      quality: quality,
      errorMessage: session?.errorMessage,
      disabledHint: disabledHint,
      onAccept: pending
          ? () => repository.acceptInboundPeripheral(peerId!, role)
          : null,
      onReject: pending
          ? () => repository.rejectInboundPeripheral(peerId!, role)
          : null,
      onToggle: available
          ? (on) {
              if (on) {
                final isVideo = role == PeripheralRole.camera ||
                    role == PeripheralRole.extendedScreen;
                repository.startPeripheral(
                  role: role,
                  direction: _peripheralDirection(role),
                  spec: isVideo ? null : const AudioStreamSpec(),
                  videoSpec: isVideo ? const VideoStreamSpec() : null,
                  peerId: peerId,
                );
              } else {
                repository.stopPeripheral(peerId: peerId, role: role);
              }
            }
          : null,
    );
  }

  return [
    const SectionHeader(title: AppStrings.sectionPeripheral),
    for (final role in PeripheralRole.values)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: cardFor(role),
      ),
  ];
}

PeripheralStreamDirection _peripheralDirection(PeripheralRole role) =>
    defaultDirectionFor(role);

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
    // 选中对端时展示对端趋势；未选中则回退到本机历史，避免本机采集
    // 的指标曲线在概览完全不可见。
    final pid = peerId ?? repository.localDeviceId;
    final series = _watchKeys
        .map((key) => repository.seriesOf(pid, key))
        .where((s) => s.points.isNotEmpty)
        .toList();
    if (series.isEmpty) {
      return const _EmptyHint(text: AppStrings.emptyTrend);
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
        color: DSTheme.glassOf(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

String _formatUptime(int ms) {
  final minutes = ms ~/ 60000;
  if (minutes < 60) return AppStrings.runtimeMinutes(minutes);
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return AppStrings.runtimeHours(hours, rest);
}

IconData _typeIcon(DeviceType type) => switch (type) {
      DeviceType.windows => Icons.desktop_windows_outlined,
      DeviceType.android => Icons.smartphone_outlined,
      DeviceType.unknown => Icons.devices_outlined,
    };

class DevicesPage extends StatelessWidget {
  final MeshRepository repository;

  const DevicesPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final peers = repository.peers;
    final pending = repository.pendingPairings;
    final selectedId = repository.selectedPeerId;

    return Column(
      children: [
        SectionHeader(
          title: AppStrings.devicesTab,
          trailing: IconButton(
            tooltip: AppStrings.pairTooltip,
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
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: peers.length + 1,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              if (index == 0) {
                return _LocalDeviceCard(
                  repository: repository,
                  selected: selectedId == null,
                );
              }
              final session = peers[index - 1];
              return _PeerDeviceCard(
                repository: repository,
                session: session,
                selected: selectedId == session.device.deviceId,
                onRemove: () => _confirmRemovePeer(context,
                    session.device.deviceId, session.device.info.displayName),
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

  Future<void> _confirmRemovePeer(
      BuildContext context, String peerId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.removePeerTitle),
        content: Text(AppStrings.removePeerConfirm(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text(AppStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(AppStrings.actionRemove),
          ),
        ],
      ),
    );
    if (confirmed ?? false) repository.removePeer(peerId);
  }
}

/// 本机置顶卡片：展示本机在线态与关键读数，不提供自控 / 解除配对入口。
class _LocalDeviceCard extends StatelessWidget {
  final MeshRepository repository;
  final bool selected;

  const _LocalDeviceCard({
    required this.repository,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final online = repository.linkStatus == MeshLinkStatus.online;
    final metrics = repository.metricsOf(repository.localDeviceId);

    return GlassPanel(
      accent: selected ? DSTheme.primary : null,
      onTap: () => repository.selectPeer(null),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_typeIcon(repository.localType),
                  color: online ? DSTheme.success : DSTheme.textSecondary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(repository.localDisplayName,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: DSTheme.primary.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(AppStrings.selfLabel,
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: DSTheme.primary)),
                        ),
                      ],
                    ),
                    Text(_deviceTypeLabel(repository.localType),
                        style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
              ConnectionBadge(online: online, channel: ChannelMode.unknown),
            ],
          ),
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: metrics
                  .take(4)
                  .map((m) => _LocalMetricChip(metric: m))
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _LocalMetricChip extends StatelessWidget {
  final TelemetryMetric metric;

  const _LocalMetricChip({required this.metric});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = (metric.unit ?? '').isEmpty ? '' : ' ${metric.unit}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: DSTheme.seedColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '${metric.label ?? metric.key} ${_formatValue(metric.value)}$unit',
        style: theme.textTheme.labelSmall,
      ),
    );
  }
}

/// 对端设备卡片：选中态、连接徽标、能力标记、最近回执与权限面板。
class _PeerDeviceCard extends StatelessWidget {
  final MeshRepository repository;
  final PeerSession session;
  final bool selected;
  final VoidCallback onRemove;

  const _PeerDeviceCard({
    required this.repository,
    required this.session,
    required this.selected,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final peer = session.device;
    final hasCaps = (session.capability?.peripheralRoles.isNotEmpty ?? false) ||
        (session.capability?.features.isNotEmpty ?? false);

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
                peer.online ? Icons.devices : Icons.devices_outlined,
                color: peer.online ? DSTheme.success : DSTheme.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(peer.info.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(
                        peer.info.systemVersion.isEmpty
                            ? _deviceTypeLabel(peer.info.type)
                            : '${_deviceTypeLabel(peer.info.type)} · ${peer.info.systemVersion}',
                        style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle, color: DSTheme.primary, size: 20),
              ConnectionBadge(
                online: session.online,
                channel: peer.channel,
                latencyMs: repository.latencyOf(peer.deviceId),
              ),
              IconButton(
                tooltip: AppStrings.removePeerTitle,
                icon: const Icon(Icons.link_off, size: 18),
                onPressed: onRemove,
              ),
            ],
          ),
          if (hasCaps) ...[
            const SizedBox(height: 12),
            _CapabilityChips(capability: session.capability),
          ],
          _PeerReceiptLine(receipt: repository.lastReceiptOf(peer.deviceId)),
          _DiagnosticSummary(
              diagnostics: repository.diagnosticsFor(peer.deviceId)),
          const SizedBox(height: 12),
          PermissionPanel(
            granted: peer.permissions,
            onApplyLevel: (level) =>
                repository.applyPermissionLevel(peer.deviceId, level),
          ),
        ],
      ),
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
                Text(AppStrings.pairInviteTitle(request.displayName),
                    style: Theme.of(context).textTheme.titleMedium),
                Text(AppStrings.pairInviteHint,
                    style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
          TextButton(
              onPressed: onDecline, child: const Text(AppStrings.reject)),
          ElevatedButton(
              onPressed: onAccept, child: const Text(AppStrings.accept)),
        ],
      ),
    );
  }
}

String _featureLabel(String feature) => featureLabel(feature);

/// 对端能力只读标签：外设角色 + 特性标记，不提供开关。
class _CapabilityChips extends StatelessWidget {
  final DeviceCapability? capability;

  const _CapabilityChips({required this.capability});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = capability?.peripheralRoles ?? const [];
    final features = capability?.features ?? const [];
    if (roles.isEmpty && features.isEmpty) {
      return const SizedBox.shrink();
    }

    final chips = <String>[
      for (final role in roles) peripheralRoleLabel(role),
      for (final feature in features) _featureLabel(feature),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in chips)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: DSTheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(label,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: DSTheme.primary)),
          ),
      ],
    );
  }
}

/// 对端最近一次命令回执状态行；无回执时不占位。
/// 连接诊断摘要：按级别着色展示对端链路问题与结论。
class _DiagnosticSummary extends StatelessWidget {
  final ConnectionDiagnostics diagnostics;

  const _DiagnosticSummary({required this.diagnostics});

  Color _color(DiagnosticSeverity severity) => switch (severity) {
        DiagnosticSeverity.error => DSTheme.danger,
        DiagnosticSeverity.warn => DSTheme.warning,
        DiagnosticSeverity.info => DSTheme.textSecondary,
        DiagnosticSeverity.ok => DSTheme.success,
      };

  @override
  Widget build(BuildContext context) {
    final issues = diagnostics.issues;
    if (issues.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final issue in issues)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.circle, size: 10, color: _color(issue.severity)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      issue.message,
                      style: Theme.of(context)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: _color(issue.severity)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PeerReceiptLine extends StatelessWidget {
  final CommandReceipt? receipt;

  const _PeerReceiptLine({required this.receipt});

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    if (r == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final color = r.success ? DSTheme.success : DSTheme.danger;
    final text = r.success
        ? (r.message?.isNotEmpty == true
            ? r.message!
            : AppStrings.receiptSuccess)
        : (receiptMessage(r) ?? AppStrings.receiptFail);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Icon(
            r.success ? Icons.check_circle_outline : Icons.error_outline,
            color: color,
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: color),
            ),
          ),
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
          const SectionHeader(title: AppStrings.sectionDir),
          if (dir == null || dir.entries.isEmpty)
            const _EmptyHint(text: AppStrings.emptyDir)
          else
            ...dir.entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FileBrowseTile(entry: e),
                )),
          const SectionHeader(title: AppStrings.sectionTransfer),
          if (transfers.isEmpty)
            const _EmptyHint(text: AppStrings.emptyTransfer)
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
          const SectionHeader(title: AppStrings.sectionClipboard),
          if (repository.clipboard.isEmpty)
            const _EmptyHint(text: AppStrings.emptyClipboard)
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
        title: AppStrings.emptyRemind,
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (notifications.isNotEmpty) ...[
            const SectionHeader(title: AppStrings.sectionNotify),
            ...notifications.map((n) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: NotificationTile(
                    notification: n,
                    sourceLabel: repository.displayNameOf(n.deviceId),
                  ),
                )),
          ],
          const SectionHeader(title: AppStrings.sectionAlert),
          if (alerts.isEmpty)
            const _EmptyHint(text: AppStrings.emptyAlerts)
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
    final audits = repository.audits;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SectionHeader(title: AppStrings.sectionGeneral),
        SettingsTile(
          title: AppStrings.settingAutoStart,
          subtitle: AppStrings.settingAutoStartSub,
          value: settings.autoStart,
          onChanged: null,
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: AppStrings.settingTelemetryShare,
          value: settings.telemetryShare,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(telemetryShare: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: AppStrings.settingDiscoverable,
          value: settings.discoverable,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(discoverable: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: AppStrings.settingClipboardSync,
          value: settings.clipboardSync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(clipboardSync: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: AppStrings.settingNotifySync,
          value: settings.notifySync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(notifySync: v)),
        ),
        const SizedBox(height: 12),
        RelayUrlField(
          initialValue: settings.relayBaseUrl,
          tokenInitial: settings.relayToken,
          onSubmitted: (url) => repository.updateSettings(
            settings.copyWith(relayBaseUrl: url.trim()),
          ),
          onTokenChanged: (token) => repository.updateSettings(
            settings.copyWith(relayToken: token.trim()),
          ),
        ),
        const SectionHeader(title: AppStrings.sectionMaintain),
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
                    Text(AppStrings.uninstallTitle,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      repository.platform == AppPlatformKind.desktop
                          ? AppStrings.uninstallSubtitleUnavailable
                          : AppStrings.uninstallSubtitleDesc,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: repository.platform == AppPlatformKind.desktop
                    ? null
                    : () => _confirmUninstall(context),
                child: const Text(AppStrings.uninstallButton),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const SectionHeader(title: AppStrings.sectionAudit),
        if (audits.isEmpty)
          const _EmptyHint(text: AppStrings.emptyAudit)
        else
          ...audits.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AuditTile(
                  entry: e,
                  actorLabel: _auditDeviceLabel(repository, e.actorDeviceId),
                  targetLabel: _auditDeviceLabel(repository, e.targetDeviceId),
                ),
              )),
      ],
    );
  }

  void _confirmUninstall(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.uninstallConfirmTitle),
        content: const Text(AppStrings.uninstallConfirmDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(AppStrings.cancel),
          ),
          TextButton(
            onPressed: () async {
              final receipt = await repository.uninstallSelf();
              if (!context.mounted) return;
              Navigator.of(context).pop();
              if (!receipt.success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content: Text(
                          receipt.message ?? AppStrings.uninstallUnavailable)),
                );
              }
            },
            child: const Text(AppStrings.uninstallConfirmButton),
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
  final String tokenInitial;
  final ValueChanged<String> onTokenChanged;

  const RelayUrlField({
    super.key,
    required this.initialValue,
    required this.onSubmitted,
    required this.tokenInitial,
    required this.onTokenChanged,
  });

  @override
  State<RelayUrlField> createState() => _RelayUrlFieldState();
}

class _RelayUrlFieldState extends State<RelayUrlField> {
  late final TextEditingController _controller;
  late final TextEditingController _tokenController;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    _tokenController = TextEditingController(text: widget.tokenInitial);
  }

  @override
  void dispose() {
    _controller.dispose();
    _tokenController.dispose();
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
          Text(AppStrings.relayTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(AppStrings.relayHint, style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: AppStrings.relayUrlHint,
              isDense: true,
            ),
            onSubmitted: widget.onSubmitted,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tokenController,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: AppStrings.relayTokenLabel,
              hintText: AppStrings.relayTokenHint,
              isDense: true,
            ),
            onSubmitted: widget.onTokenChanged,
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
  final _manualController = TextEditingController();

  @override
  void dispose() {
    _manualController.dispose();
    super.dispose();
  }

  Future<void> _invite(String peerId) async {
    final delivered = await widget.repository.sendPairingInvite(peerId);
    if (!mounted) return;
    if (delivered) {
      setState(() {});
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.pairNoChannelSnack)),
      );
    }
  }

  void _connectManual() {
    final ok = widget.repository.connectToHost(_manualController.text);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
            ok ? AppStrings.manualConnectOk : AppStrings.manualConnectError),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final peers = widget.repository.peers;
        final channelAvailable = widget.repository.hasControlChannel;
        return AlertDialog(
          title: const Text(AppStrings.pairDialogTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.pairDialogPrompt),
              const SizedBox(height: 8),
              if (!channelAvailable)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    AppStrings.pairDialogNoChannel,
                    style: TextStyle(color: DSTheme.textSecondary),
                  ),
                ),
              if (peers.isEmpty)
                const Text(AppStrings.pairDialogEmpty,
                    style: TextStyle(color: DSTheme.textSecondary))
              else
                ...peers.map((session) {
                  final peer = session.device;
                  final outgoing =
                      widget.repository.outgoingStatusOf(peer.deviceId);
                  final (label, color, canInvite) = switch (outgoing) {
                    PairingStatus.pending => (
                        pairingStatusLabel(PairingStatus.pending),
                        DSTheme.warning,
                        false,
                      ),
                    PairingStatus.accepted => (
                        pairingStatusLabel(PairingStatus.accepted),
                        DSTheme.success,
                        false,
                      ),
                    PairingStatus.declined => (
                        pairingStatusLabel(PairingStatus.declined),
                        DSTheme.danger,
                        false,
                      ),
                    PairingStatus.expired => (
                        pairingStatusLabel(PairingStatus.expired),
                        DSTheme.textSecondary,
                        false,
                      ),
                    null => (
                        AppStrings.inviteAction,
                        DSTheme.textPrimary,
                        true
                      ),
                  };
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
                          onPressed: (!channelAvailable || !canInvite)
                              ? null
                              : () => _invite(peer.deviceId),
                          child: Text(
                            channelAvailable ? label : AppStrings.unavailable,
                            style: TextStyle(color: color),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              const SizedBox(height: 12),
              if (widget.repository.lanStatus != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.repository.lanStatus!,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  ),
                ),
              if (widget.repository.localNetworkPermissionNote != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    widget.repository.localNetworkPermissionNote!,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.danger),
                  ),
                ),
              if (widget.repository.localLanAddresses.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    AppStrings.localAddresses(
                        widget.repository.localLanAddresses.join('、')),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    AppStrings.noLanAdapter,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.peach),
                  ),
                ),
              if (widget.repository.lanBroadcastError != null ||
                  widget.repository.lanMulticastError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    AppStrings.broadcastLimited([
                      widget.repository.lanBroadcastError,
                      widget.repository.lanMulticastError,
                    ].where((e) => e != null).join('；')),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.danger),
                  ),
                ),
              Text(AppStrings.manualConnectTitle,
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manualController,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.done,
                      decoration: const InputDecoration(
                        hintText: AppStrings.manualConnectHint,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _connectManual(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _connectManual,
                    child: const Text(AppStrings.actionConnect),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(AppStrings.actionClose),
            ),
          ],
        );
      },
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
          Text(
              device.connected
                  ? AppStrings.deviceConnected
                  : AppStrings.deviceDisconnected,
              style: theme.textTheme.bodyMedium?.copyWith(
                color:
                    device.connected ? DSTheme.success : DSTheme.textSecondary,
              )),
        ],
      ),
    );
  }
}

/// 设备切换条：本机置顶，其后为已配对对端；点选切换概览查看对象。
class _DeviceSwitchBar extends StatelessWidget {
  final MeshRepository repository;

  const _DeviceSwitchBar({required this.repository});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedId = repository.selectedPeerId;
    final peers = repository.peers;

    Widget chip(
        {required String id, required String label, required bool local}) {
      final selected = local ? selectedId == null : selectedId == id;
      return Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 4),
        child: ChoiceChip(
          label: Text(label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall),
          selected: selected,
          onSelected: (_) => repository.selectPeer(local ? null : id),
          selectedColor: DSTheme.primary.withValues(alpha: 0.18),
          backgroundColor: DSTheme.glass,
          side: BorderSide(
            color: selected ? DSTheme.primary : DSTheme.glassBorder,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        children: [
          chip(
              id: repository.localDeviceId,
              label: repository.localDisplayName,
              local: true),
          ...peers.map((p) => chip(
                id: p.device.deviceId,
                label: p.device.info.displayName,
                local: false,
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
    var status = repository.linkStatus;
    if (status == MeshLinkStatus.disconnected) return const SizedBox.shrink();

    // 选中本机时，横幅以本机采集读数为准，不套用对端直连 / 中继链路的
    // connecting / offline，避免本机面板被对端握手状态污染成"正在建立链路"。
    var localPendingText = false;
    final isLocal = repository.selectedPeerId == null;
    if (isLocal && status != MeshLinkStatus.error) {
      final hasLocal =
          repository.metricsOf(repository.localDeviceId).isNotEmpty;
      status = hasLocal ? MeshLinkStatus.online : MeshLinkStatus.connecting;
      localPendingText = !hasLocal;
    }

    final theme = Theme.of(context);
    final (Color color, IconData icon, String text) = switch (status) {
      MeshLinkStatus.connecting => (
          DSTheme.primary,
          Icons.cloud_sync_outlined,
          localPendingText
              ? AppStrings.linkCollectingLocal
              : AppStrings.linkEstablishing
        ),
      MeshLinkStatus.online => (
          DSTheme.success,
          Icons.cloud_done_outlined,
          AppStrings.linkOnline
        ),
      MeshLinkStatus.offline => (
          DSTheme.peach,
          Icons.cloud_off_outlined,
          AppStrings.linkOffline
        ),
      MeshLinkStatus.error => (
          DSTheme.danger,
          Icons.error_outline,
          repository.linkError ?? AppStrings.linkFail
        ),
      MeshLinkStatus.disconnected => (
          DSTheme.textSecondary,
          Icons.cloud_outlined,
          AppStrings.linkIdle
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
                child: const Text(AppStrings.retry),
              ),
          ],
        ),
      ),
    );
  }
}

/// 遥测空态文案：区分"尚未收到对端帧"、"收到过但对端无读数"、离线 / 本机空态。
String _telemetryEmptyHint(
    PeerSession? peer, String? peerId, MeshRepository repo) {
  if (peer == null || peerId == null) return AppStrings.emptyTelemetry;
  if (!peer.online) return AppStrings.emptyTelemetry;
  return repo.hasTelemetrySeen(peerId)
      ? AppStrings.telemetryPeerNoMetric
      : AppStrings.telemetryNotReceived;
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

String _quickActionKindLabel(QuickActionKind kind) =>
    quickActionKindLabel(kind);

/// 自定义快捷动作管理：列出现有动作（可删除）并提供新增表单。
///
/// 动作仅保存在本机；是否真正执行取决于对端能力与权限，未落地命令在面板入口处已置灰。
class QuickActionEditorDialog extends StatefulWidget {
  final MeshRepository repository;

  const QuickActionEditorDialog({required this.repository});

  @override
  State<QuickActionEditorDialog> createState() =>
      _QuickActionEditorDialogState();
}

class _QuickActionEditorDialogState extends State<QuickActionEditorDialog> {
  final _label = TextEditingController();
  final _target = TextEditingController();
  final _key = TextEditingController();
  QuickActionKind _kind = QuickActionKind.shortcut;
  bool _ctrl = false;
  bool _alt = false;
  bool _shift = false;
  bool _meta = false;

  @override
  void dispose() {
    _label.dispose();
    _target.dispose();
    _key.dispose();
    super.dispose();
  }

  bool _canSave() {
    if (_label.text.trim().isEmpty) return false;
    if (_kind == QuickActionKind.shortcut) {
      return _key.text.trim().isNotEmpty;
    }
    return _target.text.trim().isNotEmpty;
  }

  void _save() {
    final label = _label.text.trim();
    if (label.isEmpty || !_canSave()) return;

    ShortcutChord? chord;
    String? target;
    if (_kind == QuickActionKind.shortcut) {
      chord = ShortcutChord(
        ctrl: _ctrl,
        alt: _alt,
        shift: _shift,
        meta: _meta,
        key: _key.text.trim(),
      );
    } else {
      target = _target.text.trim();
    }

    widget.repository.addQuickAction(QuickAction(
      id: '',
      label: label,
      kind: _kind,
      shortcut: chord,
      target: target,
    ));

    _label.clear();
    _target.clear();
    _key.clear();
    setState(() {
      _ctrl = _alt = _shift = _meta = false;
      _kind = QuickActionKind.shortcut;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final actions = widget.repository.quickActions;

    return AlertDialog(
      title: const Text(AppStrings.quickActionTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (actions.isEmpty)
                const _EmptyHint(text: AppStrings.quickActionEmpty)
              else
                ...actions.map((a) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassPanel(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(a.label,
                                      style: theme.textTheme.titleMedium,
                                      overflow: TextOverflow.ellipsis),
                                  const SizedBox(height: 2),
                                  Text(
                                    a.shortcut?.label ?? a.target ?? '',
                                    style: theme.textTheme.labelSmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            Text(_quickActionKindLabel(a.kind),
                                style: theme.textTheme.labelSmall),
                            const SizedBox(width: 8),
                            IconButton(
                              tooltip: AppStrings.quickActionDelete,
                              onPressed: () {
                                widget.repository.removeQuickAction(a.id);
                                setState(() {});
                              },
                              icon: const Icon(Icons.delete_outline,
                                  color: DSTheme.danger, size: 20),
                            ),
                          ],
                        ),
                      ),
                    )),
              const SizedBox(height: 12),
              TextField(
                controller: _label,
                decoration: const InputDecoration(
                  labelText: AppStrings.quickNameLabel,
                  hintText: AppStrings.quickNameHint,
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<QuickActionKind>(
                initialValue: _kind,
                decoration: const InputDecoration(
                  labelText: AppStrings.quickKindLabel,
                  isDense: true,
                ),
                items: [
                  for (final k in QuickActionKind.values)
                    DropdownMenuItem(
                      value: k,
                      child: Text(_quickActionKindLabel(k)),
                    ),
                ],
                onChanged: (v) => setState(() => _kind = v ?? _kind),
              ),
              if (_kind == QuickActionKind.shortcut) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _key,
                  decoration: const InputDecoration(
                    labelText: AppStrings.quickKeyLabel,
                    hintText: AppStrings.quickKeyHint,
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    _ModifierCheck(
                      label: 'Ctrl',
                      value: _ctrl,
                      onChanged: (v) => setState(() => _ctrl = v),
                    ),
                    _ModifierCheck(
                      label: 'Alt',
                      value: _alt,
                      onChanged: (v) => setState(() => _alt = v),
                    ),
                    _ModifierCheck(
                      label: 'Shift',
                      value: _shift,
                      onChanged: (v) => setState(() => _shift = v),
                    ),
                    _ModifierCheck(
                      label: 'Meta',
                      value: _meta,
                      onChanged: (v) => setState(() => _meta = v),
                    ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _target,
                  decoration: InputDecoration(
                    labelText: switch (_kind) {
                      QuickActionKind.launchApp => AppStrings.quickTargetApp,
                      QuickActionKind.openUrl => AppStrings.quickTargetUrl,
                      QuickActionKind.runCommand =>
                        AppStrings.quickTargetCommand,
                      QuickActionKind.shortcut =>
                        AppStrings.quickTargetShortcut,
                    },
                    isDense: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(AppStrings.actionClose),
        ),
        ElevatedButton(
          onPressed: _canSave() ? _save : null,
          child: const Text(AppStrings.actionAdd),
        ),
      ],
    );
  }
}

class _ModifierCheck extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ModifierCheck({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _CenterEmpty extends StatelessWidget {
  final IconData icon;
  final String title;

  const _CenterEmpty({
    required this.icon,
    required this.title,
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
        ],
      ),
    );
  }
}
