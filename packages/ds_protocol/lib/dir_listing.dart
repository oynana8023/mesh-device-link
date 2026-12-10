import 'file_entry.dart';
import 'enum_decode.dart';

/// 某个目录的浏览清单（只读）。
class DirListing {
  /// 当前目录相对路径；根为 `/`。
  final String path;

  /// 父目录路径；根目录为 null。
  final String? parent;

  /// 目录内条目（文件 + 子目录）。
  final List<FileEntry> entries;

  const DirListing({
    required this.path,
    this.parent,
    this.entries = const [],
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'parent': parent,
        'entries': entries.map((e) => e.toJson()).toList(),
      };

  factory DirListing.fromJson(Map<String, dynamic> json) => DirListing(
        path: asStringOrNull(json['path']) ?? '/',
        parent: asStringOrNull(json['parent']),
        entries: (json['entries'] is List ? json['entries'] as List : const [])
            .whereType<Map>()
            .map((e) => FileEntry.fromJson(e.cast<String, dynamic>()))
            .toList(),
      );
}
