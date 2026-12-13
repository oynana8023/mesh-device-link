import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../l10n/app_strings.dart';
import '../mesh_repository.dart';

/// 配对对话框：列出在线设备发起邀请，并提供手动直连兜底。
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
      final strings = AppLocalizations.of(context).strings;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.pairNoChannelSnack)),
      );
    }
  }

  void _connectManual() {
    final ok = widget.repository.connectToHost(_manualController.text);
    final messenger = ScaffoldMessenger.of(context);
    final strings = AppLocalizations.of(context).strings;
    messenger.showSnackBar(
      SnackBar(
        content:
            Text(ok ? strings.manualConnectOk : strings.manualConnectError),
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
        final strings = AppLocalizations.of(context).strings;
        return AlertDialog(
          title: Text(strings.pairDialogTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.pairDialogPrompt),
              const SizedBox(height: 8),
              if (!channelAvailable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    strings.pairDialogNoChannel,
                    style: const TextStyle(color: DSTheme.textSecondary),
                  ),
                ),
              if (peers.isEmpty)
                Text(strings.pairDialogEmpty,
                    style: const TextStyle(color: DSTheme.textSecondary))
              else
                ...peers.map((session) {
                  final peer = session.device;
                  final outgoing =
                      widget.repository.outgoingStatusOf(peer.deviceId);
                  final (label, color, canInvite) = switch (outgoing) {
                    PairingStatus.pending => (
                        strings.pairingStatusLabel(PairingStatus.pending),
                        DSTheme.warning,
                        false,
                      ),
                    PairingStatus.accepted => (
                        strings.pairingStatusLabel(PairingStatus.accepted),
                        DSTheme.success,
                        false,
                      ),
                    PairingStatus.declined => (
                        strings.pairingStatusLabel(PairingStatus.declined),
                        DSTheme.danger,
                        false,
                      ),
                    PairingStatus.expired => (
                        strings.pairingStatusLabel(PairingStatus.expired),
                        DSTheme.textSecondary,
                        false,
                      ),
                    null => (strings.inviteAction, DSTheme.textPrimary, true),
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
                              Text(strings.deviceTypeLabel(peer.info.type),
                                  style: theme.textTheme.labelSmall),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: (!channelAvailable || !canInvite)
                              ? null
                              : () => _invite(peer.deviceId),
                          child: Text(
                            channelAvailable ? label : strings.unavailable,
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
                    strings.localAddresses(
                        widget.repository.localLanAddresses.join('、')),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    strings.noLanAdapter,
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.peach),
                  ),
                ),
              if (widget.repository.lanBroadcastError != null ||
                  widget.repository.lanMulticastError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    strings.broadcastLimited([
                      widget.repository.lanBroadcastError,
                      widget.repository.lanMulticastError,
                    ].where((e) => e != null).join('；')),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.danger),
                  ),
                ),
              Text(strings.manualConnectTitle,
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
                    child: Text(strings.actionConnect),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(strings.actionClose),
            ),
          ],
        );
      },
    );
  }
}
