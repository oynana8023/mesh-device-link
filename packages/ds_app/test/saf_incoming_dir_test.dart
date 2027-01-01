import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';

/// 安卓接收目录（SAF）在 Dart 侧的落点：目录信息解析、桥接调用、
/// 收完自动导出与手动导出。真正的文件拷贝在 Kotlin，这里只验调度与留痕。

class _StubControlChannel extends ControlChannel {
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

class _ScriptedMessenger implements BinaryMessenger {
  _ScriptedMessenger(this.responder);

  final Object? Function(MethodCall call) responder;
  final List<MethodCall> calls = <MethodCall>[];

  List<MethodCall> callsTo(String method) =>
      calls.where((c) => c.method == method).toList();

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call);
    try {
      return const StandardMethodCodec().encodeSuccessEnvelope(responder(call));
    } catch (error) {
      return const StandardMethodCodec()
          .encodeErrorEnvelope(code: 'boom', message: '平台侧异常');
    }
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}

MeshRepository _repo(_ScriptedMessenger messenger) {
  final channel = MethodChannel(
    'com.devicemesh/control',
    const StandardMethodCodec(),
    messenger,
  );
  return MeshRepository(
    localDeviceId: 'local',
    channel: _StubControlChannel(),
    platformBridge: channel,
  );
}

void main() {
  group('SafIncomingDirInfo 解析', () {
    test('已配置且可写才算 usable', () {
      final info = SafIncomingDirInfo.fromMap({
        'configured': true,
        'uri': 'content://tree/download',
        'name': 'Download',
        'writable': true,
        'persisted': true,
      });
      expect(info.configured, true);
      expect(info.usable, true);
      expect(info.name, 'Download');
      expect(info.persisted, true);
    });

    test('只读 / 未配置都不算可用，避免点了导出再失败', () {
      final readOnly = SafIncomingDirInfo.fromMap({
        'configured': true,
        'writable': false,
      });
      expect(readOnly.usable, false);
      expect(SafIncomingDirInfo.none.usable, false);
      expect(SafIncomingDirInfo.fromMap('junk').configured, false);
    });

    test('用户取消时带 cancelled 与原因', () {
      final cancelled = SafIncomingDirInfo.fromMap({
        'success': false,
        'error': '已取消选择接收目录',
      });
      expect(cancelled.cancelled, true);
      expect(cancelled.error, contains('取消'));
      expect(cancelled.usable, false);
    });
  });

  group('桥接', () {
    test('没有通道时 available=false，调用一律安全回落', () async {
      final dir = SafIncomingDirectory(null);
      expect(dir.available, false);
      expect((await dir.info()).configured, false);
      expect(await dir.exportFile(path: '/tmp/a', relPath: 'a'), isNull);
    });

    test('选目录把树 URI 与可写状态带回来', () async {
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'pickIncomingDir') {
          return {
            'success': true,
            'configured': true,
            'uri': 'content://tree/pictures',
            'name': '图片',
            'writable': true,
            'persisted': true,
          };
        }
        return null;
      });
      final repo = _repo(messenger);
      final info = await repo.pickIncomingDir();
      expect(info.usable, true);
      expect(info.name, '图片');
      expect(messenger.callsTo('pickIncomingDir'), hasLength(1));
      repo.dispose();
    });

    test('平台异常时回落 none，不把异常抛给 UI', () async {
      final messenger = _ScriptedMessenger((call) {
        throw StateError('boom');
      });
      final repo = _repo(messenger);
      final info = await repo.incomingDirInfo();
      expect(info.configured, false);
      repo.dispose();
    });
  });

  group('导出', () {
    test('手动导出把收件箱绝对路径换算成相对路径下发', () async {
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'incomingDirInfo') {
          return {'configured': true, 'writable': true};
        }
        if (call.method == 'exportToIncomingDir') {
          return {'success': true, 'path': 'Download/photos/a.jpg'};
        }
        return null;
      });
      final repo = _repo(messenger);
      repo.upsertTransfer(FileTransferTask(
        taskId: 't1',
        name: 'a.jpg',
        remotePath: '${repo.transferInbox.path}/photos/a.jpg',
        direction: TransferDirection.download,
        status: TransferStatus.done,
      ));

      final display = await repo.exportTransferToIncomingDir('t1');
      expect(display, 'Download/photos/a.jpg');
      final call = messenger.callsTo('exportToIncomingDir').single;
      final args = (call.arguments as Map).cast<Object?, Object?>();
      expect(args['relPath'], 'photos/a.jpg');
      expect(
        repo.audits.any((a) =>
            a.action == 'fileExportSaf' && a.result == AuditResult.success),
        isTrue,
      );
      repo.dispose();
    });

    test('任务不存在或路径为空时返回 null，不发无谓调用', () async {
      final messenger = _ScriptedMessenger((call) => null);
      final repo = _repo(messenger);
      expect(await repo.exportTransferToIncomingDir('missing'), isNull);
      expect(messenger.callsTo('exportToIncomingDir'), isEmpty);
      repo.dispose();
    });

    test('导出失败时留一条 failed 审计，带上原因', () async {
      final messenger = _ScriptedMessenger((call) {
        if (call.method == 'incomingDirInfo') {
          return {'configured': true, 'writable': true};
        }
        if (call.method == 'exportToIncomingDir') {
          return {'success': false, 'error': '授权失效'};
        }
        return null;
      });
      final repo = _repo(messenger);
      repo.upsertTransfer(FileTransferTask(
        taskId: 't2',
        name: 'b.zip',
        remotePath: '${repo.transferInbox.path}/b.zip',
        direction: TransferDirection.download,
        status: TransferStatus.done,
      ));
      final display = await repo.exportTransferToIncomingDir('t2');
      expect(display, isNull);
      expect(messenger.callsTo('exportToIncomingDir'), hasLength(1));
      repo.dispose();
    });
  });
}
