import 'package:ds_protocol/ds_protocol.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 本机摄像头选择入口：多摄设备（笔记本自带 + 外接 USB + 手机多镜头）挑一颗。
///
/// 为什么要它：以前只能按「前置 / 后置」盲选，插了外接摄像头也选不到它，
/// 序号还会随插拔漂移。这里列出原生枚举到的真实设备，按稳定标识保存选择。
/// 布局按内容自适应：只有一行说明 + 一个按钮，不占固定高度；列表在弹窗里
/// 有最大高度，条目多了滚动，不留空。
class CameraDeviceEntry extends StatefulWidget {
  final MeshRepository repository;

  const CameraDeviceEntry({super.key, required this.repository});

  @override
  State<CameraDeviceEntry> createState() => _CameraDeviceEntryState();
}

class _CameraDeviceEntryState extends State<CameraDeviceEntry> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.repository.refreshCameraDevices();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _selectedLabel(AppLocalizations l10n) {
    final selected = widget.repository.settings.cameraDevice;
    if (selected.isEmpty) return l10n.strings.cameraDeviceFollowDefault;
    final match = widget.repository.cameraDevices
        .where((item) => item.id == selected)
        .toList();
    if (match.isEmpty) return selected;
    return match.first.label;
  }

  Future<void> _pick() async {
    final l10n = AppLocalizations.of(context);
    await _refresh();
    if (!mounted) return;
    final devices = widget.repository.cameraDevices;
    final current = widget.repository.settings.cameraDevice;
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          // 弹窗宽度跟内容走，但给个上限，横屏也不会拉满一屏。
          title: Text(l10n.strings.cameraDeviceTitle),
          contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 320),
            child: devices.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      widget.repository.cameraDeviceHint.isEmpty
                          ? l10n.strings.cameraDeviceEmpty
                          : widget.repository.cameraDeviceHint,
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView(
                    shrinkWrap: true,
                    children: [
                      ListTile(
                        dense: true,
                        leading: Icon(
                          current.isEmpty
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 20,
                        ),
                        title: Text(l10n.strings.cameraDeviceFollowDefault),
                        subtitle:
                            Text(l10n.strings.cameraDeviceFollowDefaultHint),
                        onTap: () => Navigator.of(dialogContext).pop(''),
                      ),
                      for (final device in devices)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            current == device.id
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                          ),
                          title: Text(device.displayName),
                          subtitle: device.id == device.label
                              ? null
                              : Text(
                                  device.id,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          onTap: () =>
                              Navigator.of(dialogContext).pop(device.id),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.strings.cancel),
            ),
          ],
        );
      },
    );
    if (picked == null) return;
    widget.repository.setCameraDevice(picked);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // 只在摄像头角色可用、且确实有枚举能力时才出现，避免给用户空按钮。
    final roles = widget.repository.localCapability?.peripheralRoles;
    if (roles != null && !roles.contains(PeripheralRole.camera)) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            l10n.strings.cameraDeviceTitle,
            style: theme.textTheme.bodySmall,
          ),
          Text(
            _selectedLabel(l10n),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          OutlinedButton.icon(
            onPressed: _pick,
            icon: _busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.videocam_outlined, size: 16),
            label: Text(l10n.strings.cameraDeviceChoose),
          ),
        ],
      ),
    );
  }
}
