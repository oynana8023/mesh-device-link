import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../l10n/app_strings.dart';
import '../mesh_repository.dart';
import 'shared_widgets.dart';
import 'relay_url_field.dart';

/// 审计条目设备 ID → 展示名：本机回落「本机」，对端取在册名，否则截断 ID。
String _auditDeviceLabel(
    BuildContext context, MeshRepository repo, String deviceId) {
  final strings = AppLocalizations.of(context).strings;
  if (deviceId.isEmpty) return strings.unknownDevice;
  if (deviceId == repo.localDeviceId) return strings.selfLabel;
  final name = repo.displayNameOf(deviceId);
  if (name != null && name.isNotEmpty) return name;
  return deviceId.length <= 8 ? deviceId : AppStrings.idEllipsis(deviceId);
}

/// 设置页：通用开关、中继服务配置、卸载（回执提示）与审计记录。
class SettingsPage extends StatelessWidget {
  final MeshRepository repository;

  const SettingsPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final settings = repository.settings;
    final audits = repository.audits;
    final strings = AppLocalizations.of(context).strings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeader(title: strings.sectionGeneral),
        SettingsTile(
          title: strings.settingAutoStart,
          subtitle: strings.settingAutoStartSub,
          value: settings.autoStart,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(autoStart: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: strings.settingTelemetryShare,
          value: settings.telemetryShare,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(telemetryShare: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: strings.settingDiscoverable,
          value: settings.discoverable,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(discoverable: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: strings.settingClipboardSync,
          value: settings.clipboardSync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(clipboardSync: v)),
        ),
        const SizedBox(height: 12),
        SettingsTile(
          title: strings.settingNotifySync,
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
        const SizedBox(height: 12),
        SectionHeader(title: strings.sectionLanguage),
        DropdownButtonFormField<String>(
          initialValue: settings.language,
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(value: '', child: Text(strings.langSystem)),
            DropdownMenuItem(value: 'zh', child: Text(strings.langZh)),
            DropdownMenuItem(value: 'en', child: Text(strings.langEn)),
          ],
          onChanged: (value) => repository.updateSettings(
            settings.copyWith(language: value ?? ''),
          ),
        ),
        SectionHeader(title: strings.sectionMaintain),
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
                    Text(strings.uninstallTitle,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      repository.platform == AppPlatformKind.desktop
                          ? strings.uninstallSubtitleUnavailable
                          : strings.uninstallSubtitleDesc,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: repository.platform == AppPlatformKind.desktop
                    ? null
                    : () => _confirmUninstall(context),
                child: Text(strings.uninstallButton),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionHeader(title: strings.sectionAudit),
        if (audits.isEmpty)
          EmptyHint(text: strings.emptyAudit)
        else
          ...audits.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AuditTile(
                  entry: e,
                  actorLabel:
                      _auditDeviceLabel(context, repository, e.actorDeviceId),
                  targetLabel:
                      _auditDeviceLabel(context, repository, e.targetDeviceId),
                ),
              )),
      ],
    );
  }

  void _confirmUninstall(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.uninstallConfirmTitle),
        content: Text(strings.uninstallConfirmDesc),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () async {
              final receipt = await repository.uninstallSelf();
              if (!context.mounted) return;
              Navigator.of(context).pop();
              if (!receipt.success) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content:
                        Text(receipt.message ?? strings.uninstallUnavailable),
                  ),
                );
              }
            },
            child: Text(strings.uninstallConfirmButton),
          ),
        ],
      ),
    );
  }
}
