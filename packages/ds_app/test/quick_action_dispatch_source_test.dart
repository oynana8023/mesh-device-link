import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 快捷动作下发参数的源码契约测试。
///
/// 侧车要靠 `kind` 决定走哪条路（组合键 / 启动应用 / 打开网址），只发
/// `actionId` + `target` 的话原生根本无从判断——这正是一路以来的真实缺陷。
/// widget 测试要拉满整页依赖，成本高且易抖，这里用源码断言把契约钉住：
/// 任何一处下发 `runQuickAction` 的地方都必须同时带 `kind`。
void main() {
  Directory _repoRoot(Directory start) {
    var dir = start;
    for (var i = 0; i < 6; i++) {
      if (Directory('${dir.path}/apps').existsSync()) return dir;
      dir = dir.parent;
    }
    return start;
  }

  test('所有 runQuickAction 下发点都带 kind（与 shortcut 组合键）', () {
    final root = _repoRoot(Directory.current);
    final files = <String>[
      'packages/ds_app/lib/pages/overview_page.dart',
      'packages/ds_app/lib/touchpad_screen.dart',
    ];
    var checked = 0;
    for (final rel in files) {
      final file = File('${root.path}/$rel');
      if (!file.existsSync()) continue;
      final src = file.readAsStringSync();
      if (!src.contains('DeviceCommand.runQuickAction')) continue;
      checked++;
      expect(src.contains("'kind': action.kind.name"), isTrue,
          reason: '$rel 下发 runQuickAction 却没带 kind，侧车无法分派');
      expect(src.contains("'shortcut': action.shortcut?.toJson()"), isTrue,
          reason: '$rel 下发 runQuickAction 却没带 shortcut，组合键类动作会空转');
    }
    expect(checked, greaterThan(0), reason: '没有找到任何 runQuickAction 下发点');
  });
}
