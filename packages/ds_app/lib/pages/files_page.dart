import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../l10n/app_strings.dart';
import '../mesh_repository.dart';
import 'shared_widgets.dart';

/// 文件页：共享目录、传输任务、剪贴板收件（只读互访）。
class FilesPage extends StatelessWidget {
  final MeshRepository repository;

  const FilesPage({required this.repository});

  @override
  Widget build(BuildContext context) {
    final peer = repository.selectedPeer;
    final dir = peer == null ? null : repository.dirOf(peer.device.deviceId);
    final transfers = repository.transfers;
    final strings = AppLocalizations.of(context).strings;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: strings.sectionDir),
          if (dir == null || dir.entries.isEmpty)
            EmptyHint(text: strings.emptyDir)
          else
            ...dir.entries.map((e) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FileBrowseTile(entry: e),
                )),
          SectionHeader(title: strings.sectionTransfer),
          if (transfers.isEmpty)
            EmptyHint(text: strings.emptyTransfer)
          else
            ...transfers.map((t) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GlassPanel(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.file_copy, color: DSTheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(t.name,
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text(transferStatusLabel(t.status),
                                  style:
                                      Theme.of(context).textTheme.labelSmall),
                            ],
                          ),
                        ),
                        if (t.progress != null)
                          Text('${(t.progress! * 100).toStringAsFixed(0)}%',
                              style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                )),
          SectionHeader(title: strings.sectionClipboard),
          if (repository.clipboard.isEmpty)
            EmptyHint(text: strings.emptyClipboard)
          else
            ...repository.clipboard.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ClipboardTile(
                    entry: c,
                    sourceLabel: repository.displayNameOf(c.deviceId),
                  ),
                )),
        ],
      ),
    );
  }
}
