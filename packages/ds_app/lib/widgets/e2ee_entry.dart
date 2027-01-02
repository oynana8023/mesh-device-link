import 'package:ds_control/ds_control.dart' show E2eeHandshakeState;
import 'package:ds_ui/ds_ui.dart' hide AppStrings;
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 端到端加密入口：开关 + 协商状态 + 会话指纹。
///
/// 为什么要它：控制信令（命令、回执、剪贴板、文件名）此前是明文过通道，
/// 同一局域网里有心人抓包就能看全。这里做的是控制面的密钥协商：两端各自
/// 生成临时 P-256 密钥、ECDH 派生 AES-256 会话密钥，最后各算出 16 个十六
/// 进制字符的指纹，**两端显示同一串**才说明中间没人换密钥。
///
/// 布局按内容自适应：一行标题 + 一行状态 + 一行指纹，没有固定高度。
class E2eeEntry extends StatelessWidget {
  final MeshRepository repository;

  const E2eeEntry({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final strings = l10n.strings;
    final theme = Theme.of(context);
    final settings = repository.settings;
    final state = repository.e2eeState;
    final fingerprint = repository.e2eeFingerprint;
    final error = repository.e2eeError;
    final peerId = repository.e2eePeerId;
    final onlinePeers =
        repository.peers.where((peer) => peer.device.online).toList();
    final targetPeerId = peerId ??
        (onlinePeers.isEmpty ? null : onlinePeers.first.device.deviceId);

    final (stateLabel, stateColor) = switch (state) {
      E2eeHandshakeState.idle => (strings.e2eeStateIdle, DSTheme.textSecondary),
      E2eeHandshakeState.pending => (strings.e2eeStatePending, DSTheme.primary),
      E2eeHandshakeState.established => (
          repository.e2eePeerConfirmed
              ? strings.e2eeStateEstablishedConfirmed
              : strings.e2eeStateEstablished,
          DSTheme.success,
        ),
      E2eeHandshakeState.failed => (
          strings.e2eeStateFailed,
          DSTheme.danger,
        ),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsTile(
          title: strings.e2eeTitle,
          subtitle: strings.e2eeSub,
          value: settings.e2eeEnabled,
          onChanged: (value) => repository.setE2eeEnabled(value),
        ),
        if (settings.e2eeEnabled) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: stateColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: stateColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  stateLabel,
                  style:
                      theme.textTheme.labelSmall?.copyWith(color: stateColor),
                ),
              ),
              if (fingerprint != null && fingerprint.isNotEmpty)
                SelectableText(
                  strings.e2eeFingerprintValue(fingerprint),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    letterSpacing: 1.2,
                  ),
                ),
              if (error != null && error.isNotEmpty)
                Text(
                  error,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: DSTheme.danger),
                ),
              OutlinedButton.icon(
                onPressed:
                    targetPeerId == null || state == E2eeHandshakeState.pending
                        ? null
                        : () => repository.startE2eeHandshake(
                              targetPeerId,
                              manual: true,
                            ),
                icon: const Icon(Icons.lock_outline, size: 16),
                label: Text(
                  state == E2eeHandshakeState.established
                      ? strings.e2eeRestart
                      : strings.e2eeStart,
                ),
              ),
            ],
          ),
          if (targetPeerId == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                strings.e2eeNoPeer,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: DSTheme.textSecondary),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                repository.e2eeEstablished
                    ? strings.e2eeFingerprintHint
                    : strings.e2eePeerHint(
                        repository.displayNameOf(targetPeerId) ?? targetPeerId,
                      ),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: DSTheme.textSecondary),
              ),
            ),
        ],
      ],
    );
  }
}
