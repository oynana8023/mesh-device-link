import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

PeerSession _testPeer(String id) => PeerSession(
      device: PeerDevice(
        deviceId: id,
        info: DeviceInfo(
          deviceId: id,
          displayName: '设备 $id',
          type: DeviceType.android,
          systemVersion: 'Android 14',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
      ),
      status: ConnectionStatus.connected,
    );

void main() {
  test('快照聚合各子域，设置脱敏且原生环境缺失时为空', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      platform: AppPlatformKind.desktop,
      settings: const AppSettings(
        relayToken: 'secret-token',
        relayBaseUrl: 'https://relay.example',
      ),
    );
    repo.upsertPeer(_testPeer('p1'));
    repo.submitPairingInvite(PairingRequest(
      requestId: 'pair-x',
      peerId: 'p2',
      displayName: '手机',
      deviceType: DeviceType.android,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      status: PairingStatus.pending,
      channelHint: 'lan',
    ));
    repo.addAlert(AlertEvent(
      timestamp: 1700000000000,
      deviceId: 'p1',
      key: 'cpu.usage',
      level: AlertLevel.critical,
      message: '占用偏高',
      value: 87.5,
    ));
    repo.addAudit(AuditEntry(
      timestamp: 1700000000000,
      actorDeviceId: 'local',
      targetDeviceId: 'p1',
      action: 'ringPhone',
      result: AuditResult.success,
      errorCode: null,
    ));
    repo.upsertTransfer(const FileTransferTask(
      taskId: 't1',
      name: 'demo.mp4',
      remotePath: '/sd/demo.mp4',
      direction: TransferDirection.upload,
      status: TransferStatus.failed,
      error: '连接中断',
    ));
    repo.addClipboard(const ClipboardEntry(
      timestamp: 1700000000000,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'hello',
    ));
    repo.addNotification(const DeviceNotification(
      timestamp: 1700000000000,
      deviceId: 'p1',
      appName: '消息',
      title: '新消息',
    ));
    repo.setQuickActions(const [
      QuickAction(id: 'q1', label: '锁屏', kind: QuickActionKind.shortcut),
    ]);

    final snapshot = await DiagnosticCollector(repo).collect();

    expect(snapshot.peers.length, 1);
    expect(snapshot.pendingPairings.length, 1);
    expect(snapshot.alerts.length, 1);
    expect(snapshot.audits.length, 1);
    expect(snapshot.transfers.length, 1);
    expect(snapshot.clipboard.length, 1);
    expect(snapshot.notifications.length, 1);
    expect(snapshot.quickActions.length, 1);
    expect(snapshot.nativeEnv, isNull);

    // 脱敏：中继密钥不进快照，仅保留是否配置。
    expect(snapshot.settings.containsKey('relayToken'), isFalse);
    expect(snapshot.settings['relayTokenConfigured'], isTrue);
    expect(snapshot.settings['relayBaseUrl'], 'https://relay.example');
    expect(snapshot.local['deviceId'], 'local');
  });

  test('快照回填 Windows 版本名与 CPU 厂商派生标签', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.setLocalHardware(HardwareInfo(
      kernelVersion: '22621',
      cpu: const CpuSpec(modelName: 'AMD Ryzen 5 5600X 6-Core Processor'),
    ));

    final snapshot = await DiagnosticCollector(repo).collect();
    expect(snapshot.local['osMarketingName'], 'Windows 11');
    expect(snapshot.local['cpuVendor'], 'AMD');
  });

  test('原生环境信息经桥接回填到快照', () async {
    const channelName = 'devicemesh/diagnostic-test';
    final messenger = TestDefaultBinaryMessenger(_NoopMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final env = <String, Object?>{
      'os': 'Windows 10',
      'model': 'Xeon',
      'probes': [
        {'key': 'cpu.temperature', 'status': 'ok', 'value': 43.2},
      ],
    };
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      expect(call.method, 'getDiagnosticEnv');
      return const StandardMethodCodec().encodeSuccessEnvelope(env);
    });

    final repo = MeshRepository(
      localDeviceId: 'local',
      platform: AppPlatformKind.desktop,
      platformBridge: channel,
    );

    final snapshot = await DiagnosticCollector(repo).collect();
    expect(snapshot.nativeEnv?['os'], 'Windows 10');
    expect(snapshot.nativeEnv?['model'], 'Xeon');
    final probes = snapshot.nativeEnv?['probes'];
    expect(probes, isA<List>());
    expect((probes as List).first['key'], 'cpu.temperature');
  });
}

class _NoopMessenger implements BinaryMessenger {
  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async => null;

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}
