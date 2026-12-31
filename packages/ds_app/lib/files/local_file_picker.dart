import 'package:file_selector/file_selector.dart' as selector;

/// 本机文件选择入口。
///
/// 为什么单独包一层：`file_selector` 走平台通道，换到没有实现端的平台会抛
/// `MissingPluginException`；Widget 测试里也没有真实实现端。调用方只需要
/// 「拿一个路径，或拿到 null」，平台缺失时由上层退化成手填路径，而不是让
/// 用户看着按钮点了没反应。
class LocalFilePicker {
  LocalFilePicker._();

  /// 测试或无插件平台可替换的实现：返回选中文件绝对路径，取消返回 null。
  static Future<String?> Function()? override;

  /// 多选接缝：返回选中的全部路径，取消返回空列表。
  static Future<List<String>> Function()? overrideMany;

  /// 打开系统文件选择器。用户取消返回 null；平台无实现时原样抛出，
  /// 由调用方决定是否退化成「填路径」。
  static Future<String?> pick() async {
    final custom = override;
    if (custom != null) return custom();
    final file = await selector.openFile();
    final path = file?.path;
    if (path == null || path.isEmpty) return null;
    return path;
  }

  /// 打开系统文件选择器做多选：一次挑几个文件就一次排队发几个。
  ///
  /// 取消返回空列表；平台无实现端时同样原样抛出，由调用方退化成手填路径。
  /// 单选接缝存在时会把它当成"只选了一个"来用，测试与老调用方都不必改。
  static Future<List<String>> pickMany() async {
    final customMany = overrideMany;
    if (customMany != null) return customMany();
    final custom = override;
    if (custom != null) {
      final one = await custom();
      return one == null || one.isEmpty ? const <String>[] : <String>[one];
    }
    final files = await selector.openFiles();
    final paths = <String>[
      for (final file in files)
        if (file.path.isNotEmpty) file.path,
    ];
    return paths;
  }
}
