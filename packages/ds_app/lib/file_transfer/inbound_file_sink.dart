import 'dart:io';
import 'dart:typed_data';

import 'package:ds_control/ds_control.dart';

/// 清洗对端送来的文件名。
///
/// 对端给的 `name` 是不可信输入：可能带路径分隔符、`..`、控制字符，甚至整个
/// 绝对路径。这里只取最后一段、去掉危险字符，长度封顶——**不允许**它决定
/// 落在哪个目录，目录由本机收件箱决定。
String sanitizeIncomingName(String raw) {
  var name = raw.replaceAll('\\', '/');
  final slash = name.lastIndexOf('/');
  if (slash >= 0) name = name.substring(slash + 1);
  name = name.replaceAll('\u0000', '');
  final cleaned = StringBuffer();
  for (final rune in name.runes) {
    if (rune < 0x20 || rune == 0x7F) continue;
    cleaned.writeCharCode(rune);
  }
  var out = cleaned.toString().trim();
  if (out == '.' || out == '..') out = '';
  if (out.length > 120) out = out.substring(0, 120);
  return out.isEmpty ? 'received.bin' : out;
}

/// 把对端给的相关路径切成安全的目录链。
///
/// 对端可能塞 `..`、绝对路径、盘符、控制字符：逐段清洗、丢掉危险段、限制层数，
/// 保证最终只会在收件箱内部建目录，越不出去。
List<String> _safeDirSegments(String relativePath) {
  if (relativePath.isEmpty) return const [];
  final raw = relativePath.replaceAll('\\', '/');
  final out = <String>[];
  for (final segment in raw.split('/')) {
    final trimmed = segment.trim();
    // sanitizeIncomingName 会把空段变成 received.bin；空段与 . / .. 都直接丢。
    if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') continue;
    if (trimmed.contains(':')) continue; // 盘符 / ADS 流：不收
    final cleaned = sanitizeIncomingName(trimmed);
    if (cleaned == 'received.bin' && trimmed != 'received.bin') continue;
    out.add(cleaned);
  }
  // 限深：最多 4 层目录 + 1 个文件名，中间多余的段丢掉（保留最后一段当文件名）。
  if (out.length > 5) {
    return [...out.take(4), out.last];
  }
  return out;
}

/// 相对路径里的目录部分（去掉最后一段文件名）。
List<String> _dirSegmentsOf(String relativePath) {
  final segments = _safeDirSegments(relativePath);
  if (segments.length <= 1) return const [];
  return segments.sublist(0, segments.length - 1);
}

String _fileNameOf(String name, String relativePath) {
  final segments = _safeDirSegments(relativePath);
  if (segments.isEmpty) return sanitizeIncomingName(name);
  return segments.last;
}

/// 在目标目录里给 [name] 找一个不撞车的落盘名。
///
/// 为什么要这个：同名文件夹再发一次（`2024/a.jpg` 换个版本）时，若直接覆盖，
/// 用户上一份就没了，而「覆盖 / 保留」这个选择他从来没做过。默认改成
/// `a (1).jpg` 这种后缀，谁都不丢。
///
/// `existing` 由调用方给（已存在的文件名集合），比较口径与文件系统一致：
/// Windows / Android 上的 FAT、NTFS 默认不区分大小写，所以传
/// `caseInsensitive: true`；Linux / macOS 桌面版按大小写敏感处理。
String resolveUniqueFileName(
  String name,
  Iterable<String> existing, {
  bool caseInsensitive = false,
}) {
  String key(String value) => caseInsensitive ? value.toLowerCase() : value;
  final used = existing.map(key).toSet();
  if (!used.contains(key(name))) return name;

  // 拆出主干与后缀：`a.tar.gz` 归到 `a.tar` + `.gz` 还是 `a` + `.tar.gz`？
  // 按「最后一个点」切最直观，用户看到的编号也最短。
  final dot = name.lastIndexOf('.');
  final hasExt = dot > 0 && dot < name.length - 1;
  final stem = hasExt ? name.substring(0, dot) : name;
  final ext = hasExt ? name.substring(dot) : '';
  for (var index = 1; index <= 999; index++) {
    final candidate = '$stem ($index)$ext';
    if (!used.contains(key(candidate))) return candidate;
  }
  // 极端情况（同一目录下上千个同名）用时间戳兜底，绝不返回会覆盖的名字。
  return '${stem}_${DateTime.now().millisecondsSinceEpoch}$ext';
}

/// 入站文件的落盘代理：先写 `.part`，收齐后改名成正式文件。
///
/// 为什么必须两段式：中途失败时，用户目录里不该出现一个「看起来完整、其实
/// 半截」的文件；`.part` 既能让续传接上，又能一眼看出没传完。
class InboundFileSink {
  InboundFileSink({
    required this.taskId,
    required this.name,
    required this.directory,
    this.expectedTotalSize,
    String relativePath = '',
  })  : safeDirs = _dirSegmentsOf(relativePath),
        safeName = _fileNameOf(name, relativePath);

  final String taskId;

  /// 对端声明的原始文件名（仅用于展示）。
  final String name;

  /// 清洗后的落盘文件名。带 [safeDirs] 时取相对路径的最后一段，这样就得到
  /// 「收件箱/目录/文件」，而不是「收件箱/目录_文件」这种拍平名。
  final String safeName;

