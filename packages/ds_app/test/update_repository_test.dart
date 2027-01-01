import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

class _StubChannel extends ControlChannel {
  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async =>
      CommandReceipt.ok();

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {}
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

String _releasesBody({String tag = 'v9.9.9', String sha = 'ab'}) => jsonEncode(
      <Object?>[
        <String, Object?>{
          'tag_name': tag,
          'name': 'DeviceMesh $tag',
          'draft': false,
          'prerelease': false,
          'body': '说明',
          'assets': <Object?>[
            <String, Object?>{
              'name': 'device-mesh-windows-9.9.9-setup.exe',
              'size': 4,
              'browser_download_url': 'https://example.test/setup.exe',
              'digest': 'sha256:$sha',
            },
          ],
        },
      ],
    );

UpdateService _fakeService({String? body, Object? jsonError, String? sha}) {
  final payload = Uint8List.fromList(utf8.encode('mesh'));
  return UpdateService(
    releasesUri: Uri.parse('https://api.example.test/releases'),
    currentVersion: const AppVersion(0, 4, 1),
    platform: 'windows',
    fetchJson: (_) async {
      if (jsonError != null) throw jsonError;
      return body ?? _releasesBody(sha: sha ?? sha256Hex(payload));
    },
    fetchBytes: (url, {onProgress}) async => payload,
    launchInstaller: (_) async => true,
    stagingDirectory: () async => '/tmp/device-mesh-updates-test',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('checkForUpdate：发现新版本并落一条 update.check 审计', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      appVersion: '0.4.1',
      updateService: _fakeService(),
    );
    final result = await repo.checkForUpdate();
    expect(result.hasUpdate, isTrue);
    expect(result.candidate!.version.toString(), '9.9.9');
    final entry = repo.audits.lastWhere((a) => a.action == 'update.check');
    expect(entry.result, AuditResult.success);
    expect(entry.summary, contains('9.9.9'));
    repo.dispose();
  });

  test('checkForUpdate：网络失败也留审计，不抛异常', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      appVersion: '0.4.1',
      updateService: _fakeService(jsonError: const SocketException('offline')),
    );
    final result = await repo.checkForUpdate();
    expect(result.ok, isFalse);
    final entry = repo.audits.lastWhere((a) => a.action == 'update.check');
    expect(entry.result, AuditResult.failed);
    repo.dispose();
  });

  test('downloadUpdate：摘要对得上才算成功，并写明校验结论', () async {
    final payload = Uint8List.fromList(utf8.encode('mesh'));
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      appVersion: '0.4.1',
      updateService: _fakeService(sha: sha256Hex(payload)),
    );
    final check = await repo.checkForUpdate();
    final result = await repo.downloadUpdate(check.candidate!);
    expect(result.ok, isTrue);
    expect(result.checksumVerified, isTrue);
    final entry = repo.audits.lastWhere((a) => a.action == 'update.download');
    expect(entry.summary, contains('SHA-256'));
    repo.dispose();
  });

  test('downloadUpdate：摘要不符写 failed 审计', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      appVersion: '0.4.1',
      updateService: _fakeService(sha: 'ff' * 32),
    );
    final check = await repo.checkForUpdate();
    final result = await repo.downloadUpdate(check.candidate!);
    expect(result.ok, isFalse);
    expect(result.error, 'checksum-mismatch');
    final entry = repo.audits.lastWhere((a) => a.action == 'update.download');
    expect(entry.result, AuditResult.failed);
    repo.dispose();
  });

  test('installUpdate：经平台桥拉起安装器，失败如实留痕', () async {
    const channelName = 'devicemesh/installer';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final recorded = <Map<String, Object?>>[];
    var reply = true;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      recorded.add(<String, Object?>{
        'method': call.method,
        'args': (call.arguments as Map?)?.cast<String, Object?>() ?? {},
      });
      return const StandardMethodCodec().encodeSuccessEnvelope(reply);
    });

    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubChannel(),
      platformBridge: bridge,
      appVersion: '0.4.1',
      // 这里故意不注入假的 UpdateService：要验的正是「默认服务会把安装交给原生桥」。
    );

    expect(await repo.installUpdate('/tmp/setup.exe'), isTrue);
    expect(recorded.single['method'], 'launchInstaller');
    expect((recorded.single['args'] as Map)['path'], '/tmp/setup.exe');

    reply = false;
    expect(await repo.installUpdate('/tmp/setup.exe'), isFalse);
    // 审计列表是最新在前，取 firstWhere 才是刚才那一次。
    final entry = repo.audits.firstWhere((a) => a.action == 'update.install');
    expect(entry.result, AuditResult.failed);
    repo.dispose();
  });

  test('installUpdate：没有原生桥时返回 false，不假装成功', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(await repo.installUpdate('/tmp/setup.exe'), isFalse);
    repo.dispose();
  });

  test('版本号与仓库地址透出给 UI', () {
    final repo = MeshRepository(
        localDeviceId: 'local', channel: _StubChannel(), appVersion: '0.4.1');
    expect(repo.appVersion, '0.4.1');
    expect(repo.currentVersionText, '0.4.1');
    expect(MeshRepository.updateRepoSlug, 'oynana8023/mesh-device-link');
    repo.dispose();
  });
}
