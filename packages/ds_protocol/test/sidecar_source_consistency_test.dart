import 'dart:io';

import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 目录与侧车源码一致性静态校验。
///
/// 落地目录（`mobileImplementedCommands` / `desktopImplementedCommands`）必须与
/// 两侧车实际分发分支一一对应：目录登记的命令名应出现在对应侧车源码的字符串字面量中。
/// 防止出现「目录声明已落地、侧车却无分发分支」的漂移（该命令下发后会落入兜底
/// `unsupported`，但能力面仍把入口暴露给对端）。
///
/// 侧车源码不在本环境时（如仅打包协议包、源码未检出）跳过断言，不记失败。
void main() {
  Directory _repoRoot(Directory start) {
    var dir = start;
    for (var i = 0; i < 6; i++) {
      if (Directory('${dir.path}/apps').existsSync()) return dir;
      dir = dir.parent;
    }
    return start;
  }

  File _repoFile(Directory root, String rel) => File('${root.path}/$rel');

  test('desktop 目录命令均出现在 Windows 侧车分发分支', () {
    final root = _repoRoot(Directory.current);
    final cpp = _repoFile(
      root,
      'apps/desktop/windows/runner/mesh_platform_handler.cpp',
    );
    if (!cpp.existsSync()) return; // 源码不在环境，跳过源码校验。

    final src = cpp.readAsStringSync();
    for (final command in desktopImplementedCommands) {
      expect(src.contains('"${command.name}"'), isTrue,
          reason: 'desktop 目录登记 ${command.name}，但 cpp 侧车分发未见该命令名字面量');
    }
  });

  test('mobile 目录命令均出现在 Android 侧车分发分支', () {
    final root = _repoRoot(Directory.current);
    final kt = _repoFile(
      root,
      'apps/mobile/android/app/src/main/kotlin/com/devicemesh/mobile/MainActivity.kt',
    );
    if (!kt.existsSync()) return; // 源码不在环境，跳过源码校验。

    final src = kt.readAsStringSync();
    for (final command in mobileImplementedCommands) {
      expect(src.contains('"${command.name}"'), isTrue,
          reason: 'mobile 目录登记 ${command.name}，但 Kotlin 侧车分发未见该命令名字面量');
    }
  });

  test('Android 侧车实际分发命令均已登记进 mobile 目录（反向无漏登）', () {
    final root = _repoRoot(Directory.current);
    final kt = _repoFile(
      root,
      'apps/mobile/android/app/src/main/kotlin/com/devicemesh/mobile/MainActivity.kt',
    );
    if (!kt.existsSync()) return;

    final src = kt.readAsStringSync();
    for (final command in DeviceCommand.values) {
      final implemented = src.contains('"${command.name}"');
      expect(
        !implemented || mobileImplementedCommands.contains(command),
        isTrue,
        reason: 'mobile 侧车分发 ${command.name}，但未登记进 mobile 落地目录，能力面将不暴露',
      );
    }
  });

  test('desktop 侧车实际分发命令均已登记进 desktop 目录（反向无漏登）', () {
    final root = _repoRoot(Directory.current);
    final cpp = _repoFile(
      root,
      'apps/desktop/windows/runner/mesh_platform_handler.cpp',
    );
    if (!cpp.existsSync()) return;

    final src = cpp.readAsStringSync();
    for (final command in DeviceCommand.values) {
      final implemented = src.contains('"${command.name}"');
      // 高危命令（锁屏 / 休眠 / 重启 / 注销等）原生已实现也故意不进目录：
      // 按 §19 规则要专项审批 + 真机验收后才能对端暴露，这里放行不误报。
      final exempt = dangerousCommands.contains(command);
      expect(
        !implemented || exempt || desktopImplementedCommands.contains(command),
        isTrue,
        reason: 'desktop 侧车分发 ${command.name}，但未登记进 desktop 落地目录，能力面将不暴露',
      );
    }
  });

  DeviceCommand? _commandByName(String name) {
    for (final command in DeviceCommand.values) {
      if (command.name == name) return command;
    }
    return null;
  }

  test('文档矩阵 §5 已落地标记与落地目录双向一致', () {
    final root = _repoRoot(Directory.current);
    final doc = _repoFile(root, 'docs/19-compatibility-matrix.md');
    if (!doc.existsSync()) return;

    final docMobile = <DeviceCommand>{};
    final docDesktop = <DeviceCommand>{};
    for (final line in doc.readAsStringSync().split('\n')) {
      if (!line.startsWith('|')) continue;
      final token = RegExp(r'`(\w+)`').firstMatch(line);
      if (token == null) continue;
      final command = _commandByName(token.group(1)!);
      if (command == null) continue; // 非命令枚举的反引号术语跳过。
      final cells = line.split('|');
      final androidCell = cells.length > 2 ? cells[2] : '';
      final desktopCell = cells.length > 3 ? cells[3] : '';
      if (androidCell.contains('已落地')) docMobile.add(command);
      if (desktopCell.contains('已落地')) docDesktop.add(command);
    }

    expect(
      docMobile,
      mobileImplementedCommands,
      reason: '文档 Android 列「已落地」标记与 mobile 落地目录不一致',
    );
    expect(
      docDesktop,
      desktopImplementedCommands,
      reason: '文档 Windows 列「已落地」标记与 desktop 落地目录不一致',
    );
  });
}
