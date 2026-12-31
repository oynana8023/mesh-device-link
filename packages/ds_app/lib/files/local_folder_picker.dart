import 'package:file_selector/file_selector.dart' as selector;

/// 本机目录选择入口：给「接收目录」这类"指一个文件夹"的场景用。
///
/// 与文件选择器同样包一层的原因一致：`file_selector` 走平台通道，测试与无
/// 实现端的平台会抛 `MissingPluginException`，由调用方决定是否退化。
class LocalFolderPicker {
  LocalFolderPicker._();

  /// 测试或无插件平台可替换的实现：返回选中目录的绝对路径，取消返回 null。
  static Future<String?> Function()? override;

  /// 打开系统目录选择器。用户取消返回 null；平台无实现时原样抛出。
  static Future<String?> pick() async {
    final custom = override;
    if (custom != null) return custom();
    final path = await selector.getDirectoryPath();
    if (path == null || path.isEmpty) return null;
    return path;
  }
}
