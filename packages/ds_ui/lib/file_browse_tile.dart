import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';

import 'app_theme.dart';
import 'glass_panel.dart';
import 'l10n/ui_localizations.dart';

/// 文件 / 目录浏览条目（只读互访）。
class FileBrowseTile extends StatelessWidget {
  final FileEntry entry;
  final VoidCallback? onTap;

  const FileBrowseTile({super.key, required this.entry, this.onTap});

  String _formatSize(int? bytes) {
    if (bytes == null) return '—';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
  }

  String _formatTime(int? ms) {
    if (ms == null) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final icon = entry.isDir ? Icons.folder : _iconForMime(entry.mimeType);
    final subtitle =
        entry.isDir ? strings.dirLabel : _formatTime(entry.modifiedAt);

    return GlassPanel(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, color: DSTheme.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(entry.name,
                    style: theme.textTheme.titleMedium,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(subtitle, style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          if (!entry.isDir)
            Text(_formatSize(entry.size), style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }

  IconData _iconForMime(String? mime) {
    if (mime == null) return Icons.insert_drive_file;
    if (mime.startsWith('image/')) return Icons.image;
    if (mime.startsWith('audio/')) return Icons.audio_file;
    if (mime.startsWith('video/')) return Icons.video_file;
    if (mime.contains('pdf')) return Icons.picture_as_pdf;
    if (mime.contains('zip') || mime.contains('compressed')) {
      return Icons.archive;
    }
    return Icons.insert_drive_file;
  }
}
