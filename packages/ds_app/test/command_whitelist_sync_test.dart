import 'dart:ui' as ui;

import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只记录调用、按 [reply] 回值的原生桥桩。
class _Bridge {
  _Bridge(this.channelName, {this.reply}) {
    _messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    channel =
        MethodChannel(channelName, const StandardMethodCodec(), _messenger);
    _messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      calls.add(MapEntry(call.method, call.arguments));
      final value = reply?.call(call.method, call.arguments);
      if (value == null) return null;
      return const StandardMethodCodec().encodeSuccessEnvelope(value);
    });
  }

  final String channelName;
  final Object? Function(String method, Object? args)? reply;
  late final TestDefaultBinaryMessenger _messenger;
  late final MethodChannel channel;
  final List<MapEntry<String, Object?>> calls = [];

  List<MapEntry<String, Object?>> get pushCalls =>
      calls.where((e) => e.key == 'setCommandWhitelist').toList();

  /// 最近一次下发给原生的 entries 列表。
  List<Map> get lastEntries {
    if (pushCalls.isEmpty) return const [];
    final args = pushCalls.last.value;
    if (args is! Map) return const [];
    final entries = args['entries'];
    if (entries is! List) return const [];
    return entries.whereType<Map>().toList();
  }
}

class _FakeMessenger implements BinaryMessenger {
  final Map<String, MessageHandler> _handlers = {};

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    ui.PlatformMessageResponseCallback? callback,
  ) async {
    callback?.call(data);
  }

  @override
  Future<ByteData?> send(String channel, ByteData? message) async {
    final handler = _handlers[channel];
    if (handler == null) return null;
    return handler(message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (handler == null) {
      _handlers.remove(channel);
    } else {
      _handlers[channel] = handler;
    }
  }
}

const _backup = CommandWhitelistEntry(
  id: 'backup',
  label: '备份',
  path: r'C:\Tools\backup.exe',
  args: ['--now'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('登记一条白名单会立刻下发到原生', () async {
    final bridge = _Bridge('devicemesh/whitelist-add', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    expect(repo.upsertCommandWhitelistEntry(_backup), isTrue);
    await Future<void>.delayed(Duration.zero);

    expect(repo.settings.commandWhitelist.single.id, 'backup');
    expect(bridge.lastEntries, hasLength(1));
    expect(bridge.lastEntries.single['id'], 'backup');
    expect(bridge.lastEntries.single['path'], r'C:\Tools\backup.exe');
    expect(bridge.lastEntries.single['args'], ['--now']);
  });

  test('不合法条目（脚本 / 空路径 / 坏 id）根本写不进去', () async {
    final bridge = _Bridge('devicemesh/whitelist-bad', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    expect(
      repo.upsertCommandWhitelistEntry(_backup.copyWith(path: r'C:\a.bat')),
      isFalse,
    );
    expect(
      repo.upsertCommandWhitelistEntry(_backup.copyWith(id: 'bad id')),
      isFalse,
    );
    expect(
        repo.upsertCommandWhitelistEntry(_backup.copyWith(path: '')), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(repo.settings.commandWhitelist, isEmpty);
    expect(bridge.pushCalls, isEmpty);
  });

  test('同 id 再登记是覆盖而不是追加', () async {
    final bridge = _Bridge('devicemesh/whitelist-cover', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.upsertCommandWhitelistEntry(_backup);
    repo.upsertCommandWhitelistEntry(
      _backup.copyWith(path: r'C:\Tools\backup2.exe'),
    );
    await Future<void>.delayed(Duration.zero);

    expect(repo.settings.commandWhitelist, hasLength(1));
    expect(
      repo.settings.commandWhitelist.single.path,
      r'C:\Tools\backup2.exe',
    );
    expect(bridge.lastEntries.single['path'], r'C:\Tools\backup2.exe');
  });

  test('删除条目会重新下发（空列表也要下发，否则原生还留着旧副本）', () async {
    final bridge =
        _Bridge('devicemesh/whitelist-remove', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    repo.upsertCommandWhitelistEntry(_backup);
    expect(repo.removeCommandWhitelistEntry('backup'), isTrue);
    await Future<void>.delayed(Duration.zero);

    expect(repo.settings.commandWhitelist, isEmpty);
    expect(bridge.pushCalls, hasLength(2));
    expect(bridge.lastEntries, isEmpty);
  });

  test('删不存在的 id 返回 false 且不重复下发', () async {
    final bridge = _Bridge('devicemesh/whitelist-miss', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
    );

    expect(repo.removeCommandWhitelistEntry('nope'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(bridge.pushCalls, isEmpty);
  });

  test('启动引导按落盘设置推一份，重启后白名单不丢', () async {
    final bridge = _Bridge('devicemesh/whitelist-boot', reply: (m, a) => true);
    final repo = MeshRepository(
      localDeviceId: 'local',
      platformBridge: bridge.channel,
      settings: const AppSettings(commandWhitelist: [_backup]),
    );

    repo.bootstrapCommandWhitelist();
    await Future<void>.delayed(Duration.zero);

    expect(bridge.pushCalls, hasLength(1));
    expect(bridge.lastEntries.single['id'], 'backup');
  });

  test('无原生桥（非 Windows / 测试环境）静默跳过，设置照样落库', () async {
    final repo = MeshRepository(localDeviceId: 'local');

    repo.bootstrapCommandWhitelist();
    expect(repo.upsertCommandWhitelistEntry(_backup), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(repo.settings.commandWhitelist.single.id, 'backup');
  });
}
