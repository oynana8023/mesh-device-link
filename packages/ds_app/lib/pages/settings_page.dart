import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_strings.dart';
import '../mesh_repository.dart';
import 'shared_widgets.dart';
import 'relay_url_field.dart';

/// 审计条目设备 ID → 展示名：本机回落「本机」，对端取在册名，否则截断 ID。
String _auditDeviceLabel(MeshRepository repo, String deviceId) {
  if (deviceId.isEmpty) return AppStrings.unknownDevice;
  if (deviceId == repo.localDeviceId) return AppStrings.selfLabel;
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
        const SizedBox(height: 12),
        SectionHeader(title: AppStrings.sectionLanguage),
        DropdownButtonFormField<String>(
          initialValue: settings.language,
          decoration: const InputDecoration(isDense: true),
          items: [
            DropdownMenuItem(value: '', child: Text(AppStrings.langSystem)),
            DropdownMenuItem(value: 'zh', child: Text(AppStrings.langZh)),
            DropdownMenuItem(value: 'en', child: Text(AppStrings.langEn)),
          ],
          onChanged: (value) => repository.updateSettings(
            settings.copyWith(language: value ?? ''),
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
          const EmptyHint(text: AppStrings.emptyAudit)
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
                        receipt.message ?? AppStrings.uninstallUnavailable),
                  ),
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