  /// 收件目录下的子目录链（相对、已清洗、已限深）；空表示直接落收件箱。
  final List<String> safeDirs;

  /// 收件目录根；调用方负责创建，实际落盘位置见 [targetDirectory]。
  final Directory directory;

  final int? expectedTotalSize;

  /// 真正落盘的文件名：默认等于 [safeName]，同目录已有同名文件时换成
  /// `name (1).ext`。[prepare] 里定一次，续传沿用同一个名字，不会改名换姓。
  String _resolvedName = '';

  RandomAccessFile? _raf;
  FileChunkReceiver? _receiver;
  bool _closed = false;
  int _written = 0;

  /// 实际落盘目录：收件箱根 + 相对子目录。
  Directory get targetDirectory => safeDirs.isEmpty
      ? directory
      : Directory([
          directory.path,
          ...safeDirs,
        ].join(Platform.pathSeparator));

  /// 正式文件路径（落盘名在 [prepare] 之后才是最终值）。
  String get finalPath => '${targetDirectory.path}${Platform.pathSeparator}'
      '${_resolvedName.isEmpty ? safeName : _resolvedName}';

  /// 临时文件路径。
  String get partPath => '$finalPath.part';

  /// 落盘名在同一目录下撞车时是否算同名（Windows / Android 默认不区分大小写）。
  bool get caseInsensitiveNames => Platform.isWindows || Platform.isAndroid;

  /// 已落盘字节。
  int get receivedBytes => _receiver?.receivedBytes ?? 0;

  /// 是否已收完并改名。
  bool get isComplete => _closed;

  /// 断点续传：目录里已有同名的 `.part` 时，把它的长度作为续传起点。
  ///
  /// 返回续传起点（没有旧 `.part` 时返回 0）。仅当旧文件不比预期总长大时
  /// 才续传，否则按脏数据删掉重来。
  Future<int> prepare({int? totalSize}) async {
    await targetDirectory.create(recursive: true);
    await _resolveName();
    final part = File(partPath);
    if (!await part.exists()) return 0;
    final length = await part.length();
    final total = totalSize ?? expectedTotalSize;
    if (total != null && total >= 0 && length > total) {
      await part.delete();
      return 0;
    }
    return length;
  }

  /// 定下最终落盘名：同名 `.part` 存在时沿用（续传），否则避开已有文件。
  Future<void> _resolveName() async {
    final existing = <String>[];
    await for (final entity in targetDirectory.list(followLinks: false)) {
      existing.add(entity.uri.pathSegments.last);
    }
    // 已存在的 `.part` 说明上次就是这个名字，续传必须接着写它，
    // 否则会把半截文件当成「另一个文件」重开一份。
    final samePart = existing
        .where((name) => name.toLowerCase() == '$safeName.part'.toLowerCase());
    if (samePart.isNotEmpty) {
      _resolvedName = safeName;
      return;
    }
    _resolvedName = resolveUniqueFileName(
      safeName,
      existing.where((name) => !name.endsWith('.part')),
      caseInsensitive: caseInsensitiveNames,
    );
  }

  /// 喂入一帧，返回装配结果；`accepted` 时数据已落盘。
  Future<AssembledChunk> accept(Uint8List frame) async {
    final receiver = _receiver ??= FileChunkReceiver(
      taskId: taskId,
      expectedTotalSize: expectedTotalSize,
      write: _writeAt,
    );
    final result = await receiver.accept(frame);
    if (result.complete) {
      await _finish();
    }
    return result;
  }

  /// 续传起点设置（接上已有 `.part`）。
  void resumeFrom(int offset) {
    final receiver = _receiver ??= FileChunkReceiver(
      taskId: taskId,
      expectedTotalSize: expectedTotalSize,
      write: _writeAt,
    );
    receiver.resumeFrom(offset);
    _written = offset;
  }

  /// 顺序追加写。
  ///
  /// Dart 的 `RandomAccessFile` 只能「截断写」或「追加写」，没有稳定的
  /// 「按偏移原地写」；好在装配器只放行连续分片，所以追加写与按偏移写
  /// 结果一致。这里对偏移做一次防御性校验，一旦不连续就报错，绝不写花文件。
  Future<void> _writeAt(int offset, Uint8List bytes) async {
    if (offset != _written) {
      throw StateError('写入偏移不连续：预期 $_written，实际 $offset');
    }
    final raf =
        _raf ??= await File(partPath).open(mode: FileMode.writeOnlyAppend);
    await raf.writeFrom(bytes);
    _written = offset + bytes.length;
  }

  Future<void> _finish() async {
    await _raf?.flush();
    await _raf?.close();
    _raf = null;
    final part = File(partPath);
    if (await part.exists()) {
      // 双保险：并发两个同名任务时 prepare 可能都拿到同一个名字，
      // 这里再确认一次，绝不用 rename 覆盖别人的文件。
      final target = File(finalPath);
      if (await target.exists()) {
        final existing = <String>[];
        await for (final entity in targetDirectory.list(followLinks: false)) {
          existing.add(entity.uri.pathSegments.last);
        }
        _resolvedName = resolveUniqueFileName(
          safeName,
          existing,
          caseInsensitive: caseInsensitiveNames,
        );
      }
      await part.rename(finalPath);
    }
    _closed = true;
  }

  /// 放弃本次传输：关闭句柄，保留 `.part` 供下次续传。
  Future<void> abort() async {
    await _raf?.close();
    _raf = null;
  }
}
