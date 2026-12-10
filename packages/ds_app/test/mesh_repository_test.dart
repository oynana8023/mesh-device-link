import 'package:flutter_test/flutter_test.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';

PeerDevice _peer(String id) => PeerDevice(
      deviceId: id,
      info: DeviceInfo(
        deviceId: id,
        displayName: '设备 $id',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      ),
      online: true,
      permissions: PermissionSet.defaults(),
      channel: ChannelMode.lan,
    );

void main() {
  test('会话增删与权限授予/撤销', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.peers.length, 1);

    repo.grantPermission('p1', Permission.controlPhoneFlash);
    var session = repo.peers.first;
    expect(session.device.permissions.contains(Permission.controlPhoneFlash),
        true);

    repo.revokePermission('p1', Permission.controlPhoneFlash);
    session = repo.peers.first;
    expect(session.device.permissions.contains(Permission.controlPhoneFlash),
        false);

    repo.removePeer('p1');
    expect(repo.peers, isEmpty);
  });

  test('遥测推送与进程/蓝牙替换', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [TelemetryMetric(key: 'cpu.usage', value: 30, unit: '%')],
    ));
    expect(repo.metricsOf('p1').first.key, 'cpu.usage');

    repo.replaceProcesses('p1', const [
      ProcessEntry(name: '浏览器', pid: 1, cpuPercent: 2, memoryMb: 100),
    ]);
    expect(repo.processesOf('p1').single.name, '浏览器');

    repo.replaceBluetooth('p1', const [
      BluetoothDevice(
          name: '耳机',
          address: 'AA:BB',
          kind: BluetoothKind.headset,
          connected: true),
    ]);
    expect(repo.bluetoothOf('p1').single.name, '耳机');
  });

  test('局域网直连优先，中继结果不覆盖已有 LAN 对端', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    // 同一设备又经中继被发现，不应把直连条目降级为中继。
    final relayPeer = _peer('p1').copyWith(channel: ChannelMode.relay);
    repo.upsertPeer(
        PeerSession(device: relayPeer, status: ConnectionStatus.relay));

    expect(repo.peers.single.device.channel, ChannelMode.lan);
  });

  test('无通道下发命令记失败并写入审计', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final receipt =
        await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.failed);
    expect(repo.audits, isNotEmpty);
    expect(repo.audits.first.action, 'ringPhone');
    expect(repo.audits.first.result, AuditResult.failed);
  });

  test('遥测进入历史缓冲并形成趋势序列', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [TelemetryMetric(key: 'cpu.usage', value: 30, unit: '%')],
    ));
    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000010000,
      metrics: [TelemetryMetric(key: 'cpu.usage', value: 45, unit: '%')],
    ));

    final series = repo.seriesOf('p1', 'cpu.usage');
    expect(series.values, [30, 45]);
  });

  test('剪贴板 / 通知 / 媒体 / 概览 / 显示器 / 延迟入库', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.addClipboard(const ClipboardEntry(
      timestamp: 1700000000000,
      deviceId: 'p1',
      kind: ClipboardKind.text,
      text: 'hi',
    ));
    expect(repo.clipboard.single.text, 'hi');

    repo.addNotification(const DeviceNotification(
      timestamp: 1700000000000,
      deviceId: 'p1',
      appName: '消息',
      title: '提醒',
    ));
    expect(repo.notifications.single.title, '提醒');

    repo.replaceMedia('p1', const MediaState(playing: true, title: '夜曲'));
    expect(repo.mediaOf('p1')?.title, '夜曲');

    repo.replaceSummary('p1', const SystemSummary(uptimeMs: 3600000));
    expect(repo.summaryOf('p1')?.uptimeMs, 3600000);

    repo.replaceDisplays('p1', const [
      DisplayInfo(id: 'd1', name: '主屏', primary: true),
    ]);
    expect(repo.displaysOf('p1').single.name, '主屏');

    repo.setLatency('p1', 23);
    expect(repo.latencyOf('p1'), 23);
  });

  test('自定义快捷动作可追加与替换', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.addQuickAction(const QuickAction(
      id: 'a1',
      label: '复制',
      kind: QuickActionKind.shortcut,
      shortcut: ShortcutChord(ctrl: true, key: 'c'),
    ));
    expect(repo.quickActions.single.label, '复制');

    repo.setQuickActions(const [
      QuickAction(
          id: 'a2',
          label: '打开浏览器',
          kind: QuickActionKind.openUrl,
          target: 'https://example.com'),
    ]);
    expect(repo.quickActions.single.id, 'a2');
  });

  test('移除对端时清理其历史 / 媒体 / 显示器 / 延迟', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [TelemetryMetric(key: 'cpu.usage', value: 30)],
    ));
    repo.replaceMedia('p1', const MediaState(playing: true));
    repo.setLatency('p1', 18);

    repo.removePeer('p1');
    expect(repo.mediaOf('p1'), isNull);
    expect(repo.latencyOf('p1'), isNull);
    expect(repo.seriesOf('p1', 'cpu.usage').points, isEmpty);
  });

  test('移除对端时一并清理其剪贴板 / 通知 / 告警', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.addClipboard(const ClipboardEntry(
        timestamp: 1700000000000, deviceId: 'p1', text: 'clip'));
    repo.addNotification(const DeviceNotification(
        timestamp: 1700000000000, deviceId: 'p1', appName: '消息', title: '提醒'));
    repo.addAlert(const AlertEvent(
        timestamp: 1700000000000,
        deviceId: 'p1',
        key: 'cpu.usage',
        level: AlertLevel.warning,
        message: '占用偏高'));

    repo.removePeer('p1');
    expect(repo.clipboard, isEmpty);
    expect(repo.notifications, isEmpty);
    expect(repo.alerts, isEmpty);
  });

  test('未注入原生桥接时卸载返回 unsupported 失败', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    final receipt = await repo.uninstallSelf();
    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.unsupported);
  });

  test('本机采集器读数进入本机分区，空采集项不编造', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: const _FakeCollector(),
    );
    repo.startLocalPolling();
    await Future.delayed(const Duration(milliseconds: 30));

    expect(repo.metricsOf('local').single.key, 'battery.level');
    expect(repo.processesOf('local').single.name, '系统界面');
    expect(repo.bluetoothOf('local'), isEmpty);
    repo.dispose();
  });

  test('切换权限档位后按等级收回敏感项', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.applyPermissionLevel('p1', PermissionLevel.full);
    expect(
        repo.peers.first.device.permissions.contains(Permission.controlInput),
        true);

    repo.applyPermissionLevel('p1', PermissionLevel.basic);
    final perms = repo.peers.first.device.permissions;
    expect(perms.contains(Permission.viewTelemetry), true);
    expect(perms.contains(Permission.controlInput), false);
    expect(perms.contains(Permission.controlPeripheral), false);
    expect(perms.level, PermissionLevel.basic);
  });

  test('选中对端默认跟随首台，可手动切换，移除后清空', () {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.selectedPeerId, isNull);

    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.selectedPeerId, 'p1');
    expect(repo.selectedPeer?.device.deviceId, 'p1');

    // 追加第二台不应抢走当前选中。
    repo.upsertPeer(
        PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));
    expect(repo.selectedPeerId, 'p1');

    repo.selectPeer('p2');
    expect(repo.selectedPeerId, 'p2');
    expect(repo.selectedPeer?.device.deviceId, 'p2');

    repo.removePeer('p2');
    expect(repo.selectedPeerId, isNull);
    expect(repo.selectedPeer, isNull);
  });

  test('命令完成后清除在途状态并记录最近回执', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    expect(repo.hasInFlight('p1'), isFalse);
    final receipt =
        await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});

    expect(receipt.success, false);
    expect(repo.hasInFlight('p1'), isFalse);
    expect(repo.lastReceiptOf('p1')?.errorCode, CommandError.failed);
  });

  test('接受配对邀请后以 basic 权限纳入网格，拒绝则移除', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final invite = PairingRequest(
      requestId: 'req-1',
      peerId: 'peer-1',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: 1700000000000,
    );
    repo.submitPairingInvite(invite);
    expect(repo.pendingPairings.length, 1);

    repo.respondPairing('req-1', true);
    expect(repo.peers.single.device.deviceId, 'peer-1');
    // 新配对默认仅查看遥测，不臆造扩展权限。
    expect(repo.peers.single.device.permissions.values,
        {Permission.viewTelemetry});
    expect(repo.pendingPairings.single.status, PairingStatus.accepted);

    // 拒绝路径：新起一条邀请并拒绝。
    final invite2 = PairingRequest(
      requestId: 'req-2',
      peerId: 'peer-2',
      displayName: '另一台设备',
      deviceType: DeviceType.windows,
      createdAt: 1700000000000,
    );
    repo.submitPairingInvite(invite2);
    repo.respondPairing('req-2', false);
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
  });

  test('凭配对码发起邀请：非法码忽略，合法码记录审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final before = repo.audits.length;

    repo.inviteByPairingCode('12345');
    expect(repo.audits.length, before);

    repo.inviteByPairingCode('048213');
    expect(repo.audits.length, before + 1);
    expect(repo.audits.last.action, 'pair.invite');
  });

  test('收件箱遥测 / 进程 / 蓝牙消息解析入库', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.telemetry,
      'payload': const TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1700000000000,
        metrics: [TelemetryMetric(key: 'battery.level', value: 80, unit: '%')],
      ).toJson(),
    });
    expect(repo.metricsOf('p1').single.key, 'battery.level');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.processes,
      'payload': {
        'processes': [const ProcessEntry(name: '系统界面', pid: 1).toJson()],
      },
    });
    expect(repo.processesOf('p1').single.name, '系统界面');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.bluetooth,
      'payload': {
        'bluetooth': [
          const BluetoothDevice(
                  name: '耳机',
                  address: 'AA:BB',
                  kind: BluetoothKind.headset,
                  connected: true)
              .toJson(),
        ],
      },
    });
    expect(repo.bluetoothOf('p1').single.name, '耳机');
  });

  test('业务消息经收件箱分发入库：剪贴板/通知/媒体/显示器/摘要', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.applyPermissionLevel('p1', PermissionLevel.full);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.clipboard,
      'payload': const ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'p1',
        kind: ClipboardKind.text,
        text: 'hi',
      ).toJson(),
    });
    expect(repo.clipboard.single.text, 'hi');
    expect(repo.clipboard.single.deviceId, 'p1');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.notification,
      'payload': const DeviceNotification(
        timestamp: 1700000000000,
        deviceId: 'p1',
        appName: '消息',
        title: '提醒',
      ).toJson(),
    });
    expect(repo.notifications.single.title, '提醒');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.media,
      'payload': const MediaState(playing: true, title: '夜曲').toJson(),
    });
    expect(repo.mediaOf('p1')?.title, '夜曲');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {
        'displays': [
          const DisplayInfo(id: 'd1', name: '主屏', primary: true).toJson()
        ],
      },
    });
    expect(repo.displaysOf('p1').single.name, '主屏');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.summary,
      'payload': const SystemSummary(uptimeMs: 3600000).toJson(),
    });
    expect(repo.summaryOf('p1')?.uptimeMs, 3600000);
  });

  test('未授权时剪贴板 / 通知不入库并记 denied 审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.clipboard,
      'payload': const ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'p1',
        text: 'secret',
      ).toJson(),
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.notification,
      'payload': const DeviceNotification(
        timestamp: 1700000000000,
        deviceId: 'p1',
        appName: '消息',
        title: '提醒',
      ).toJson(),
    });

    expect(repo.clipboard, isEmpty);
    expect(repo.notifications, isEmpty);
    final denied = repo.audits.where((a) => a.result == AuditResult.denied);
    expect(denied.length, 2);
  });

  test('sendClipboard 经通道投递给对端并回写本机身份', () async {
    final calls = <(String, String, Map<String, dynamic>)>[];
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(
        deviceId: 'local',
        sender: (peerId, kind, payload) async => calls.add((
          peerId,
          kind,
          payload as Map<String, dynamic>,
        )),
      ),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.sendClipboard(
      'p1',
      const ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'stale',
        text: 'hi',
      ),
    );

    expect(calls, hasLength(1));
    expect(calls.first.$1, 'p1');
    expect(calls.first.$2, MeshMessageKind.clipboard);
    expect(calls.first.$3['deviceId'], 'local');
    expect(calls.first.$3['text'], 'hi');
  });

  test('被控端拒绝越权命令并记录审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': buildCommandPayload(DeviceCommand.ringPhone, {}, 'req-1'),
    });

    final denied = repo.audits.firstWhere((a) => a.action == 'ringPhone');
    expect(denied.result, AuditResult.denied);
  });

  test('授权范围内命令进入执行分支，不记权限拒绝', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.grantPermission('p1', Permission.controlPhoneLocator);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': buildCommandPayload(DeviceCommand.ringPhone, {}, 'req-2'),
    });

    // 审计在执行分支的 await 之后写入，等待微任务落库。
    await Future.delayed(const Duration(milliseconds: 20));

    final audit = repo.audits.firstWhere((a) => a.action == 'ringPhone');
    // 测试环境未注册原生桥：回执为 unsupported/failed，但不应记 denied。
    expect(audit.result, isNot(AuditResult.denied));
    expect(audit.errorCode, isNot(CommandError.denied));
  });

  test('定向邀请经通道投递，接受 / 拒绝响应回送邀请方', () async {
    final calls = <(String, String, Map<String, dynamic>)>[];
    final channel = RelayChannel(
      deviceId: 'local',
      sender: (peerId, kind, payload) async => calls.add((
        peerId,
        kind,
        payload as Map<String, dynamic>,
      )),
    );
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);

    await repo.sendPairingInvite('peer-1');
    expect(calls, hasLength(1));
    expect(calls.first.$2, MeshMessageKind.pairing);
    expect(calls.first.$1, 'peer-1');
    expect(calls.first.$3['status'], PairingStatus.pending.name);

    // 接受：本地纳入并回送 accepted 响应。
    final invite = PairingRequest(
      requestId: 'req-1',
      peerId: 'peer-1',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: 1700000000000,
    );
    repo.submitPairingInvite(invite);
    repo.respondPairing('req-1', true);
    expect(repo.peers.single.device.deviceId, 'peer-1');
    final accepted = calls.last.$3;
    expect(accepted['status'], PairingStatus.accepted.name);
    expect(accepted['peerId'], 'peer-1');

    // 拒绝：移除邀请并回送 declined 响应。
    final invite2 = PairingRequest(
      requestId: 'req-2',
      peerId: 'peer-2',
      displayName: '另一台设备',
      deviceType: DeviceType.windows,
      createdAt: 1700000000000,
    );
    repo.submitPairingInvite(invite2);
    repo.respondPairing('req-2', false);
    expect(calls.last.$3['status'], PairingStatus.declined.name);
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
  });

  test('收件箱配对响应：accepted 纳入网格，declined 清理邀请', () {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(
        deviceId: 'local',
        sender: (_, __, ___) async {},
      ),
    );

    repo.handleInboxMessage({
      'from': 'peer-1',
      'kind': MeshMessageKind.pairing,
      'payload': const PairingRequest(
        requestId: 'req-1',
        peerId: 'peer-1',
        displayName: '我的手机',
        deviceType: DeviceType.android,
        createdAt: 1700000000000,
        status: PairingStatus.accepted,
      ).toJson(),
    });
    expect(repo.peers.single.device.deviceId, 'peer-1');
    expect(repo.peers.single.device.permissions.values,
        {Permission.viewTelemetry});

    repo.handleInboxMessage({
      'from': 'peer-2',
      'kind': MeshMessageKind.pairing,
      'payload': const PairingRequest(
        requestId: 'req-2',
        peerId: 'peer-2',
        displayName: '另一台设备',
        deviceType: DeviceType.windows,
        createdAt: 1700000000000,
        status: PairingStatus.declined,
      ).toJson(),
    });
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
    expect(repo.pendingPairings, isEmpty);
  });
}

class _FakeCollector implements SensorCollector {
  const _FakeCollector();

  @override
  List<String> supportedKeys() => const ['battery.level'];

  @override
  Future<List<TelemetryMetric>> collect() async => const [
        TelemetryMetric(
            key: 'battery.level', value: 80, unit: '%', label: '电量'),
      ];

  @override
  Future<List<ProcessEntry>> collectProcesses() async => const [
        ProcessEntry(name: '系统界面', pid: 1, foreground: true),
      ];

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];
}
