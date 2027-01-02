import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;
import 'package:ds_protocol/ds_protocol.dart';

import '../diagnostics/diagnostic_collector.dart';
import '../file_transfer/saf_incoming_dir.dart';
import '../update/release_feed.dart';
import '../update/update_service.dart';
import '../files/local_folder_picker.dart';
import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import '../widgets/battery_exemption_tile.dart';
import '../widgets/camera_device_picker.dart';
import '../widgets/e2ee_entry.dart';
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
        // 关闭窗口的行为只对桌面有意义：开着是「收起界面继续跑」，关掉才是退进程。
        if (repository.platform != AppPlatformKind.mobile) ...[
          SettingsTile(
            title: strings.settingCloseToTray,
            value: settings.closeToTray,
            onChanged: (v) =>
                repository.updateSettings(settings.copyWith(closeToTray: v)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2, right: 2),
            child: Text(
              strings.settingCloseToTrayHint,
              style: TextStyle(
                fontSize: 12,
                color: DSTheme.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        SettingsTile(
          title: strings.settingNotifySync,
          value: settings.notifySync,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(notifySync: v)),
        ),
        const SizedBox(height: 12),
        // 命令白名单排在开关组之后：桌面端专属的高阶配置，不挤占常用开关。
        if (repository.platform != AppPlatformKind.mobile)
          _CommandWhitelistCard(repository: repository),
        // 通知使用权：Android 上这是独立一档系统授权，没它则读不到任何通知，
        // 开关打开也「什么都没发生」。这里把真实状态摆出来并给跳转入口。
        if (repository.platform == AppPlatformKind.mobile)
          _NotificationAccessCard(repository: repository),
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
        _UpdateCard(repository: repository),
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
        // 回声消除：双端都要（Windows 是软件 AEC，Android 是系统 AEC），
        // 所以放在平台分支之外，谁都能关。放在这里（audit 段之前）是为了
        // 不打乱既有区块顺序，也不把上面的卡片推出视口。
        SettingsTile(
          title: strings.settingEchoCancellation,
          value: settings.echoCancellation,
          onChanged: (v) =>
              repository.updateSettings(settings.copyWith(echoCancellation: v)),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, left: 2, right: 2),
          child: Text(
            strings.settingEchoCancellationHint,
            style: TextStyle(
              fontSize: 12,
              color: DSTheme.textSecondary,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 12),
        // 摄像头选择：多摄机型 / 外接 USB 摄像头靠它挑，采集启动时按稳定标识找。
        // 放在回声消除之后、审计段之前，跟既有的采集设置挨着，不动卡片顺序。
        CameraDeviceEntry(repository: repository),
        // 曝光 / 对焦：Android 走 Camera2、Windows 走 IAMCameraControl（驱动不
        // 提供时回执会如实写 unsupported）。其它平台没有采集端，不摆按钮。
        if (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.windows)
          CameraExposureFocusEntry(repository: repository),
        const SizedBox(height: 12),
        // 端到端加密：控制面握手 + 指纹比对。位置与采集设置同段，紧邻审计之前。
        E2eeEntry(repository: repository),
        const SizedBox(height: 12), SectionHeader(title: strings.sectionAudit),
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

/// 软件更新：检查 GitHub 上的新发布 → 下载 → 校验 SHA-256 → 交给系统安装器。
///
/// 尺寸全部由内容撑起来：没结果时只有一行按钮，有结果才多出「更新说明」与
/// 进度条，不会出现「大面板装一行字」的空旷。
class _UpdateCard extends StatefulWidget {
  const _UpdateCard({required this.repository});

  final MeshRepository repository;

  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;
  UpdateCheckResult? _result;
  UpdateDownloadResult? _download;
  double? _progress;
  int _received = 0;
  int? _total;

  Future<void> _check() async {
    if (_checking || _downloading) return;
    setState(() {
      _checking = true;
      _download = null;
      _progress = null;
      _result = null;
    });
    final result = await widget.repository.checkForUpdate();
    if (!mounted) return;
    setState(() {
      _result = result;
      _checking = false;
    });
  }

  Future<void> _startDownload(UpdateCandidate candidate) async {
    if (_downloading || _installing) return;
    setState(() {
      _downloading = true;
      _progress = 0;
      _received = 0;
      _total = candidate.asset.sizeBytes > 0 ? candidate.asset.sizeBytes : null;
      _download = null;
    });
    final result = await widget.repository.downloadUpdate(
      candidate,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() {
          _received = received;
          _total = total ?? _total;
          final totalBytes = _total;
          _progress = totalBytes != null && totalBytes > 0
              ? (received / totalBytes).clamp(0.0, 1.0)
              : null;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _download = result;
      _downloading = false;
      _progress = result.ok ? 1 : null;
    });
  }

  Future<void> _install(String path) async {
    if (_installing) return;
    setState(() => _installing = true);
    final ok = await widget.repository.installUpdate(path);
    if (!mounted) return;
    setState(() => _installing = false);
    if (!ok) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text(
            AppLocalizations.of(context).strings.settingUpdateInstallFailed),
      ));
    }
  }

  String _bytesLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final result = _result;
    final candidate = result?.candidate;
    final download = _download;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        GlassPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.system_update_alt, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(strings.settingUpdateTitle,
                        style: theme.textTheme.titleMedium),
                  ),
                  Text(
                    'v${widget.repository.appVersion.isEmpty ? "?" : widget.repository.appVersion}',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: DSTheme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                strings.settingUpdateSub,
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: DSTheme.textSecondary),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _checking || _downloading ? null : _check,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: Text(_checking
                        ? strings.settingUpdateChecking
                        : strings.settingUpdateCheck),
                  ),
                  if (candidate != null && download?.ok != true)
                    OutlinedButton.icon(
                      onPressed:
                          _downloading ? null : () => _startDownload(candidate),
                      icon: const Icon(Icons.download, size: 18),
                      label: Text(_downloading
                          ? strings.settingUpdateDownloading((_progress == null
                                  ? null
                                  : (_progress! * 100).round()) ??
                              0)
                          : strings.settingUpdateDownload),
                    ),
                  if (download?.ok == true)
                    FilledButton.icon(
                      onPressed:
                          _installing ? null : () => _install(download!.path),
                      icon: const Icon(Icons.install_desktop, size: 18),
                      label: Text(_installing
                          ? strings.settingUpdateInstalling
                          : strings.settingUpdateInstall),
                    ),
                ],
              ),
              if (_downloading) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _total == null
                      ? _bytesLabel(_received)
                      : '${_bytesLabel(_received)} / ${_bytesLabel(_total!)}',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: DSTheme.textSecondary),
                ),
              ],
              if (result != null && !_checking) ...[
                const SizedBox(height: 10),
                Text(
                  !result.ok
                      ? strings.settingUpdateFailed(result.error)
                      : result.hasUpdate
                          ? strings.settingUpdateFound(
                              result.candidate!.version.toString())
                          : strings.settingUpdateLatest(
                              (result.latest ?? result.candidate?.version)
                                      ?.toString() ??
                                  widget.repository.appVersion),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: result.ok
                        ? (result.hasUpdate
                            ? DSTheme.primary
                            : DSTheme.textSecondary)
                        : DSTheme.danger,
                  ),
                ),
                if (result.hasUpdate &&
                    result.candidate!.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: SingleChildScrollView(
                      child: Text(
                        result.candidate!.notes.trim(),
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: DSTheme.textSecondary),
                      ),
                    ),
                  ),
                ],
              ],
              if (download != null) ...[
                const SizedBox(height: 8),
                Text(
                  download.ok
                      ? strings
                          .settingUpdateDownloaded(download.checksumVerified)
                      : strings.settingUpdateDownloadFailed(download.error),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: download.ok ? DSTheme.textSecondary : DSTheme.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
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

/// 通知使用权状态卡：已授权 / 未授权 + 跳系统设置。
///
/// 为什么需要它：`notifySync` 只表达「愿意同步」，真正能读到别的应用通知的前提是
/// 系统里的「通知使用权」（`Settings.Secure.enabled_notification_listeners`）已授予
/// 本应用。没授权时原生 `getActiveNotifications` 永远回空表，用户只会以为功能坏了。
/// 从系统设置返回时按生命周期 `resumed` 重新查询，不会停留在旧状态。
class _NotificationAccessCard extends StatefulWidget {
  final MeshRepository repository;

  const _NotificationAccessCard({required this.repository});

  @override
  State<_NotificationAccessCard> createState() =>
      _NotificationAccessCardState();
}

class _NotificationAccessCardState extends State<_NotificationAccessCard>
    with WidgetsBindingObserver {
  bool? _enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final enabled = await widget.repository.notificationAccessEnabled();
    if (!mounted) return;
    setState(() => _enabled = enabled);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final enabled = _enabled;
    final status = enabled == null
        ? strings.settingNotifyAccessChecking
        : (enabled
            ? strings.settingNotifyAccessGranted
            : strings.settingNotifyAccessMissing);
    return GlassPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            strings.settingNotifyAccessTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            status,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: enabled == false
                      ? DSTheme.warning
                      : DSTheme.textSecondary,
                ),
          ),
          if (enabled == false) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: () async {
                  await widget.repository.openNotificationSettings();
                  // 用户可能立刻切回来，稍等一帧再查一次。
                  await Future<void>.delayed(const Duration(milliseconds: 300));
                  await _refresh();
                },
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: Text(strings.settingNotifyAccessOpen),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 命令白名单：登记本机允许被对端按 ID 触发的程序。
///
/// 设计要点：路径与参数只存在本机，对端只能传 ID；因此哪怕对端被完全攻陷，
/// 也只能在「用户自己登记过的程序」里挑选，无法注入任意命令。
class _CommandWhitelistCard extends StatelessWidget {
  final MeshRepository repository;

  const _CommandWhitelistCard({required this.repository});

  Future<void> _openEditor(
    BuildContext context,
    CommandWhitelistEntry? existing,
  ) async {
    final strings = AppLocalizations.of(context).strings;
    final idController = TextEditingController(text: existing?.id ?? '');
    final pathController = TextEditingController(text: existing?.path ?? '');
    final argsController = TextEditingController(
      text: existing?.args.join(' ') ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        // 弹窗按内容定宽，窄屏由 insetPadding 收边。
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        title: Text(
          existing == null
              ? strings.commandWhitelistAdd
              : strings.commandWhitelistEdit,
        ),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: idController,
                  decoration: InputDecoration(
                    labelText: strings.commandWhitelistIdLabel,
                    helperText: strings.commandWhitelistIdHint,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pathController,
                  decoration: InputDecoration(
                    labelText: strings.commandWhitelistPathLabel,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: argsController,
                  decoration: InputDecoration(
                    labelText: strings.commandWhitelistArgsLabel,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.save),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final id = idController.text.trim();
    final path = pathController.text.trim();
    final args = argsController.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((item) => item.isNotEmpty)
        .toList();
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!CommandWhitelistEntry.isValidId(id)) {
      messenger?.showSnackBar(
        SnackBar(content: Text(strings.commandWhitelistInvalidId)),
      );
      return;
    }
    if (!CommandWhitelistEntry.isExecutablePath(path)) {
      messenger?.showSnackBar(
        SnackBar(content: Text(strings.commandWhitelistInvalidPath)),
      );
      return;
    }
    final entry = CommandWhitelistEntry(
      id: id,
      label: existing?.label.isNotEmpty == true ? existing!.label : id,
      path: path,
      args: args,
    );
    final ok = repository.upsertCommandWhitelistEntry(entry);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? strings.commandWhitelistSaved
              : strings.commandWhitelistInvalidPath,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final entries = repository.settings.commandWhitelist;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.settingCommandWhitelist,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => _openEditor(context, null),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(strings.commandWhitelistAdd),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                strings.settingCommandWhitelistHint,
                style: TextStyle(
                  fontSize: 12,
                  color: DSTheme.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              if (entries.isEmpty)
                Text(
                  strings.commandWhitelistEmpty,
                  style: TextStyle(
                    fontSize: 12,
                    color: DSTheme.textSecondary,
                  ),
                )
              else
                for (final entry in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.id,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              Text(
                                entry.args.isEmpty
                                    ? entry.path
                                    : '${entry.path}  ${entry.args.join(' ')}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: DSTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: strings.commandWhitelistEdit,
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () => _openEditor(context, entry),
                        ),
                        IconButton(
                          tooltip: strings.commandWhitelistRemove,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () {
                            final removed = repository
                                .removeCommandWhitelistEntry(entry.id);
                            ScaffoldMessenger.maybeOf(
                              context,
                            )?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  removed
                                      ? strings.commandWhitelistRemoved
                                      : strings.commandWhitelistEmpty,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
