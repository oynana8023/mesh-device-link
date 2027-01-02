import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

/// 命令白名单模型：这里的每一条都对应一条安全边界，不达标就必须被拒。
void main() {
  group('CommandWhitelistEntry.isValidId', () {
    test('普通短标识可用', () {
      expect(CommandWhitelistEntry.isValidId('backup'), isTrue);
      expect(CommandWhitelistEntry.isValidId('run_task-2'), isTrue);
    });

    test('空串、纯空格、超长都不可用', () {
      expect(CommandWhitelistEntry.isValidId(''), isFalse);
      expect(CommandWhitelistEntry.isValidId('   '), isFalse);
      expect(CommandWhitelistEntry.isValidId('a' * 32), isTrue);
      expect(CommandWhitelistEntry.isValidId('a' * 33), isFalse);
    });

    test('含空格、制表符、换行、控制字符都不可用', () {
      expect(CommandWhitelistEntry.isValidId('two words'), isFalse);
      expect(CommandWhitelistEntry.isValidId('tab\there'), isFalse);
      expect(CommandWhitelistEntry.isValidId('line\nbreak'), isFalse);
      expect(CommandWhitelistEntry.isValidId('bell\u0007'), isFalse);
      expect(CommandWhitelistEntry.isValidId('del\u007f'), isFalse);
    });

    test('首尾空格不放行（避免同一标识两种写法）', () {
      expect(CommandWhitelistEntry.isValidId(' backup'), isFalse);
      expect(CommandWhitelistEntry.isValidId('backup '), isFalse);
    });
  });

  group('CommandWhitelistEntry.isExecutablePath', () {
    test('只认 .exe，大小写不敏感', () {
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\Tools\a.exe'), isTrue);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\Tools\a.EXE'), isTrue);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\Tools\a.Exe'), isTrue);
    });

    test('脚本与解释器一律拒绝', () {
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\a.bat'), isFalse);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\a.cmd'), isFalse);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\a.ps1'), isFalse);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\a.sh'), isFalse);
      expect(CommandWhitelistEntry.isExecutablePath(r'C:\a.vbs'), isFalse);
    });

    test('空串与只有后缀的写法不可用', () {
      expect(CommandWhitelistEntry.isExecutablePath(''), isFalse);
      expect(CommandWhitelistEntry.isExecutablePath('.exe'), isFalse);
    });
  });

  group('isUsable', () {
    test('标识、路径都合法才算可用', () {
      const ok = CommandWhitelistEntry(
        id: 'backup',
        label: '备份',
        path: r'C:\Tools\backup.exe',
      );
      expect(ok.isUsable, isTrue);
      expect(ok.copyWith(id: 'bad id').isUsable, isFalse);
      expect(ok.copyWith(path: r'C:\Tools\backup.bat').isUsable, isFalse);
      expect(ok.copyWith(path: '').isUsable, isFalse);
    });

    test('参数不参与可用性判定（参数只在接收端本地生效）', () {
      const entry = CommandWhitelistEntry(
        id: 'x',
        label: 'x',
        path: r'C:\x.exe',
        args: ['--flag with space'],
      );
      expect(entry.isUsable, isTrue);
    });
  });

  group('序列化', () {
    test('往返保留全部字段与顺序', () {
      const entry = CommandWhitelistEntry(
        id: 'sync',
        label: '同步脚本',
        path: r'C:\Tools\sync.exe',
        args: ['--fast', '-v'],
      );
      final restored = CommandWhitelistEntry.fromJson(entry.toJson());
      expect(restored.id, 'sync');
      expect(restored.label, '同步脚本');
      expect(restored.path, r'C:\Tools\sync.exe');
      expect(restored.args, ['--fast', '-v']);
    });

    test('脏 JSON 不炸：缺字段回空串，args 过滤非字符串', () {
      final restored = CommandWhitelistEntry.fromJson(const {
        'args': ['ok', 3, null, 'fine'],
      });
      expect(restored.id, '');
      expect(restored.label, '');
      expect(restored.path, '');
      expect(restored.args, ['ok', 'fine']);
    });

    test('args 不是列表时回空列表', () {
      expect(
        CommandWhitelistEntry.fromJson(const {'args': 'oops'}).args,
        isEmpty,
      );
    });
  });

  group('AppSettings.commandWhitelist', () {
    test('默认为空列表', () {
      expect(const AppSettings().commandWhitelist, isEmpty);
    });

    test('往返保留条目', () {
      const entries = [
        CommandWhitelistEntry(
          id: 'backup',
          label: '备份',
          path: r'C:\Tools\backup.exe',
          args: ['--now'],
        ),
      ];
      final restored = AppSettings.fromJson(
        const AppSettings(commandWhitelist: entries).toJson(),
      );
      expect(restored.commandWhitelist, hasLength(1));
      expect(restored.commandWhitelist.single.id, 'backup');
      expect(restored.commandWhitelist.single.args, ['--now']);
    });

    test('反序列化时丢掉不可用条目（坏数据不进白名单）', () {
      final restored = AppSettings.fromJson(const {
        'commandWhitelist': [
          {'id': 'good', 'label': '好', 'path': r'C:\good.exe', 'args': []},
          {'id': 'bad id', 'label': '坏', 'path': r'C:\bad.exe'},
          {'id': 'script', 'label': '脚本', 'path': r'C:\bad.bat'},
          {'id': 'nopath', 'label': '无路径', 'path': ''},
        ],
      });
      expect(restored.commandWhitelist.map((e) => e.id), ['good']);
    });

    test('缺键 / 类型不对时回空列表', () {
      expect(AppSettings.fromJson(const {}).commandWhitelist, isEmpty);
      expect(
        AppSettings.fromJson(const {'commandWhitelist': 'oops'})
            .commandWhitelist,
        isEmpty,
      );
    });

    test('copyWith 能替换列表', () {
      const entry = CommandWhitelistEntry(
        id: 'a',
        label: 'a',
        path: r'C:\a.exe',
      );
      final settings = const AppSettings().copyWith(
        commandWhitelist: const [entry],
      );
      expect(settings.commandWhitelist.single.id, 'a');
    });
  });
}
