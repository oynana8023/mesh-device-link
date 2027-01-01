import 'package:material_ui/material_ui.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import 'page_common.dart';
import 'pairing_dialog.dart';

/// 设备页：本机置顶卡片 + 在线对端卡片 + 待确认配对邀请，配对入口弹 [PairingDialog]。
class DevicesPage extends StatelessWidget {
  final MeshRepository repository;

  const DevicesPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final peers = repository.peers;
    final pending = repository.pendingPairings;
    final selectedId = repository.selectedPeerId;

    return Column(
      children: [
        SectionHeader(
          title: strings.devicesTab,
          trailing: IconButton(
            tooltip: strings.pairTooltip,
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
      builder: (dialogContext) {
        final strings = AppLocalizations.of(dialogContext).strings;
        return AlertDialog(
          title: Text(strings.removePeerTitle),
          content: Text(strings.removePeerConfirm(name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(strings.actionRemove),
            ),
          ],
        );
      },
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
    final strings = AppLocalizations.of(context).strings;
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
              Icon(typeIcon(repository.localType),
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
                          child: Text(strings.selfLabel,
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: DSTheme.primary)),
                        ),
                      ],
                    ),
                    Text(strings.deviceTypeLabel(repository.localType),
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
        '${metric.label ?? metric.key} ${formatValue(metric.value)}$unit',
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
    final strings = AppLocalizations.of(context).strings;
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
                            ? strings.deviceTypeLabel(peer.info.type)
                            : '${strings.deviceTypeLabel(peer.info.type)} · ${peer.info.systemVersion}',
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
                tooltip: strings.removePeerTitle,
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
          _WakeOnLanLine(
            repository: repository,
            deviceId: peer.deviceId,
            isDesktop: peer.info.type == DeviceType.windows,
            isOnline: peer.online,
          ),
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

/// 唤醒行：只在「对端是电脑 + 知道它的网卡 MAC」时出现。
///
/// 宽度由内容撑起来（MAC 文本 + 一个按钮），不做固定高度；拿不到 MAC 就整行
/// 不渲染，避免出现一个点了没反应的按钮。
class _WakeOnLanLine extends StatelessWidget {
  const _WakeOnLanLine({
    required this.repository,
    required this.deviceId,
    required this.isDesktop,
    required this.isOnline,
  });

  final MeshRepository repository;
  final String deviceId;
  final bool isDesktop;
  final bool isOnline;

  Future<void> _wake(BuildContext context) async {
    final strings = AppLocalizations.of(context).strings;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result = await repository.wakePeer(deviceId);
    if (!context.mounted) return;
    messenger?.showSnackBar(SnackBar(
      content: Text(result.ok
          ? strings.deviceWakeSent(result.sent)
          : strings.deviceWakeFailed(result.error == 'no-mac'
              ? strings.deviceWakeNoMac
              : result.error)),
    ));
  }

  /// 请同网段的在线节点代发：目标关机后本机可能不在同一网段（比如手机用流量），
  /// 这时只能靠局域网里还活着的节点把包扔出去。
  Future<void> _wakeVia(BuildContext context, PeerSession gateway) async {
    final strings = AppLocalizations.of(context).strings;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final result =
        await repository.wakePeerVia(gateway.device.deviceId, deviceId);
    if (!context.mounted) return;
    messenger?.showSnackBar(SnackBar(
      content: Text(result.ok
          ? strings.deviceWakeViaSent(
              gateway.device.info.displayName, result.sent)
          : strings.deviceWakeFailed(result.error)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return const SizedBox.shrink();
    final mac = repository.peerMacAddress(deviceId);
    if (mac == null) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context).strings;
    final gateways =
        isOnline ? const <PeerSession>[] : repository.wakeGatewaysFor(deviceId);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.power_settings_new,
              size: 16, color: DSTheme.textSecondary),
          Text(
            strings.deviceWakeMac(mac.canonical),
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: DSTheme.textSecondary),
          ),
          TextButton(
            onPressed: () => _wake(context),
            child: Text(strings.deviceWakeAction),
          ),
          if (gateways.isNotEmpty)
            TextButton(
              onPressed: () => _wakeVia(context, gateways.first),
              child: Text(strings
                  .deviceWakeVia(gateways.first.device.info.displayName)),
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
    final strings = AppLocalizations.of(context).strings;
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
                Text(strings.pairInviteTitle(request.displayName),
                    style: Theme.of(context).textTheme.titleMedium),
                Text(strings.pairInviteHint,
                    style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
          TextButton(onPressed: onDecline, child: Text(strings.reject)),
          ElevatedButton(onPressed: onAccept, child: Text(strings.accept)),
        ],
      ),
    );
  }
}

/// 对端能力只读标签：外设角色 + 特性标记，不提供开关。
class _CapabilityChips extends StatelessWidget {
  final DeviceCapability? capability;

  const _CapabilityChips({required this.capability});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final theme = Theme.of(context);
    final roles = capability?.peripheralRoles ?? const [];
    final features = capability?.features ?? const [];
    if (roles.isEmpty && features.isEmpty) {
      return const SizedBox.shrink();
    }

    final chips = <String>[
      for (final role in roles) peripheralRoleLabel(role),
      for (final feature in features) strings.featureLabel(feature),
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

/// 对端最近一次命令回执状态行；无回执时不占位。
class _PeerReceiptLine extends StatelessWidget {
  final CommandReceipt? receipt;

  const _PeerReceiptLine({required this.receipt});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final r = receipt;
    if (r == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final color = r.success ? DSTheme.success : DSTheme.danger;
    final text = r.success
        ? (r.message?.isNotEmpty == true ? r.message! : strings.receiptSuccess)
        : (receiptToast(strings, r) ?? strings.receiptFail);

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
