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

/// 摄像头曝光 / 对焦控制（本机采集端用）。
///
/// 为什么需要：逆光窗户、拍纸面、夜里拍屏幕时自动曝光会来回呼吸，对端看到
/// 的画面一直在闪。这里给「自动 / 手动」两个 chip，手动时出一个值滑杆。
/// Android 走 Camera2，Windows 走 DirectShow 的 IAMCameraControl（Media
/// Foundation 采集源通常也实现它）。摄像头 / 驱动不提供控制时回执里写清
/// unsupported 并原样显示在下方，不假装生效。
class CameraExposureFocusEntry extends StatefulWidget {
  final MeshRepository repository;

  const CameraExposureFocusEntry({super.key, required this.repository});

  @override
  State<CameraExposureFocusEntry> createState() =>
      _CameraExposureFocusEntryState();
}

class _CameraExposureFocusEntryState extends State<CameraExposureFocusEntry> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final strings = l10n.strings;
    final theme = Theme.of(context);
    final settings = widget.repository.settings;
    final hint = widget.repository.cameraControlHint;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(strings.cameraDeviceTitle, style: theme.textTheme.bodySmall),
            ChoiceChip(
              label: Text(strings.cameraExposureAuto),
              selected: settings.cameraAutoExposure,
              onSelected: (_) => widget.repository.setCameraAutoExposure(true),
            ),
            ChoiceChip(
              label: Text(strings.cameraExposureManual),
              selected: !settings.cameraAutoExposure,
              onSelected: (_) => widget.repository.setCameraAutoExposure(false),
            ),
            if (!settings.cameraAutoExposure)
              Text(
                strings.cameraExposureMsLabel(settings.cameraExposureMs),
                style: theme.textTheme.bodySmall,
              ),
            const SizedBox(width: 4),
            ChoiceChip(
              label: Text(strings.cameraFocusAuto),
              selected: settings.cameraAutoFocus,
              onSelected: (_) => widget.repository.setCameraAutoFocus(true),
            ),
            ChoiceChip(
              label: Text(strings.cameraFocusManual),
              selected: !settings.cameraAutoFocus,
              onSelected: (_) => widget.repository.setCameraAutoFocus(false),
            ),
          ],
        ),
        if (!settings.cameraAutoExposure)
          Slider(
            key: const ValueKey('camera-exposure-slider'),
            value: settings.cameraExposureMs.toDouble(),
            min: 1,
            max: 200,
            divisions: 199,
            label: strings.cameraExposureMsLabel(settings.cameraExposureMs),
            onChanged: (v) => widget.repository.setCameraExposureMs(v.round()),
          ),
        if (!settings.cameraAutoFocus)
          Slider(
            key: const ValueKey('camera-focus-slider'),
            value: settings.cameraFocusDip,
            min: 0,
            max: 10,
            divisions: 100,
            label: strings.cameraFocusDipLabel(
              settings.cameraFocusDip.toStringAsFixed(2),
            ),
            onChanged: (v) => widget.repository.setCameraFocusDip(v),
          ),
        if (hint.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 2, right: 2),
            child: Text(
              hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
