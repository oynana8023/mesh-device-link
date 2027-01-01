import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;
import 'package:ds_protocol/ds_protocol.dart';

import '../diagnostics/diagnostic_collector.dart';
import '../file_transfer/saf_incoming_dir.dart';
import '../files/local_folder_picker.dart';
import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import '../widgets/battery_exemption_tile.dart';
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
  return deviceId.length <= 8 ? deviceId : strings.idEllipsis(deviceId);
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
        // 后台常驻只对手机有意义：锁屏 / 切后台时用前台服务托住通道。
        if (repository.platform == AppPlatformKind.mobile) ...[
          SettingsTile(
            title: strings.settingBackgroundKeepAlive,
            value: settings.backgroundKeepAlive,
            onChanged: (v) => repository
                .updateSettings(settings.copyWith(backgroundKeepAlive: v)),
          ),
          const SizedBox(height: 8),
          GlassPanel(
            padding: const EdgeInsets.all(14),
            child: BatteryExemptionTile(repository: repository),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 12),
        SettingsTile(
          title: strings.settingNotifySync,
          value: settings.notifySync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(notifySync: v)),
        ),
        const SizedBox(height: 12),
        // 手势控制（无障碍）：只有手机端需要，且必须用户自己去系统设置开启。
        if (repository.platform == AppPlatformKind.mobile) ...[
          SectionHeader(title: strings.sectionGestureControl),
          GlassPanel(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.settingGestureControl,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  strings.settingGestureControlSub,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: DSTheme.textSecondary),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => repository.openAccessibilitySettings(),
                    child: Text(strings.settingOpenAccessibility),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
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
        // 接收目录：默认在系统临时目录里，用户找不着；这里让他指到自己认得的
        // 文件夹（比如下载目录），改完立刻生效，清空就回到默认收件箱。
        GlassPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.settingTransferInbox,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                settings.transferInboxPath.isEmpty
                    ? strings.settingTransferInboxDefault
                    : settings.transferInboxPath,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: DSTheme.textSecondary),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _pickInboxDir(context, repository, settings),
                    icon: const Icon(Icons.folder_open, size: 18),
                    label: Text(strings.settingTransferInboxChoose),
                  ),
                  if (settings.transferInboxPath.isNotEmpty)
                    TextButton(
                      onPressed: () => repository.updateSettings(
                          settings.copyWith(transferInboxPath: '')),
                      child: Text(strings.settingTransferInboxReset),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (repository.safIncomingDir.available)
          _SafInboxCard(repository: repository),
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
        GlassPanel(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: DSTheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(strings.diagExportTitle,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text(
                      strings.diagExportSubtitle,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => _exportDiagnostics(context),
                child: Text(strings.diagExportButton),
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

  /// 汇总本机 / 对端 / 错误记录为诊断日志：优先尝试原生落盘或分享，
  /// 未落地时弹窗给出可复制文本，便于用户回传开发者排查。
  Future<void> _exportDiagnostics(BuildContext context) async {
    final strings = AppLocalizations.of(context).strings;
    final snapshot = await DiagnosticCollector(repository).collect();
    final text = diagnosticSnapshotToText(snapshot);
    if (!context.mounted) return;

    final savedPath = await repository.exportDiagnosticLog(text);
    if (!context.mounted) return;

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.diagExportDialogTitle),
        content: SingleChildScrollView(
          child: SelectableText(
            text,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(strings.diagExportCopied)),
              );
            },
            child: Text(strings.diagExportCopy),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.cancel),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(savedPath != null
            ? strings.diagExportSaved
            : strings.diagExportSaveFallback),
      ),
    );
  }
}

/// 安卓接收目录（SAF）：系统分区存储下唯一能「存到相册 / 下载目录」的正路。
/// 只在平台真的提供这几个方法时渲染，避免出现点了没反应的开关。
class _SafInboxCard extends StatefulWidget {
  const _SafInboxCard({required this.repository});

  final MeshRepository repository;

  @override
  State<_SafInboxCard> createState() => _SafInboxCardState();
}

class _SafInboxCardState extends State<_SafInboxCard> {
  SafIncomingDirInfo? _info;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final info = await widget.repository.incomingDirInfo();
    if (!mounted) return;
    setState(() => _info = info);
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    final info = await widget.repository.pickIncomingDir();
    if (!mounted) return;
    setState(() {
      _info = info;
      _busy = false;
    });
    if (info.cancelled && info.error.isNotEmpty) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
            content: Text(
                AppLocalizations.of(context).strings.settingSafInboxCancelled)),
      );
    }
  }

  Future<void> _clear() async {
    if (_busy) return;
    setState(() => _busy = true);
    final info = await widget.repository.clearIncomingDir();
    if (!mounted) return;
    setState(() {
      _info = info;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final info = _info;
    final configured = info?.configured ?? false;
    final writable = info?.writable ?? false;
    final label = !configured
        ? strings.settingSafInboxNone
        : writable
            ? (info?.name.isNotEmpty == true
                ? info!.name
                : strings.settingSafInboxWritable)
            : strings.settingSafInboxRevoked;
    return GlassPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            strings.settingSafInbox,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            configured && writable ? strings.settingSafInboxWritable : label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: DSTheme.textSecondary),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.folder_shared, size: 18),
                label: Text(strings.settingSafInboxChoose),
              ),
              if (configured)
                TextButton(
                  onPressed: _busy ? null : _clear,
                  child: Text(strings.settingSafInboxClear),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 选收件目录：选中即落设置（立刻生效）；取消静默返回；平台没有实现端就提示
/// 一下，不假装成功。
Future<void> _pickInboxDir(
  BuildContext context,
  MeshRepository repository,
  AppSettings settings,
) async {
  final strings = AppLocalizations.of(context).strings;
  String? path;
  try {
    path = await LocalFolderPicker.pick();
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(strings.settingTransferInboxUnsupported)),
    );
    return;
  }
  if (path == null) return;
  repository.updateSettings(settings.copyWith(transferInboxPath: path));
}
