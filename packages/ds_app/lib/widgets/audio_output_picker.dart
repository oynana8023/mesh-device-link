import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import '../audio_output.dart';
import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';

/// 打开「对端声音从哪个音响出来」选择器。
///
/// 先向对端要清单（`audioOutputList`，结果随 ack 的 data 回来），再列出可选端点：
/// 首项固定是「跟随系统默认」，其余是这台机器真实存在的渲染端点。选中即下发
/// `audioOutputSet`，对端下一帧就从新端点出声。拉不到清单时如实提示原因，
/// 不拿假端点糊弄用户。
Future<void> showAudioOutputPicker(
  BuildContext context,
  MeshRepository repository,
  String peerId,
) async {
  final strings = AppLocalizations.of(context).strings;
  final receipt = await repository.refreshAudioOutputs(peerId);
  if (!context.mounted) return;
  final endpoints = repository.audioOutputsOf(peerId);
  if (!receipt.success || endpoints.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          receipt.message?.trim().isNotEmpty == true
              ? receipt.message!
              : strings.audioOutputEmpty,
        ),
      ),
    );
    return;
  }

  final selected = await showDialog<String>(
    context: context,
    builder: (dialogContext) => _AudioOutputDialog(
      title: strings.audioOutputTitle,
      endpoints: endpoints,
      current: repository.selectedAudioOutputOf(peerId),
    ),
  );
  if (selected == null || !context.mounted) return;
  final applied = await repository.setAudioOutput(
    peerId,
    selected.isEmpty ? '' : _rawIdOf(endpoints, selected),
  );
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        applied.success
            ? (applied.message?.trim().isNotEmpty == true
                ? applied.message!
                : strings.audioOutputApplied)
            : (applied.message?.trim().isNotEmpty == true
                ? applied.message!
                : strings.audioOutputFailed),
      ),
    ),
  );
}

/// 选中的键 → 端点原始 ID（Windows 字符串 / Android 整数原样回传）。
Object _rawIdOf(List<AudioOutputEndpoint> endpoints, String key) {
  for (final endpoint in endpoints) {
    if (endpoint.key == key) return endpoint.id;
  }
  return key;
}

class _AudioOutputDialog extends StatelessWidget {
  final String title;
  final List<AudioOutputEndpoint> endpoints;
  final String? current;

  const _AudioOutputDialog({
    required this.title,
    required this.endpoints,
    required this.current,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    return AlertDialog(
      title: Text(title),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: ConstrainedBox(
        // 只设上限：窄屏（手机竖屏）自动收窄到对话框可用宽度，不留横向溢出。
        constraints: const BoxConstraints(maxWidth: 360),
        child: ListView(
          shrinkWrap: true,
          children: [
            RadioListTile<String>(
              value: '',
              // ignore: deprecated_member_use
              groupValue: current ?? '',
              // ignore: deprecated_member_use
              onChanged: (v) => Navigator.of(context).pop(v),
              title: Text(strings?.audioOutputFollowSystem ?? '跟随系统默认'),
            ),
            for (final endpoint in endpoints)
              RadioListTile<String>(
                value: endpoint.key,
                // ignore: deprecated_member_use
                groupValue: current ?? '',
                // ignore: deprecated_member_use
                onChanged: (v) => Navigator.of(context).pop(v),
                title: Text(endpoint.label),
                subtitle: endpoint.isDefault
                    ? Text(strings?.audioOutputCurrentDefault ?? '当前系统默认')
                    : null,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            strings?.audioOutputCancel ?? '取消',
          ),
        ),
      ],
    );
  }
}

/// 外设分区里的「声音输出」入口按钮；对端不支持该命令时不渲染。
class AudioOutputEntry extends StatelessWidget {
  final MeshRepository repository;
  final String peerId;
  final bool enabled;

  const AudioOutputEntry({
    super.key,
    required this.repository,
    required this.peerId,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.maybeOf(context)?.strings;
    final selected = repository.selectedAudioOutputOf(peerId);
    var label = strings?.audioOutputFollowSystem ?? '跟随系统默认';
    if (selected != null) {
      for (final endpoint in repository.audioOutputsOf(peerId)) {
        if (endpoint.key == selected) {
          label = endpoint.label;
          break;
        }
      }
      // 清单还没拉过（或端点已拔掉）时用端点键兜底，别显示成「跟随默认」误导。
      if (label == (strings?.audioOutputFollowSystem ?? '跟随系统默认')) {
        label = selected;
      }
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: enabled
            ? () => showAudioOutputPicker(context, repository, peerId)
            : null,
        icon: const Icon(Icons.speaker, size: 18),
        label: Text('${strings?.audioOutputTitle ?? '声音输出'}：$label'),
      ),
    );
  }
}

/// 是否值得显示入口：对端确实声明了 `audioOutputSet` 才给。
bool audioOutputAvailable(MeshRepository repository, String peerId) =>
    repository.commandAvailable(peerId, DeviceCommand.audioOutputSet);
