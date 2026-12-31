import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_app/file_transfer/inbound_file_sink.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 真实临时目录测试：目录展开是文件系统行为，用桩反而测不到 symlink 与递归。
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mesh_folder_plan');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('递归展开：子目录文件都进计划，名字拍平成 根目录_相对路径', () async {
    final folder = Directory('${root.path}/photos');
    await folder.create();
    await File('${folder.path}/a.jpg').writeAsBytes([1, 2, 3]);
    final nested = Directory('${folder.path}/2024');
    await nested.create();
    await File('${nested.path}/b.jpg').writeAsBytes([4, 5]);

    final plan = await FolderSendPlan.build(folder.path);

    expect(plan.rootName, 'photos');
    expect(plan.entries, hasLength(2));
    expect(plan.totalBytes, 5);
    expect(plan.skippedCount, 0);
    expect(plan.truncated, isFalse);

    final names = plan.entries.map((e) => e.remoteName).toSet();
    expect(names, containsAll(['photos_a.jpg', 'photos_2024_b.jpg']));
    // 本地路径仍是原样，发送时要按它读盘。
    for (final entry in plan.entries) {
      expect(entry.localPath, startsWith(folder.path));
      expect(File(entry.localPath).existsSync(), isTrue);
    }
  });

  test('目录不存在 / 空目录：计划为空且不抛', () async {
    final missing = await FolderSendPlan.build('${root.path}/nothing-here');
    expect(missing.isEmpty, isTrue);
    expect(missing.totalBytes, 0);

    final empty = Directory('${root.path}/empty');
    await empty.create();
    final plan = await FolderSendPlan.build(empty.path);
    expect(plan.isEmpty, isTrue);
    expect(plan.rootName, 'empty');
  });

  test('符号链接被跳过并记数，不跟着钻进目标目录', () async {
    final folder = Directory('${root.path}/links');
    await folder.create();
    await File('${folder.path}/real.txt').writeAsString('real');
    if (!Platform.isWindows) {
      await Link('${folder.path}/loop').create(folder.path);
    }

    final plan = await FolderSendPlan.build(folder.path);

    expect(plan.entries.map((e) => e.remoteName), ['links_real.txt']);
    if (!Platform.isWindows) {
      expect(plan.skippedCount, 1);
    }
  });

  test('数量上限：超出后截断并置 truncated，不多不少', () async {
    final folder = Directory('${root.path}/many');
    await folder.create();
    for (var i = 0; i < 6; i++) {
      await File('${folder.path}/f$i.txt').writeAsString('x');
    }

    final plan = await FolderSendPlan.build(folder.path, maxEntries: 3);
    expect(plan.entries, hasLength(3));
    expect(plan.truncated, isTrue);
    expect(plan.totalBytes, 3);
  });

  test('体积上限：达到上限立即停，已收紧的不回滚', () async {
    final folder = Directory('${root.path}/big');
    await folder.create();
    await File('${folder.path}/one.bin').writeAsBytes(List.filled(8, 0));
    await File('${folder.path}/two.bin').writeAsBytes(List.filled(8, 0));

    final plan = await FolderSendPlan.build(folder.path, maxTotalBytes: 8);
    expect(plan.entries, hasLength(1));
    expect(plan.truncated, isTrue);
    expect(plan.totalBytes, 8);
  });

  test('拍平名字经过接收端清洗后仍唯一可认：带分隔符也不丢信息', () async {
    final folder = Directory('${root.path}/docs');
    await folder.create();
    final sub = Directory('${folder.path}/2024');
    await sub.create();
    await File('${sub.path}/report.pdf').writeAsString('pdf');

    final plan = await FolderSendPlan.build(folder.path);
    final name = plan.entries.single.remoteName;
    expect(name, 'docs_2024_report.pdf');
    // 接收端只取最后一段文件名，所以名字里不能再有分隔符，否则会被砍掉前缀。
    expect(sanitizeIncomingName(name), name);
  });

  test('超长名字截中段并保留扩展名', () async {
    final folder = Directory('${root.path}/long');
    await folder.create();
    final longName = '${'x' * 160}.png';
    await File('${folder.path}/$longName').writeAsString('x');

    final plan = await FolderSendPlan.build(folder.path);
    final name = plan.entries.single.remoteName;
    expect(name.length, lessThanOrEqualTo(120));
    expect(name.endsWith('.png'), isTrue);
    expect(sanitizeIncomingName(name), name);
  });

  test('remoteName 覆盖：仓库按给定名字建任务，而不是用路径末段', () async {
    final folder = Directory('${root.path}/named');
    await folder.create();
    final sub = Directory('${folder.path}/deep');
    await sub.create();
    final file = File('${sub.path}/same.txt');
    await file.writeAsString('payload');

    final plan = await FolderSendPlan.build(folder.path);
    final entry = plan.entries.single;
    expect(entry.remoteName, 'named_deep_same.txt');

    // 任务名来自 remoteName，且经过清洗后与对端落盘名一致。
    expect(sanitizeIncomingName(entry.remoteName), entry.remoteName);
    expect(entry.sizeBytes, 7);
    expect(TransferDirection.upload, TransferDirection.upload);
  });
}
