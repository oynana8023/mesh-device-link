import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ds_protocol/ds_protocol.dart';

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 投屏采集目标：抓哪块屏 + 是否把鼠标指针合成进画面。
///
/// 为什么要有这个入口：Windows 侧车的 `monitorIndex` / `includeCursor` 早就
/// 实现了（DXGI `EnumOutputs(i)` / GDI `EnumDisplayMonitors` + `DrawIconEx`），
/// 但仓库里的 `monitorIndexForCapture` 一直是死字段——多显示器用户只能看
/// 主屏，鼠标在副屏上操作时手机画面里既没有指针也没反应。
///
/// 选项来自**对端的硬件快照**（它自己上报的显示器清单），对端没上报就只给
/// 「主屏 / 全部」两项，不编造屏幕数量。
class CaptureTargetEntry extends StatelessWidget {
  final MeshRepository repository;
  final String peerId;

  const CaptureTargetEntry({
    super.key,
    required this.repository,
    required this.peerId,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    final monitors = repository.peerMonitors(peerId);
    final index = repository.monitorIndexForCapture;
    final label = _targetLabel(strings, monitors, index);
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            onPressed: () => _pickMonitor(context, strings, monitors),
            icon: const Icon(Icons.monitor, size: 18),
            label: Text('${strings?.captureTargetTitle ?? '投屏画面'}：$label'),
          ),
          // 光标开关：手机上看得见鼠标，才知道该往哪点。
          FilterChip(
            selected: repository.includeCursorInCapture,
            avatar: const Icon(Icons.mouse, size: 16),
            label: Text(strings?.captureCursorLabel ?? '合成鼠标指针'),
            onSelected: (on) => repository.setIncludeCursorInCapture(on),
          ),
        ],
      ),
    );
  }

  String _targetLabel(
    AppStringsDictionary? strings,
    List<MonitorSpec> monitors,
    int index,
  ) {
    final fallbackTitle = strings?.captureTargetTitle ?? '投屏画面';
    if (index < 0) return strings?.captureTargetAuto ?? '自动（主屏）';
    if (index >= monitors.length) {
      // 记住的序号超出了当前清单（拔了一块屏）：如实标注，不静默改值。
      return '$fallbackTitle #${index + 1}（不在当前清单）';
    }
    final monitor = monitors[index];
    final name = monitor.modelName.isNotEmpty
        ? monitor.modelName
        : (monitor.name.isNotEmpty ? monitor.name : '');
    final size = monitor.widthPx > 0 && monitor.heightPx > 0
        ? ' ${monitor.widthPx}×${monitor.heightPx}'
        : '';
    final primaryFlag =
        monitor.primary ? ' · ${strings?.captureTargetPrimary ?? '主屏'}' : '';
    final base = '#${index + 1}';
    return name.isEmpty
        ? '$base$size$primaryFlag'
        : '$base $name$size$primaryFlag';
  }

  Future<void> _pickMonitor(
    BuildContext context,
    AppStringsDictionary? strings,
    List<MonitorSpec> monitors,
  ) async {
    final options = <int>[-1, ...List<int>.generate(monitors.length, (i) => i)];
    final picked = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(strings?.captureTargetTitle ?? '投屏画面'),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      option == repository.monitorIndexForCapture
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(_targetLabel(strings, monitors, option))),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked != null) repository.setMonitorIndexForCapture(picked);
  }
}

/// 是否值得显示入口：对端是 desktop（有 `monitorIndex` 参数）且副屏角色可用。
bool captureTargetAvailable(MeshRepository repository, String peerId) {
  final session = repository.sessionOf(peerId);
  if (session == null) return false;
  if (session.device.info.type != DeviceType.windows) return false;
  return repository.commandAvailable(peerId, DeviceCommand.peripheralStart);
}

/// 摄像头前后置切换（本机推摄像头给对端时才有意义）。
///
/// Android 侧车的 `startCameraCapture` 一直接受 `facing`，但 Dart 侧从来没传过，
/// 于是"手机当电脑摄像头"只能用后置——想用前置自拍机位时无解。Windows 侧按设备
/// 枚举摄像头，没有前后之分，因此这个入口只在 Android 本机显示。
class CameraFacingEntry extends StatelessWidget {
  final MeshRepository repository;

  const CameraFacingEntry({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    final front = repository.cameraFacing == 'front';
    return Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            strings?.cameraFacingTitle ?? '摄像头',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ChoiceChip(
            label: Text(strings?.cameraFacingFrontLabel ?? '前置'),
            selected: front,
            onSelected: (_) => repository.setCameraFacing('front'),
          ),
          ChoiceChip(
            label: Text(strings?.cameraFacingBackLabel ?? '后置'),
            selected: !front,
            onSelected: (_) => repository.setCameraFacing('back'),
          ),
        ],
      ),
    );
  }
}

/// 是否值得显示前后置切换：本机是 Android（采集端才认 `facing`）且有摄像头角色。
bool cameraFacingAvailable(MeshRepository repository, String peerId) {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  if (!repository.commandAvailable(peerId, DeviceCommand.peripheralStart)) {
    return false;
  }
  return repository.localCapability?.peripheralRoles
          .contains(PeripheralRole.camera) ??
      false;
}
