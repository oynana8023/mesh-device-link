/// 对端共享目录中的文件/目录元数据（只读模型）。
///
/// 通道只暴露浏览与复制；删除、移动、重命名、写入、覆盖在协议层禁用。
import 'enum_decode.dart';

class FileEntry {
  /// 文件名（不含父目录）。
  final String name;

  /// 对端设备内的相对路径。
  final String path;

  /// 是否为目录。
  final bool isDir;

  /// 文件大小（字节）；目录为 null。
  final int? size;

  /// 最后修改时间（Unix 毫秒），未知为 null。
  final int? modifiedAt;

  /// 可选 MIME 类型。
  final String? mimeType;

  const FileEntry({
    required this.name,
    required this.path,
    required this.isDir,
    this.size,
    this.modifiedAt,
    this.mimeType,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'path': path,
        'isDir': isDir,
        'size': size,
        'modifiedAt': modifiedAt,
        'mimeType': mimeType,
      };

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
        name: asStringOrEmpty(json['name']),
        path: asStringOrEmpty(json['path']),
        isDir: asBoolOr(json['isDir'], false),
        size: json['size'] is num ? (json['size'] as num).toInt() : null,
        modifiedAt: json['modifiedAt'] is num
            ? (json['modifiedAt'] as num).toInt()
            : null,
        mimeType: asStringOrNull(json['mimeType']),
      );
}
