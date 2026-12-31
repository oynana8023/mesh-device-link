import 'dart:io';

/// 目录发送计划：一个待发送条目 = 本机路径 + 对端看到的文件名。
class FolderSendEntry {
  const FolderSendEntry({
    required this.localPath,
    required this.remoteName,
    required this.sizeBytes,
  });

  final String localPath;

  /// 对端收到的文件名。目录结构被拍平成 `根目录_相对路径`，因为接收端只按
  /// 「最后一段文件名」落进自己的收件箱，不替对端创建目录（见
  /// [sanitizeIncomingName] 的注释：对端给的名字不允许决定落在哪）。
  final String remoteName;

  final int sizeBytes;
}

/// 一次「发送整个文件夹」的展开结果。
class FolderSendPlan {
  const FolderSendPlan({
    required this.rootName,
    required this.entries,
    required this.skippedCount,
    required this.totalBytes,
    this.truncated = false,
  });

  /// 根目录名，用于文案（「正在发送 photos」）。
  final String rootName;

  final List<FolderSendEntry> entries;

  /// 被跳过的条目数：符号链接、读不到的项、空文件之外的异常都由这里计数，
  /// 让用户知道「不是所有东西都发了」，而不是默默少发。
  final int skippedCount;

  final int totalBytes;

  /// 是否因数量 / 体积上限提前截断；截断也不静默，交给界面如实提示。
  final bool truncated;

  bool get isEmpty => entries.isEmpty;

  /// 扫描一个目录（递归）并展开成发送计划。
  ///
  /// 取舍：
  /// - 符号链接一律不跟（可能指回父目录造成无限递归，也可能指到系统目录）。
  /// - 隐藏文件照发（用户既然选了目录，`._` 这类系统附带文件也算他的内容）。
  /// - 数量与总量设上限，超过就截断并置 [truncated]，避免一口气把几万个文件
  ///   塞进串行发送队列，界面看起来像卡死。
  static Future<FolderSendPlan> build(
    String rootPath, {
    int maxEntries = 500,
    int maxTotalBytes = 1 << 30,
  }) async {
    final root = Directory(rootPath);
    if (!await root.exists()) {
      return FolderSendPlan(
        rootName: _baseName(rootPath),
        entries: const [],
        skippedCount: 0,
        totalBytes: 0,
      );
    }
    final rootName = _baseName(rootPath);
    final entries = <FolderSendEntry>[];
    var skipped = 0;
    var total = 0;
    var truncated = false;

    List<FileSystemEntity> children;
    try {
      children = await root.list(recursive: true, followLinks: false).toList();
    } on FileSystemException {
      return FolderSendPlan(
        rootName: rootName,
        entries: const [],
        skippedCount: 1,
        totalBytes: 0,
      );
    }

    for (final entity in children) {
      if (entity is Link) {
        skipped += 1;
        continue;
      }
      if (entity is! File) continue; // 目录只是路径容器，本身不发送
      if (entries.length >= maxEntries || total >= maxTotalBytes) {
        truncated = true;
        break;
      }
      int size;
      try {
        size = await entity.length();
      } on FileSystemException {
        skipped += 1;
        continue;
      }
      final rel = _relative(entity.path, root.path);
      entries.add(FolderSendEntry(
        localPath: entity.path,
        remoteName: _flattenedName(rootName, rel),
        sizeBytes: size,
      ));
      total += size;
    }

    return FolderSendPlan(
      rootName: rootName,
      entries: entries,
      skippedCount: skipped,
      totalBytes: total,
      truncated: truncated,
    );
  }
}

String _baseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final trimmed = normalized.endsWith('/')
      ? normalized.substring(0, normalized.length - 1)
      : normalized;
  final slash = trimmed.lastIndexOf('/');
  final name = slash >= 0 ? trimmed.substring(slash + 1) : trimmed;
  return name.isEmpty ? 'folder' : name;
}

String _relative(String filePath, String rootPath) {
  final file = filePath.replaceAll('\\', '/');
  final root = rootPath.replaceAll('\\', '/');
  final prefix = root.endsWith('/') ? root : '$root/';
  if (file.startsWith(prefix)) return file.substring(prefix.length);
  return _baseName(file);
}

/// `photos` + `2024/a.jpg` → `photos_2024_a.jpg`。
///
/// 只用下划线拍平，不插入分隔符：接收端会再洗一遍名字，带路径的名字只会被
/// 砍成最后一段，反而丢信息。
String _flattenedName(String rootName, String relativePath) {
  final cleansed = relativePath.replaceAll('\\', '/').replaceAll('/', '_');
  final combined = '${rootName}_$cleansed';
  if (combined.length <= 120) return combined;
  // 保留结尾的扩展名，超长名字砍中段，否则对端只看得到一串前缀。
  final dot = combined.lastIndexOf('.');
  final ext =
      dot > 0 && combined.length - dot <= 12 ? combined.substring(dot) : '';
  final keep = 120 - ext.length;
  return '${combined.substring(0, keep)}$ext';
}
