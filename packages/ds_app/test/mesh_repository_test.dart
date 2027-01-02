import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/services.dart';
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
  test('host:port 解析与端口越界拒绝', () {
    expect(MeshRepository.splitHostPort('192.168.1.20:37022'),
        ('192.168.1.20', 37022));
    expect(MeshRepository.splitHostPort('10.0.0.1:8080'), ('10.0.0.1', 8080));
    // 端口越界 / 非数字 / 缺冒号 / 空输入一律拒绝。
    expect(MeshRepository.splitHostPort('1.2.3.4:0'), isNull);
    expect(MeshRepository.splitHostPort('1.2.3.4:65536'), isNull);
    expect(MeshRepository.splitHostPort('1.2.3.4:-1'), isNull);
    expect(MeshRepository.splitHostPort('1.2.3.4:abc'), isNull);
    expect(MeshRepository.splitHostPort('no-port'), isNull);
    expect(MeshRepository.splitHostPort(null), isNull);
    expect(MeshRepository.splitHostPort(''), isNull);
    // 冒号位于首位 / 末尾、空 host、多余冒号均拒绝。
    expect(MeshRepository.splitHostPort(':37022'), isNull);
    expect(MeshRepository.splitHostPort('1.2.3.4:'), isNull);
    expect(MeshRepository.splitHostPort(':8080'), isNull);
    expect(MeshRepository.splitHostPort('1.2.3.4:8080:extra'), isNull);
  });

  test('本机身份 getter 默认回落字典 / unknown，注入值原样返回', () {
    final bare = MeshRepository(localDeviceId: 'local');
    expect(bare.localDisplayName, '本机');
    expect(bare.localType, DeviceType.unknown);
    expect(bare.localCapability, isNull);
    expect(bare.lanStatus, isNull);
    expect(bare.localNetworkPermissionNote, isNull);

    final branded = MeshRepository(
      localDeviceId: 'local',
      localDisplayName: '我的手机',
      localType: DeviceType.android,
      capability: const DeviceCapability(),
    );
    expect(branded.localDisplayName, '我的手机');
    expect(branded.localType, DeviceType.android);
    expect(branded.localCapability, isNotNull);
  });

  test('addAudit 追加记录并通过 audits 透出', () {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.audits, isEmpty);

    final entry = AuditEntry(
      timestamp: 1,
      actorDeviceId: 'local',
      targetDeviceId: 'p1',
      action: 'ping',
      result: AuditResult.success,
      channel: 'lan',
    );
    repo.addAudit(entry);

    expect(repo.audits, hasLength(1));
    expect(repo.audits.first.timestamp, 1);
    expect(repo.audits.first.action, 'ping');
  });

  test('qualityOfKey 无采样会话返回 null', () {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.qualityOfKey('nobody/speaker'), isNull);
  });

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

  test('displayNameOf 取会话设备显示名，未知设备返回 null', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    expect(repo.displayNameOf('p1'), '设备 p1');
    expect(repo.displayNameOf('unknown'), isNull);
  });

  test('updateSettings 把可被发现开关同步到局域网发现链路', () {
    final lan =
        LanDiscovery(deviceId: 'local', info: const {'displayName': '手机'});
    final repo = MeshRepository(localDeviceId: 'local', lan: lan);

    repo.updateSettings(const AppSettings(discoverable: false));
    expect(lan.announceEnabled, false);

    repo.updateSettings(const AppSettings(discoverable: true));
    expect(lan.announceEnabled, true);
  });

  test('手动切回本机后，对端心跳刷新不再抢占选中', () {
    final repo = MeshRepository(localDeviceId: 'local');
    // 首台对端出现时默认选中。
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.selectedPeerId, 'p1');

    // 手动切回本机。
    repo.selectPeer(null);
    expect(repo.selectedPeerId, isNull);

    // 后续对端心跳 / 状态刷新不再把选中抢回对端。
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.selectedPeerId, isNull);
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

  test('遥测标记：收到帧后置位，解绑对端后清除', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.hasTelemetrySeen('p1'), isFalse);

    repo.pushTelemetry(const TelemetryPacket(
      deviceId: 'p1',
      timestamp: 1700000000000,
      metrics: [TelemetryMetric(key: 'cpu.usage', value: 30, unit: '%')],
    ));
    expect(repo.hasTelemetrySeen('p1'), isTrue);

    repo.removePeer('p1');
    expect(repo.hasTelemetrySeen('p1'), isFalse);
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

  test('中继条目后被局域网直连覆盖，状态合法转移为已连接', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final relayPeer = _peer('p1').copyWith(channel: ChannelMode.relay);
    repo.upsertPeer(
        PeerSession(device: relayPeer, status: ConnectionStatus.relay));

    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    expect(repo.peers.single.status, ConnectionStatus.connected);
  });

  test('命令可用门控：通道/在线/权限/能力同时满足才放行', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    final cap =
        DeviceCapability(supportedCommands: [DeviceCommand.flashlightToggle]);
    repo.upsertPeer(PeerSession(
        device: _peer('p1'),
        capability: cap,
        status: ConnectionStatus.connected));
    // 无控制通道：即使在线也禁用。
    expect(
        repo.commandAvailable('p1', DeviceCommand.flashlightToggle), isFalse);

    final channel =
        RelayChannel(deviceId: 'local', sender: (_, __, ___) async {});
    repo.attachChannel(channel);

    // 通道在、在线，但默认权限集未授予闪光灯权限：禁用。
    expect(
        repo.commandAvailable('p1', DeviceCommand.flashlightToggle), isFalse);

    // 授予权限后：权限 AND 能力目录同时满足，放行。
    repo.grantPermission('p1', Permission.controlPhoneFlash);
    expect(repo.commandAvailable('p1', DeviceCommand.flashlightToggle), isTrue);

    // 能力目录未声明该命令：即使有权限也禁用。
    repo.upsertPeer(
        PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));
    expect(
        repo.commandAvailable('p2', DeviceCommand.flashlightToggle), isFalse);

    // 离线会话：禁用。
    repo.upsertPeer(PeerSession(
        device: _peer('p3'), status: ConnectionStatus.disconnected));
    expect(
        repo.commandAvailable('p3', DeviceCommand.flashlightToggle), isFalse);

    // 未知对端：禁用。
    expect(repo.commandAvailable('ghost', DeviceCommand.flashlightToggle),
        isFalse);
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

  test('入站消息缺 from 或缺 kind 静默返回，不建会话也不记审计', () async {
    final repo = MeshRepository(localDeviceId: 'local');

    await repo.handleInboxMessage({'kind': 'telemetry', 'payload': {}});
    await repo.handleInboxMessage({'from': 'p1', 'payload': {}});

    expect(repo.peers, isEmpty);
    expect(repo.audits, isEmpty);
  });

  test('未知 kind 记一条审计并兜底，payload 非 Map 不抛异常', () async {
    final repo = MeshRepository(localDeviceId: 'local');

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': 'bogus.signal',
      'payload': 'not-a-map',
    });

    expect(repo.audits, isNotEmpty);
    expect(repo.audits.last.action, 'signal:bogus.signal');
    expect(repo.audits.last.result, AuditResult.success);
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

  test('快捷动作空 ID 自动生成，可按 ID 删除', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final added = repo.addQuickAction(const QuickAction(
      id: '',
      label: '粘贴',
      kind: QuickActionKind.shortcut,
      shortcut: ShortcutChord(ctrl: true, key: 'v'),
    ));
    expect(added.id, isNotEmpty);
    expect(repo.quickActions.single.id, added.id);

    repo.removeQuickAction(added.id);
    expect(repo.quickActions, isEmpty);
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

  test('移除对端时清理其待确认配对邀请', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.submitPairingInvite(PairingRequest(
      requestId: 'inv-1',
      peerId: 'p1',
      displayName: '设备 p1',
      deviceType: DeviceType.android,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
    expect(repo.pendingPairings.length, 1);

    repo.removePeer('p1');
    expect(repo.pendingPairings, isEmpty);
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

  test('本机媒体状态采集后回填本机分区', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: const _MediaCollector(),
    );
    repo.startLocalPolling();
    await Future.delayed(const Duration(milliseconds: 30));

    expect(repo.mediaOf('local')?.title, '夜曲');
    expect(repo.mediaOf('local')?.playing, true);
    repo.dispose();
  });

  test('采集桥接挂起时超时回落并释放采集锁，不卡在建立中', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _HangingCollector(),
    );
    repo.startLocalPolling(
      interval: const Duration(milliseconds: 20),
      collectTimeout: const Duration(milliseconds: 100),
    );
    await Future.delayed(const Duration(milliseconds: 260));

    // 挂起被超时兜底截断后，走空态成功路径，链路不再停留在 connecting。
    expect(repo.linkStatus, MeshLinkStatus.online);
    repo.dispose();
  });

  test('采集器抛异常时记错误态并释放采集锁，不抛出未捕获错误', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _FailingCollector(),
    );
    repo.startLocalPolling(
      interval: const Duration(milliseconds: 20),
      collectTimeout: const Duration(milliseconds: 100),
    );
    await Future.delayed(const Duration(milliseconds: 120));

    // 单轮采集失败被 catch 记为错误态，携带错误摘要，不向上抛未捕获异常。
    expect(repo.linkStatus, MeshLinkStatus.error);
    expect(repo.linkError, isNotNull);
    repo.dispose();
  });

  test('指标未越阈值时不产生告警', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _ConfigCollector(const [
        TelemetryMetric(key: 'cpu.usage', value: 30, unit: '%'),
        TelemetryMetric(key: 'battery.level', value: 80, unit: '%'),
      ]),
    );
    repo.startLocalPolling();
    await Future.delayed(const Duration(milliseconds: 30));
    expect(repo.alerts, isEmpty);
    repo.dispose();
  });

  test('超阈值本机指标生成对应告警，缺键不告警', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _ConfigCollector(const [
        TelemetryMetric(key: 'cpu.usage', value: 95, unit: '%'),
        TelemetryMetric(key: 'battery.level', value: 10, unit: '%'),
      ]),
    );
    repo.startLocalPolling();
    await Future.delayed(const Duration(milliseconds: 30));

    final keys = repo.alerts.map((e) => e.key).toSet();
    expect(keys.contains('cpu.usage'), isTrue);
    expect(keys.contains('battery.level'), isTrue);
    expect(repo.alerts.every((e) => e.deviceId == 'local'), isTrue);
    repo.dispose();
  });

  test('越临界值时同一指标只保留最高级别告警', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _ConfigCollector(const [
        TelemetryMetric(key: 'battery.temperature', value: 50, unit: '°C'),
      ]),
    );
    repo.startLocalPolling();
    await Future.delayed(const Duration(milliseconds: 30));

    expect(repo.alerts.length, 1);
    expect(repo.alerts.single.level, AlertLevel.critical);
    repo.dispose();
  });

  test('冷却窗口内重复超阈不重复入库告警', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      localCollector: _ConfigCollector(const [
        TelemetryMetric(key: 'cpu.usage', value: 95, unit: '%'),
      ]),
    );
    repo.startLocalPolling(interval: const Duration(milliseconds: 20));
    // 多轮采集均落在冷却窗口内，同一指标只保留首条告警。
    await Future.delayed(const Duration(milliseconds: 70));

    final cpuAlerts = repo.alerts.where((e) => e.key == 'cpu.usage').toList();
    expect(cpuAlerts.length, 1);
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

  test('同一对端相同命令在途合并，不重复投递', () async {
    var sends = 0;
    final channel = RelayChannel(
      deviceId: 'local',
      commandTimeout: const Duration(milliseconds: 50),
      sender: (_, __, ___) async => sends++,
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final r1 = repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    final r2 = repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    final receipts = await Future.wait([r1, r2]);

    expect(sends, 1);
    expect(identical(receipts[0], receipts[1]), isTrue);
  });

  test('解绑时清理在途命令映射，不残留控制中状态与孤儿回执', () async {
    final channel = RelayChannel(
      deviceId: 'local',
      commandTimeout: const Duration(milliseconds: 200),
      sender: (_, __, ___) async {},
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final pending = repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    await Future.delayed(const Duration(milliseconds: 10));
    expect(repo.hasInFlight('p1'), isTrue);

    repo.removePeer('p1');
    expect(repo.hasInFlight('p1'), isFalse);
    expect(repo.lastReceiptOf('p1'), isNull);

    await pending; // 收尾等待超时回执，守卫不回写孤儿
    expect(repo.lastReceiptOf('p1'), isNull);
  });

  test('回执超时归为 timeout 分类并记录最近回执', () async {
    final channel = RelayChannel(
      deviceId: 'local',
      commandTimeout: const Duration(milliseconds: 50),
      sender: (_, __, ___) async {}, // 不回送 ack
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final receipt =
        await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});

    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.timeout);
    expect(repo.lastReceiptOf('p1')?.errorCode, CommandError.timeout);
  });

  test('通道投递抛异常归为 failed 并记录最近回执', () async {
    final channel = RelayChannel(
      deviceId: 'local',
      sender: (_, __, ___) async => throw StateError('socket down'),
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final receipt =
        await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});

    expect(receipt.success, false);
    expect(receipt.errorCode, CommandError.failed);
    expect(repo.lastReceiptOf('p1')?.errorCode, CommandError.failed);
  });

  test('对端不在会话或离线时不投递命令', () async {
    var sends = 0;
    final channel = RelayChannel(
      deviceId: 'local',
      sender: (_, __, ___) async => sends++,
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);

    // 未纳入任何会话
    final unknown =
        await repo.sendCommand('ghost', DeviceCommand.ringPhone, const {});
    expect(unknown.success, false);
    expect(sends, 0);

    // 纳入会话但处于离线状态
    repo.upsertPeer(PeerSession(
        device: _peer('p2'), status: ConnectionStatus.disconnected));
    final offline =
        await repo.sendCommand('p2', DeviceCommand.ringPhone, const {});
    expect(offline.success, false);
    expect(sends, 0);
  });

  test('出站命令审计渠道标签跟随会话 lan/relay，不写死 channel', () async {
    final channel = RelayChannel(
      deviceId: 'local',
      commandTimeout: const Duration(milliseconds: 20),
      sender: (_, __, ___) async {},
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(PeerSession(
        device: _peer('p1').copyWith(channel: ChannelMode.relay),
        status: ConnectionStatus.relay));
    repo.upsertPeer(
        PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));

    await repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    var audit = repo.audits.lastWhere((a) => a.targetDeviceId == 'p1');
    expect(audit.channel, 'relay');

    await repo.sendCommand('p2', DeviceCommand.ringPhone, const {});
    audit = repo.audits.lastWhere((a) => a.targetDeviceId == 'p2');
    expect(audit.channel, 'lan');
  });

  test('周期上报仅投递在线对端，离线会话不积压遥测/进程/能力', () async {
    final calls = <(String, String)>[];
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(
        deviceId: 'local',
        sender: (peerId, kind, _) async => calls.add((peerId, kind)),
      ),
      localCollector: const _FakeCollector(),
      capability: const DeviceCapability(),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.upsertPeer(PeerSession(
        device: _peer('p2'), status: ConnectionStatus.disconnected));

    repo.startLocalPolling(interval: const Duration(milliseconds: 20));
    await Future.delayed(const Duration(milliseconds: 60));

    expect(calls.where((c) => c.$1 == 'p2'), isEmpty);
    expect(calls.any((c) => c.$1 == 'p1'), isTrue);
    repo.dispose();
  });

  test('接受配对邀请后以 basic 权限纳入网格，拒绝则移除', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final now = DateTime.now().millisecondsSinceEpoch;
    final invite = PairingRequest(
      requestId: 'req-1',
      peerId: 'peer-1',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: now,
    );
    repo.submitPairingInvite(invite);
    expect(repo.pendingPairings.length, 1);

    repo.respondPairing('req-1', true);
    expect(repo.peers.single.device.deviceId, 'peer-1');
    // 新配对默认仅查看遥测，不臆造扩展权限。
    expect(repo.peers.single.device.permissions.values,
        {Permission.viewTelemetry});
    // 接受后邀请从待确认列表移除，不留可重复点击的残留卡片。
    expect(repo.pendingPairings, isEmpty);

    // 拒绝路径：新起一条邀请并拒绝。
    final invite2 = PairingRequest(
      requestId: 'req-2',
      peerId: 'peer-2',
      displayName: '另一台设备',
      deviceType: DeviceType.windows,
      createdAt: now,
    );
    repo.submitPairingInvite(invite2);
    repo.respondPairing('req-2', false);
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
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

  test('列表型入站消息混入脏元素时跳过坏条目，合法条目正常入库', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.processes,
      'payload': {
        'processes': [
          'not-a-map',
          123,
          const ProcessEntry(name: '系统界面', pid: 1).toJson(),
        ],
      },
    });
    expect(repo.processesOf('p1').single.name, '系统界面');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.bluetooth,
      'payload': {
        'bluetooth': [
          {'name': '脏条目'},
          const BluetoothDevice(
                  name: '耳机',
                  address: 'AA:BB',
                  kind: BluetoothKind.headset,
                  connected: true)
              .toJson(),
        ],
      },
    });
    expect(repo.bluetoothOf('p1').where((d) => d.name == '耳机').length, 1);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {
        'displays': [
          'x',
          const DisplayInfo(id: 'd1', name: '主屏', primary: true).toJson(),
        ],
      },
    });
    expect(repo.displaysOf('p1').single.name, '主屏');
  });

  test('遥测补丁只合并单键，其余读数保持不动', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.telemetry,
      'payload': const TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1700000000000,
        metrics: [
          TelemetryMetric(key: 'audio.volume', value: 20, unit: '%'),
          TelemetryMetric(key: 'cpu.usage', value: 5, unit: '%'),
        ],
      ).toJson(),
    });
    // 补丁只带音量一条：其它读数不能被抹掉（整表 telemetry 是替换语义）。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.telemetryPatch,
      'payload': const {
        'metrics': [
          {'key': 'audio.volume', 'value': 66.0, 'unit': '%'},
        ],
      },
    });
    expect(repo.metricValueOf('p1', 'audio.volume'), 66);
    expect(repo.metricValueOf('p1', 'cpu.usage'), 5);
  });

  test('本机音量变化按补丁推给在线对端，且先更新本机读数', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.telemetry,
      'payload': const TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1700000000000,
        metrics: [TelemetryMetric(key: 'cpu.usage', value: 5, unit: '%')],
      ).toJson(),
    });
    control.sent.clear();

    await repo.pushLocalMetricPatch('audio.volume', 42, unit: '%');
    expect(repo.metricValueOf('local', 'audio.volume'), 42);
    final patch = control.sent
        .singleWhere((e) => e['kind'] == MeshMessageKind.telemetryPatch);
    final payload = patch['payload'] as Map<String, dynamic>;
    final metrics = payload['metrics'] as List;
    expect(metrics.single['key'], 'audio.volume');
    expect(metrics.single['value'], 42);
  });

  test('未授权时遥测 / 进程 / 蓝牙不入库并记 denied 审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    // 基础档默认含 viewTelemetry，这里撤销以复现未授权。
    repo.revokePermission('p1', Permission.viewTelemetry);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.telemetry,
      'payload': const TelemetryPacket(
        deviceId: 'p1',
        timestamp: 1700000000000,
        metrics: [TelemetryMetric(key: 'cpu', value: 10)],
      ).toJson(),
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.processes,
      'payload': {
        'processes': [const ProcessEntry(name: 'app', pid: 1).toJson()],
      },
    });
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

    expect(repo.metricsOf('p1'), isEmpty);
    expect(repo.processesOf('p1'), isEmpty);
    expect(repo.bluetoothOf('p1'), isEmpty);
    final denied = repo.audits.where((a) => a.result == AuditResult.denied);
    expect(denied.length, 3);
  });

  test('进程 / 蓝牙 / 显示器入站 payload 非 List 时不替换既有清单', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.processes,
      'payload': {
        'processes': [const ProcessEntry(name: 'app', pid: 1).toJson()],
      },
    });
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
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {
        'displays': [
          const DisplayInfo(id: 'd1', name: '主屏', primary: true).toJson(),
        ],
      },
    });

    // 脏 payload：字段非 List，handler 直接回落，不清空 / 不替换既有清单。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.processes,
      'payload': {'processes': 'not-a-list'},
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.bluetooth,
      'payload': {'bluetooth': 42},
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {'displays': 'not-a-list'},
    });

    expect(repo.processesOf('p1').single.name, 'app');
    expect(repo.bluetoothOf('p1').single.name, '耳机');
    expect(repo.displaysOf('p1').single.name, '主屏');
  });

  test('未授权时媒体 / 显示器 / 摘要不入库并记 denied 审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.revokePermission('p1', Permission.viewTelemetry);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.media,
      'payload': const MediaState(playing: true, title: '夜曲').toJson(),
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {
        'displays': [
          const DisplayInfo(id: 'd1', name: '主屏', primary: true).toJson(),
        ],
      },
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.summary,
      'payload': const SystemSummary(uptimeMs: 3600000).toJson(),
    });

    expect(repo.mediaOf('p1'), isNull);
    expect(repo.displaysOf('p1'), isEmpty);
    expect(repo.summaryOf('p1'), isNull);
    final denied = repo.audits.where((a) => a.result == AuditResult.denied);
    expect(denied.length, 3);
  });

  test('显示器入站非 List 不替换既有清单；空 Map 媒体 / 摘要回落默认态', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {
        'displays': [
          const DisplayInfo(id: 'd1', name: '主屏', primary: true).toJson(),
        ],
      },
    });
    // 非 List 脏 payload：不清空既有显示器清单。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.displays,
      'payload': {'displays': 'not-a-list'},
    });
    expect(repo.displaysOf('p1').single.name, '主屏');

    // 空 Map 回落默认态：不崩溃、不抛异常。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.media,
      'payload': const <String, dynamic>{},
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.summary,
      'payload': const <String, dynamic>{},
    });
    expect(repo.mediaOf('p1')?.playing, isFalse);
    expect(repo.summaryOf('p1')?.uptimeMs, 0);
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

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileList,
      'payload': const DirListing(
        path: '/',
        entries: [
          FileEntry(name: '文档', path: '/文档', isDir: true),
        ],
      ).toJson(),
    });
    expect(repo.dirOf('p1')?.entries.single.name, '文档');

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileTransfer,
      'payload': const FileTransferTask(
        taskId: 't1',
        name: 'a.mp4',
        remotePath: '/a.mp4',
        direction: TransferDirection.download,
        status: TransferStatus.transferring,
        transferredBytes: 100,
        totalBytes: 400,
      ).toJson(),
    });
    expect(repo.transfers.single.taskId, 't1');
    expect(repo.transfers.single.progress, closeTo(0.25, 1e-9));
  });

  test('未授权时文件目录 / 传输任务不入库并记 denied 审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileList,
      'payload': const DirListing(
        path: '/',
        entries: [FileEntry(name: '文档', path: '/文档', isDir: true)],
      ).toJson(),
    });
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileTransfer,
      'payload': const FileTransferTask(
        taskId: 't1',
        name: 'a.mp4',
        remotePath: '/a.mp4',
        direction: TransferDirection.download,
      ).toJson(),
    });

    expect(repo.dirOf('p1'), isNull);
    expect(repo.transfers, isEmpty);
    final denied = repo.audits.where((a) => a.result == AuditResult.denied);
    expect(denied.length, 2);
  });

  test('授权后文件目录 / 传输入库；空任务 ID 丢弃；同 ID 增量替换', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.grantPermission('p1', Permission.fileRead);
    repo.grantPermission('p1', Permission.fileCopy);

    // 空任务 ID 属脏数据，丢弃不入队。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileTransfer,
      'payload': const FileTransferTask(
        taskId: '',
        name: '脏.mp4',
        remotePath: '/脏.mp4',
        direction: TransferDirection.download,
      ).toJson(),
    });
    expect(repo.transfers, isEmpty);

    // 首条任务入库。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileTransfer,
      'payload': const FileTransferTask(
        taskId: 't1',
        name: 'a.mp4',
        remotePath: '/a.mp4',
        direction: TransferDirection.download,
        status: TransferStatus.queued,
        transferredBytes: 0,
        totalBytes: 400,
      ).toJson(),
    });
    expect(repo.transfers.single.taskId, 't1');

    // 同 ID 第二次上报增量替换进度，不产生重复条目。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileTransfer,
      'payload': const FileTransferTask(
        taskId: 't1',
        name: 'a.mp4',
        remotePath: '/a.mp4',
        direction: TransferDirection.download,
        status: TransferStatus.transferring,
        transferredBytes: 100,
        totalBytes: 400,
      ).toJson(),
    });
    expect(repo.transfers.length, 1);
    expect(repo.transfers.single.status, TransferStatus.transferring);
    expect(repo.transfers.single.progress, closeTo(0.25, 1e-9));

    // 目录清单回填到对应对端。
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.fileList,
      'payload': const DirListing(
        path: '/',
        entries: [FileEntry(name: '文档', path: '/文档', isDir: true)],
      ).toJson(),
    });
    expect(repo.dirOf('p1')?.entries.single.name, '文档');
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
      settings: const AppSettings(clipboardSync: true),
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

  group('外发业务消息投递', () {
    MeshRepository buildRepo(
      AppSettings settings,
      List<(String, String, Map<String, dynamic>)> calls,
    ) {
      return MeshRepository(
        localDeviceId: 'local',
        settings: settings,
        channel: RelayChannel(
          deviceId: 'local',
          sender: (peerId, kind, payload) async =>
              calls.add((peerId, kind, payload as Map<String, dynamic>)),
        ),
      );
    }

    test('通知流转：开关开启时投递并回写本机身份', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(notifySync: true), calls);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.sendNotification(
        'p1',
        const DeviceNotification(
          timestamp: 1700000000000,
          deviceId: 'stale',
          appName: '消息',
          title: '提醒',
        ),
      );

      expect(calls, hasLength(1));
      expect(calls.first.$1, 'p1');
      expect(calls.first.$2, MeshMessageKind.notification);
      expect(calls.first.$3['deviceId'], 'local');
      expect(calls.first.$3['title'], '提醒');
    });

    test('通知流转：开关关闭时不投递', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(notifySync: false), calls);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.sendNotification(
        'p1',
        const DeviceNotification(
          timestamp: 1700000000000,
          deviceId: 'x',
          appName: '消息',
          title: '提醒',
        ),
      );
      expect(calls, isEmpty);
    });

    test('媒体状态经通道投递', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(), calls);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.sendMedia(
        'p1',
        const MediaState(playing: true, title: '夜曲'),
      );

      expect(calls, hasLength(1));
      expect(calls.first.$2, MeshMessageKind.media);
      expect(calls.first.$3['title'], '夜曲');
    });

    test('显示器清单经通道投递', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(), calls);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.sendDisplays(
        'p1',
        [const DisplayInfo(id: 'd1', name: '主屏', primary: true)],
      );

      expect(calls, hasLength(1));
      expect(calls.first.$2, MeshMessageKind.displays);
      final displays = calls.first.$3['displays'] as List<dynamic>;
      expect(displays.single['name'], '主屏');
    });

    test('整机概览经通道投递', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(), calls);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      await repo.sendSummary('p1', const SystemSummary(uptimeMs: 3600000));

      expect(calls, hasLength(1));
      expect(calls.first.$2, MeshMessageKind.summary);
      expect(calls.first.$3['uptimeMs'], 3600000);
    });

    test('发送异常记审计且不向上抛未捕获错误', () async {
      final repo = MeshRepository(
        localDeviceId: 'local',
        settings: const AppSettings(),
        channel: RelayChannel(
          deviceId: 'local',
          sender: (peerId, kind, payload) async => throw StateError('boom'),
        ),
      );
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      // 发送失败不应成为未捕获 Future 错误向外抛出。
      await repo.sendSummary('p1', const SystemSummary(uptimeMs: 1));

      final audit = repo.audits.lastWhere((a) => a.action == 'summary.push');
      expect(audit.result, AuditResult.failed);
      expect(audit.errorCode, 'send-failed');
    });

    test('配对回执投递异常记审计，不抛未捕获错误', () async {
      final channel = RelayChannel(
        deviceId: 'local',
        sender: (_, __, ___) async => throw StateError('boom'),
      );
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      final now = DateTime.now().millisecondsSinceEpoch;
      repo.submitPairingInvite(PairingRequest(
        requestId: 'req-1',
        peerId: 'peer-1',
        displayName: '我的手机',
        deviceType: DeviceType.android,
        createdAt: now,
      ));

      repo.respondPairing('req-1', true);
      await Future.delayed(const Duration(milliseconds: 20));

      final audit = repo.audits.lastWhere((a) => a.action == 'pair.reply');
      expect(audit.result, AuditResult.failed);
      expect(audit.errorCode, 'send-failed');
    });

    test('命令回执 ack 投递异常记审计，不抛未捕获错误', () async {
      final channel = RelayChannel(
        deviceId: 'local',
        sender: (_, __, ___) async => throw StateError('boom'),
      );
      final repo = MeshRepository(localDeviceId: 'local', channel: channel);
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      repo.handleInboxMessage({
        'from': 'p1',
        'kind': MeshMessageKind.command,
        'payload': buildCommandPayload(DeviceCommand.ringPhone, {}, 'req-1'),
      });
      await Future.delayed(const Duration(milliseconds: 20));

      final audit = repo.audits.firstWhere((a) => a.action == 'cmd.ack');
      expect(audit.result, AuditResult.failed);
      expect(audit.errorCode, 'send-failed');
    });

    test('周期遥测某对端投递失败不中断其余对端上报', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final channel = RelayChannel(
        deviceId: 'local',
        sender: (peerId, kind, payload) async {
          if (peerId == 'p1') throw StateError('boom');
          calls.add((peerId, kind, payload as Map<String, dynamic>));
        },
      );
      final repo = MeshRepository(
        localDeviceId: 'local',
        channel: channel,
        localCollector: const _FakeCollector(),
        capability: const DeviceCapability(),
      );
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
      repo.upsertPeer(
          PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));

      repo.startLocalPolling(interval: const Duration(milliseconds: 20));
      await Future.delayed(const Duration(milliseconds: 60));

      final p2Kinds = calls.where((c) => c.$1 == 'p2').map((c) => c.$2).toSet();
      expect(p2Kinds.contains(MeshMessageKind.telemetry), isTrue);
      expect(p2Kinds.contains(MeshMessageKind.capability), isTrue);
      repo.dispose();
    });

    test('无会话时外发消息一律不投递', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = buildRepo(const AppSettings(notifySync: true), calls);
      // 不纳入任何会话
      await repo.sendNotification(
        'ghost',
        const DeviceNotification(
            timestamp: 1700000000000, deviceId: 'x', appName: 'a', title: 't'),
      );
      await repo.sendMedia('ghost', const MediaState(playing: true));
      await repo.sendDisplays('ghost', const []);
      await repo.sendSummary('ghost', const SystemSummary(uptimeMs: 1));

      expect(calls, isEmpty);
    });

    test('遥测共享关闭时不上报读数，能力声明仍照常发送', () async {
      final calls = <(String, String, Map<String, dynamic>)>[];
      final repo = MeshRepository(
        localDeviceId: 'local',
        settings: const AppSettings(telemetryShare: false),
        channel: RelayChannel(
          deviceId: 'local',
          sender: (peerId, kind, payload) async =>
              calls.add((peerId, kind, payload as Map<String, dynamic>)),
        ),
        localCollector: const _FakeCollector(),
        capability: const DeviceCapability(),
      );
      repo.upsertPeer(
          PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

      repo.startLocalPolling(interval: const Duration(milliseconds: 20));
      await Future.delayed(const Duration(milliseconds: 60));

      final kinds = calls.map((c) => c.$2).toSet();
      expect(kinds.contains(MeshMessageKind.telemetry), isFalse);
      expect(kinds.contains(MeshMessageKind.processes), isFalse);
      expect(kinds.contains(MeshMessageKind.bluetooth), isFalse);
      // 能力声明不受遥测共享开关影响，便于对端展示可用入口。
      expect(kinds.contains(MeshMessageKind.capability), isTrue);
      repo.dispose();
    });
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
    final now = DateTime.now().millisecondsSinceEpoch;
    final invite = PairingRequest(
      requestId: 'req-1',
      peerId: 'peer-1',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: now,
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
      createdAt: now,
    );
    repo.submitPairingInvite(invite2);
    repo.respondPairing('req-2', false);
    expect(calls.last.$3['status'], PairingStatus.declined.name);
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
  });

  test('入站邀请以鉴权 from 校正身份，不可信的 payload.peerId 不入库', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'req-1',
        peerId: 'spoof-id',
        displayName: '伪装设备',
        deviceType: DeviceType.android,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ).toJson(),
    });
    expect(repo.pendingPairings.single.peerId, 'p1');
  });

  test('配对回执身份不符（from 与 peerId 不一致）时忽略，不纳入陌生设备', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.submitPairingInvite(PairingRequest(
      requestId: 'req-1',
      peerId: 'p1',
      displayName: '设备 p1',
      deviceType: DeviceType.android,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
    // 伪造回执：from=p2，却声称接受对端 p1。
    repo.handleInboxMessage({
      'from': 'p2',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'req-1',
        peerId: 'p1',
        displayName: '设备 p1',
        deviceType: DeviceType.android,
        status: PairingStatus.accepted,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ).toJson(),
    });
    expect(repo.peers, isEmpty);
  });

  test('配对回执 declined 身份不符时忽略，本机邀请状态保持等待', () async {
    final channel =
        RelayChannel(deviceId: 'local', sender: (_, __, ___) async {});
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    await repo.sendPairingInvite('p2');
    // 伪造拒绝：from=p2，却声称拒绝对端 spoof。
    repo.handleInboxMessage({
      'from': 'p2',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'pair-y',
        peerId: 'spoof',
        displayName: '伪装设备',
        deviceType: DeviceType.android,
        status: PairingStatus.declined,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ).toJson(),
    });
    expect(repo.outgoingStatusOf('p2'), PairingStatus.pending);
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('spoof')));
  });

  test('邀请投递异常时返回失败，不登记等待态并记审计', () async {
    final channel = RelayChannel(
      deviceId: 'local',
      sender: (_, __, ___) async => throw Exception('boom'),
    );
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);

    final ok = await repo.sendPairingInvite('peer-1');
    expect(ok, false);
    expect(repo.outgoingPairings, isEmpty);
    final audit = repo.audits.last;
    expect(audit.action, 'pair.invite');
    expect(audit.result, AuditResult.failed);
    expect(audit.errorCode, 'send-failed');
  });

  test('入站待确认邀请经收件箱进入待配对列表', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    await repo.handleInboxMessage({
      'from': 'peer-1',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'inv-1',
        peerId: 'peer-1',
        displayName: '我的手机',
        deviceType: DeviceType.android,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        status: PairingStatus.pending,
      ).toJson(),
    });
    expect(repo.pendingPairings.single.requestId, 'inv-1');
  });

  test('本机发出邀请回显等待确认/已接受/已拒绝，解绑后清理', () async {
    final channel =
        RelayChannel(deviceId: 'local', sender: (_, __, ___) async {});
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);

    await repo.sendPairingInvite('p1');
    expect(repo.outgoingStatusOf('p1'), PairingStatus.pending);
    expect(repo.outgoingStatusOf('p2'), isNull);

    // 对端接受：纳入网格并回显已接受。
    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'pair-x',
        peerId: 'p1',
        displayName: 'p1',
        deviceType: DeviceType.android,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        status: PairingStatus.accepted,
      ).toJson(),
    });
    expect(repo.outgoingStatusOf('p1'), PairingStatus.accepted);
    expect(repo.peers.map((p) => p.device.deviceId), contains('p1'));

    // 另一台拒绝：回显已拒绝。
    await repo.sendPairingInvite('p2');
    await repo.handleInboxMessage({
      'from': 'p2',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'pair-y',
        peerId: 'p2',
        displayName: 'p2',
        deviceType: DeviceType.windows,
        createdAt: DateTime.now().millisecondsSinceEpoch,
        status: PairingStatus.declined,
      ).toJson(),
    });
    expect(repo.outgoingStatusOf('p2'), PairingStatus.declined);

    // 解绑后发出记录一并清理。
    repo.removePeer('p1');
    expect(repo.outgoingStatusOf('p1'), isNull);
  });

  test('无控制通道时邀请返回 false 并记失败审计，不假投递', () async {
    final repo = MeshRepository(localDeviceId: 'local');
    expect(repo.hasControlChannel, false);

    final delivered = await repo.sendPairingInvite('peer-x');

    expect(delivered, isFalse);
    final audit = repo.audits.lastWhere((a) => a.action == 'pair.invite');
    expect(audit.result, AuditResult.failed);
    expect(audit.errorCode, 'no-channel');
    expect(repo.pendingPairings, isEmpty);
  });

  test('配对锁定后邀请被拒并记 pair-locked 审计', () async {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(deviceId: 'local', sender: (_, __, ___) async {}),
    );
    for (var i = 0; i < repo.pairingGuard.maxAttempts; i++) {
      repo.pairingGuard.recordFailure();
    }
    expect(repo.pairingAllowed, false);

    final delivered = await repo.sendPairingInvite('peer-lock');

    expect(delivered, isFalse);
    final audit = repo.audits.lastWhere((a) => a.action == 'pair.invite');
    expect(audit.result, AuditResult.failed);
    expect(audit.errorCode, 'pair-locked');
  });

  test('配对成功清空失败计数，允许后续再次尝试', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.pairingGuard.recordFailure();
    repo.pairingGuard.recordFailure();
    expect(repo.pairingGuard.failures, 2);
    repo.pairingGuard.recordSuccess();
    expect(repo.pairingGuard.failures, 0);
    expect(repo.pairingAllowed, true);
  });

  test('连接诊断：未见过 / 离线 / 在线有通道三态结论正确', () {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(deviceId: 'local', sender: (_, __, ___) async {}),
    );

    // 未见过的设备
    final ghost = repo.diagnosticsFor('ghost');
    expect(ghost.peerSeen, false);
    expect(ghost.isHealthy, false);
    expect(ghost.issues.any((i) => i.code == 'peer-not-seen'), true);

    // 在线且有控制通道
    repo.upsertPeer(PeerSession(
        device: _peer('online-1'), status: ConnectionStatus.connected));
    final online = repo.diagnosticsFor('online-1');
    expect(online.peerOnline, true);
    expect(online.hasControlChannel, true);
    expect(online.isHealthy, true);
    expect(online.issues.any((i) => i.code == 'healthy'), true);

    // 离线
    repo.upsertPeer(PeerSession(
        device: _peer('off-1').copyWith(online: false),
        status: ConnectionStatus.disconnected));
    final off = repo.diagnosticsFor('off-1');
    expect(off.peerOnline, false);
    expect(off.issues.any((i) => i.code == 'peer-offline'), true);
  });

  test('连接诊断：能力未到达 / 目录空 / 基础权限分别给出可读闸点', () {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(deviceId: 'local', sender: (_, __, ___) async {}),
    );

    // 在线有通道，但能力声明尚未到达，且为基础权限。
    repo.upsertPeer(PeerSession(
        device: _peer('cap-missing'), status: ConnectionStatus.connected));
    final missing = repo.diagnosticsFor('cap-missing');
    expect(missing.issues.any((i) => i.code == 'capability-missing'), true);
    expect(missing.issues.any((i) => i.code == 'permission-basic'), true);

    // 能力声明已到达但目录为空（Windows 现状）。
    repo.upsertPeer(PeerSession(
        device: _peer('catalog-empty'),
        capability: const DeviceCapability(),
        status: ConnectionStatus.connected));
    final empty = repo.diagnosticsFor('catalog-empty');
    expect(empty.issues.any((i) => i.code == 'peer-catalog-empty'), true);

    // 升到二级控制后，基础权限闸点消失。
    repo.applyPermissionLevel('catalog-empty', PermissionLevel.standard);
    final upgraded = repo.diagnosticsFor('catalog-empty');
    expect(upgraded.issues.any((i) => i.code == 'permission-basic'), false);
  });

  test('发现链路转发出口：本机地址与发送错误透传，未启动为空', () {
    final lan =
        LanDiscovery(deviceId: 'local', info: const {'displayName': '手机'});
    final repo = MeshRepository(localDeviceId: 'local', lan: lan);
    expect(repo.localLanAddresses, isEmpty);
    expect(repo.lanBroadcastError, isNull);
    expect(repo.lanMulticastError, isNull);
  });

  test('直连建链守卫：中继优先、字典序较小方主动连出、非法地址跳过', () {
    // 已接中继：出站走中继，不另挂直连通道。
    final relayRepo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(deviceId: 'local', sender: (_, __, ___) async {}),
    );
    relayRepo.maybeConnectDirect(
        _peer('peer-x').copyWith(address: '10.0.0.5:37022'));
    expect(relayRepo.hasControlChannel, isTrue);

    // 无中继：本机 ID 字典序较大，只监听等入站，不主动连出。
    final passive = MeshRepository(localDeviceId: 'b');
    passive.maybeConnectDirect(_peer('a').copyWith(address: '10.0.0.5:37022'));
    expect(passive.hasControlChannel, isFalse);

    // 地址缺失 / 非法时跳过，不建链、不抛异常。
    final repo = MeshRepository(localDeviceId: 'a');
    repo.maybeConnectDirect(_peer('b'));
    repo.maybeConnectDirect(_peer('b').copyWith(address: 'bad-address'));
    expect(repo.hasControlChannel, isFalse);

    // 本机 ID 较小且地址合法：主动连出并接入通道（连接失败由退避重连兜底）。
    final active = MeshRepository(localDeviceId: 'a');
    active.maybeConnectDirect(_peer('b').copyWith(address: '127.0.0.1:37022'));
    expect(active.hasControlChannel, isTrue);
    active.dispose();
    relayRepo.dispose();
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

  test('中继首连失败后进入周期重试，恢复后自愈在线', () async {
    final relay = _ScriptedRelay(failRegisterFirst: true);
    final repo = MeshRepository(localDeviceId: 'local', relay: relay);

    await repo.startRelayDiscovery(interval: const Duration(milliseconds: 20));
    // 首连注册失败：不抛断，状态置离线，且周期循环已建立。
    expect(repo.linkStatus, MeshLinkStatus.offline);
    expect(relay.registerCalls, 1);

    await Future.delayed(const Duration(milliseconds: 120));
    // 后续轮次补注册成功，链路自愈为在线。
    expect(relay.registerCalls, greaterThanOrEqualTo(2));
    expect(repo.linkStatus, MeshLinkStatus.online);
    repo.dispose();
  });

  test('链路状态翻转时通知监听者，界面无需切页即可刷新', () async {
    final relay = _ScriptedRelay(failRegisterFirst: true);
    final repo = MeshRepository(localDeviceId: 'local', relay: relay);
    var notifications = 0;
    repo.addListener(() => notifications++);

    await repo.startRelayDiscovery(interval: const Duration(milliseconds: 20));
    expect(repo.linkStatus, MeshLinkStatus.offline);
    final afterOffline = notifications;
    expect(afterOffline, greaterThan(0), reason: '离线翻转应触发监听通知');

    await Future.delayed(const Duration(milliseconds: 120));
    expect(repo.linkStatus, MeshLinkStatus.online);
    expect(notifications, greaterThan(afterOffline), reason: '恢复在线应再次触发监听通知');
    repo.dispose();
  });

  test('接受配对后从待确认列表移除，并记录审计', () {
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(
        deviceId: 'local',
        sender: (_, __, ___) async {},
      ),
    );
    repo.submitPairingInvite(PairingRequest(
      requestId: 'req-x',
      peerId: 'peer-x',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    ));
    expect(repo.pendingPairings, hasLength(1));

    repo.respondPairing('req-x', true);
    expect(repo.pendingPairings, isEmpty);
    expect(repo.peers.any((p) => p.device.deviceId == 'peer-x'), isTrue);
    expect(repo.audits.any((a) => a.action == 'pair.accept'), isTrue);
  });

  test('超时未响应的配对邀请自动清理', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final old = DateTime.now().millisecondsSinceEpoch -
        const Duration(seconds: 90).inMilliseconds;
    repo.submitPairingInvite(PairingRequest(
      requestId: 'req-old',
      peerId: 'peer-old',
      displayName: '旧设备',
      deviceType: DeviceType.android,
      createdAt: old,
    ));
    expect(repo.pendingPairings, isEmpty);
  });

  test('释放后写入不再触发通知，不向已释放的监听者回调', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.dispose();
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(repo.peers, isNotEmpty);
  });

  test('直连链路装配：入站帧回灌收件箱，缺 from 时按 peerId 回填', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final link = P2pTcpLink.server(port: 0);
    repo.attachDirectLink(link, peerId: 'p1');
    expect(repo.hasControlChannel, true);

    const payload = {
      'deviceId': 'p1',
      'timestamp': 1700000000000,
      'metrics': [
        {'key': 'cpu.usage', 'value': 30, 'unit': '%'},
      ],
    };

    // 带 from 的帧入库。
    link.onFrame?.call({'from': 'p1', 'kind': 'telemetry', 'payload': payload});
    expect(repo.metricsOf('p1').single.key, 'cpu.usage');

    // 缺 from 的帧按装配时的 peerId 回填身份后照常入库（指标整体替换）。
    const secondPayload = {
      'deviceId': 'p1',
      'timestamp': 1700000001000,
      'metrics': [
        {'key': 'memory.used', 'value': 4, 'unit': 'GB'},
      ],
    };
    link.onFrame?.call({'kind': 'telemetry', 'payload': secondPayload});
    expect(repo.metricsOf('p1').single.key, 'memory.used');

    repo.dispose();
    expect(repo.hasControlChannel, false);
  });

  test('服务端首帧到达后挂出站通道；已有中继通道不被覆盖', () async {
    // 无既有通道：未连入前不挂出站通道；首个入站帧到达后挂载直连出站。
    final repo = MeshRepository(localDeviceId: 'local');
    final server = P2pTcpLink.server(port: 0);
    await repo.startDirectServer(link: server);
    expect(repo.hasControlChannel, isFalse);

    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    const payload = {
      'deviceId': 'p1',
      'timestamp': 1700000000000,
      'metrics': [
        {'key': 'cpu.usage', 'value': 30, 'unit': '%'},
      ],
    };
    server.onFrame
        ?.call({'from': 'p1', 'kind': 'telemetry', 'payload': payload});
    expect(repo.hasControlChannel, isTrue);
    expect(repo.metricsOf('p1').single.key, 'cpu.usage');
    repo.dispose();

    // 已有中继通道：服务端入站帧不覆盖中继出站。
    final relayRepo = MeshRepository(
      localDeviceId: 'local',
      channel: RelayChannel(deviceId: 'local', sender: (_, __, ___) async {}),
    );
    final relayServer = P2pTcpLink.server(port: 0);
    await relayRepo.startDirectServer(link: relayServer);
    relayServer.onFrame
        ?.call({'from': 'p1', 'kind': 'telemetry', 'payload': payload});
    expect(relayRepo.hasControlChannel, isTrue);
    relayRepo.dispose();
  });

  test('手动直连：非法地址返回 false 且不建链；合法格式发起直连并记审计', () {
    final repo = MeshRepository(localDeviceId: 'local');
    // 空 / 缺端口 / 非法端口均不建链。
    expect(repo.connectToHost(''), false);
    expect(repo.connectToHost('192.168.1.20'), false);
    expect(repo.connectToHost('192.168.1.20:abc'), false);
    expect(repo.hasControlChannel, false);

    // 合法格式：发起直连（真实建链成败由网络决定，此处仅校验入口与审计）。
    expect(repo.connectToHost('192.0.2.1:37022'), true);
    expect(repo.hasControlChannel, true);
    expect(repo.audits.last.action, 'direct.manual');
    repo.dispose();
  });

  test('dispose 后手动直连入口返回 false，不建链', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.dispose();
    expect(repo.connectToHost('192.0.2.1:37022'), false);
    expect(repo.hasControlChannel, false);
  });

  test('未知信令审计渠道标签与会话通道一致，无前缀硬编码 relay', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(PeerSession(
        device: _peer('p1').copyWith(channel: ChannelMode.relay),
        status: ConnectionStatus.relay));
    repo.handleInboxMessage(
        {'from': 'p1', 'kind': 'weird.signal', 'payload': const {}});
    var audit = repo.audits.lastWhere((a) => a.targetDeviceId == 'p1');
    expect(audit.channel, 'relay');
    expect(audit.requestId, startsWith('relay-'));

    repo.upsertPeer(
        PeerSession(device: _peer('p2'), status: ConnectionStatus.connected));
    repo.handleInboxMessage(
        {'from': 'p2', 'kind': 'weird.signal', 'payload': const {}});
    audit = repo.audits.lastWhere((a) => a.targetDeviceId == 'p2');
    expect(audit.channel, 'lan');
    expect(audit.requestId, startsWith('lan-'));

    // 无会话对端回落 unknown。
    repo.handleInboxMessage(
        {'from': 'ghost', 'kind': 'weird.signal', 'payload': const {}});
    audit = repo.audits.lastWhere((a) => a.targetDeviceId == 'ghost');
    expect(audit.channel, 'unknown');
    expect(audit.requestId, startsWith('unknown-'));
  });

  test('入站配对回包：accepted 纳入网格，declined 清理待确认', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final now = DateTime.now().millisecondsSinceEpoch;

    repo.submitPairingInvite(PairingRequest(
      requestId: 'req-1',
      peerId: 'peer-1',
      displayName: '我的手机',
      deviceType: DeviceType.android,
      createdAt: now,
    ));
    repo.handleInboxMessage({
      'from': 'peer-1',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'req-1',
        peerId: 'peer-1',
        displayName: '我的手机',
        deviceType: DeviceType.android,
        createdAt: now,
        status: PairingStatus.accepted,
      ).toJson(),
    });
    expect(repo.peers.any((p) => p.device.deviceId == 'peer-1'), isTrue);
    expect(repo.pendingPairings, isEmpty);

    repo.submitPairingInvite(PairingRequest(
      requestId: 'req-2',
      peerId: 'peer-2',
      displayName: '另一台',
      deviceType: DeviceType.windows,
      createdAt: now,
    ));
    repo.handleInboxMessage({
      'from': 'peer-2',
      'kind': MeshMessageKind.pairing,
      'payload': PairingRequest(
        requestId: 'req-2',
        peerId: 'peer-2',
        displayName: '另一台',
        deviceType: DeviceType.windows,
        createdAt: now,
        status: PairingStatus.declined,
      ).toJson(),
    });
    expect(repo.peers.map((p) => p.device.deviceId), isNot(contains('peer-2')));
    expect(repo.pendingPairings, isEmpty);
  });

  test('入站 capability 消息更新会话能力，不覆盖在线状态', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.capability,
      'payload': const DeviceCapability(
        supportedMetrics: ['cpu.usage'],
        features: ['clipboard'],
      ).toJson(),
    });

    final session = repo.peers.first;
    expect(session.capability?.features, contains('clipboard'));
    expect(session.capability?.supportedMetrics, contains('cpu.usage'));
    expect(session.status, ConnectionStatus.connected);
  });

  test('入站首帧为未知对端时惰性补建会话并置在线', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.handleInboxMessage({
      'from': 'stranger',
      'kind': MeshMessageKind.capability,
      'payload': const DeviceCapability().toJson(),
    });

    expect(repo.peers.map((p) => p.device.deviceId), contains('stranger'));
    expect(repo.peers.single.online, isTrue);
  });

  test('对端首帧到达后立即回发本机能力声明', () async {
    final sent = <Map<String, dynamic>>[];
    final channel = RelayChannel(
      deviceId: 'local',
      sender: (peerId, kind, payload) async =>
          sent.add({'peer': peerId, 'kind': kind, 'payload': payload}),
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: channel,
      capability: const DeviceCapability(features: ['clipboard']),
    );

    repo.handleInboxMessage({
      'from': 'peer-x',
      'kind': MeshMessageKind.capability,
      'payload': const DeviceCapability().toJson(),
    });
    await Future.delayed(const Duration(milliseconds: 10));

    final capOut =
        sent.where((e) => e['kind'] == MeshMessageKind.capability).toList();
    expect(capOut, hasLength(1));
    expect(capOut.single['peer'], 'peer-x');
    expect((capOut.single['payload'] as Map<String, dynamic>)['features'],
        contains('clipboard'));
  });

  test('入站回执唤醒在途命令并写入最近回执', () async {
    String? capturedRequestId;
    final channel = RelayChannel(
      deviceId: 'local',
      commandTimeout: const Duration(seconds: 5),
      sender: (peerId, kind, payload) async {
        final map = payload as Map<String, dynamic>;
        capturedRequestId = map['requestId'] as String?;
      },
    );
    final repo = MeshRepository(localDeviceId: 'local');
    repo.attachChannel(channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final future = repo.sendCommand('p1', DeviceCommand.ringPhone, const {});
    await Future.delayed(const Duration(milliseconds: 20));
    expect(capturedRequestId, isNotNull);

    repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.ack,
      'payload': {
        'requestId': capturedRequestId,
        'receipt': {'success': true, 'errorCode': null, 'message': '已响铃'},
      },
    });

    final receipt = await future;
    expect(receipt.success, isTrue);
    expect(repo.lastReceiptOf('p1')?.success, isTrue);
    channel.dispose();
  });

  test('外设串流：回执成功后置 active 会话', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final receipt = await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );

    expect(receipt.success, true);
    final session = repo.peripheralSession;
    expect(session?.state, PeripheralStreamState.active);
    expect(session?.role, PeripheralRole.speaker);
    expect(session?.direction, PeripheralStreamDirection.source);
  });

  test('外设串流：回执失败落 error 态', () async {
    final channel = _StubControlChannel(
        () => CommandReceipt.failed(CommandError.unsupported, '不支持'));
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final receipt = await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );

    expect(receipt.success, false);
    expect(repo.peripheralSession?.state, PeripheralStreamState.error);
  });

  test('外设串流：停止后会话清空', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    expect(repo.peripheralSession, isNotNull);

    await repo.stopPeripheral();
    expect(repo.peripheralSession, isNull);
  });

  test('外设会话快照：并发多角色纳入快照，停止对应角色后从快照移除', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    expect(repo.peripheralSessions.length, 1);

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    expect(repo.peripheralSessions.length, 2);
    expect(
      repo.peripheralSessions.map((s) => s.role).toSet(),
      {PeripheralRole.microphone, PeripheralRole.speaker},
    );

    await repo.stopPeripheral(peerId: 'p1', role: PeripheralRole.microphone);
    expect(repo.peripheralSessions.length, 1);
    expect(repo.peripheralSessions.first.role, PeripheralRole.speaker);

    repo.dispose();
  });

  test('媒体通道：服务端多角色复用同一监听套接字，不重复绑定端口', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    var binds = 0;
    final repo = MeshRepository(
      localDeviceId: 'b',
      channel: channel,
      mediaServerBinder: (port) async {
        binds++;
        return ServerSocket.bind(InternetAddress.loopbackIPv4, 0, shared: true);
      },
    );
    repo.upsertPeer(PeerSession(
      device: _peer('a').copyWith(address: '127.0.0.1:37022'),
      status: ConnectionStatus.connected,
    ));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'a',
    );
    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'a',
    );

    // `_ensureMediaChannel` 经 unawaited 异步建链，等待其完成后再断言挂载结果。
    await Future.delayed(const Duration(milliseconds: 120));

    // 两条会话复用同一监听套接字，媒体端口只 bind 一次，避免同端口重复 bind 冲突。
    expect(binds, 1);
    expect(repo.streamChannelOf('a', PeripheralRole.microphone), isNotNull);
    expect(repo.streamChannelOf('a', PeripheralRole.speaker), isNotNull);
    repo.dispose();
  });

  test('媒体通道：并发建链复用同一监听套接字，binder 只 bind 一次', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    var binds = 0;
    final repo = MeshRepository(
      localDeviceId: 'b',
      channel: channel,
      mediaServerBinder: (port) async {
        binds++;
        // 留出事件循环间隙：并发第二条进入时第一条尚未回填，验证 Future 缓存不重复 bind。
        await Future.delayed(const Duration(milliseconds: 20));
        return ServerSocket.bind(InternetAddress.loopbackIPv4, 0, shared: true);
      },
    );
    repo.upsertPeer(PeerSession(
      device: _peer('a').copyWith(address: '127.0.0.1:37022'),
      status: ConnectionStatus.connected,
    ));

    await Future.wait([
      repo.startPeripheral(
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        peerId: 'a',
      ),
      repo.startPeripheral(
        role: PeripheralRole.speaker,
        direction: PeripheralStreamDirection.sink,
        peerId: 'a',
      ),
    ]);

    // 媒体建链为 unawaited，等待其完成后再断言 binder 次数与通道挂载。
    await Future.delayed(const Duration(milliseconds: 150));
    expect(binds, 1);
    expect(repo.streamChannelOf('a', PeripheralRole.microphone), isNotNull);
    expect(repo.streamChannelOf('a', PeripheralRole.speaker), isNotNull);
    repo.dispose();
  });

  test('外设码流通道：挂载后可取回，重复挂载关闭旧通道，停止会话释放', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );

    final first = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, first);
    expect(repo.streamChannelOf('p1', PeripheralRole.microphone), same(first));

    final second = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, second);
    expect(first.closed, true);
    expect(repo.streamChannelOf('p1', PeripheralRole.microphone), same(second));

    await repo.stopPeripheral(peerId: 'p1', role: PeripheralRole.microphone);
    expect(second.closed, true);
    expect(repo.streamChannelOf('p1', PeripheralRole.microphone), isNull);
  });

  test('dispose 释放全部 sink 桥接订阅并关闭通道，无残留持有', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    expect(repo.streamChannelOf('p1', PeripheralRole.speaker), same(speaker));
    expect(repo.debugSinkBridgeSubsCount, 1);

    repo.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(repo.debugSinkBridgeSubsCount, 0);
    expect(speaker.closed, true);
  });

  test('视频 sink 会话停止时调用 stopVideoRender，双端已实现为对称收尾', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final messenger = _RecordingMessenger();
    final bridge = MethodChannel(
        'com.devicemesh/control', const StandardMethodCodec(), messenger);
    final repo = MeshRepository(
        localDeviceId: 'local', channel: control, platformBridge: bridge);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    await repo.stopPeripheral();

    expect(repo.peripheralSession, isNull);
    expect(messenger.calls, contains('stopVideoRender'));
    repo.dispose();
  });

  test('链路离线断线进入重连，恢复后回到在线并归零计数', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    expect(repo.peripheralSession?.state, PeripheralStreamState.active);

    // 离线：在线会话进入重连，累计一次。
    repo.upsertPeer(PeerSession(
        device: _peer('p1').copyWith(online: false),
        status: ConnectionStatus.disconnected));
    expect(repo.peripheralSession?.state, PeripheralStreamState.reconnecting);
    expect(repo.peripheralSession?.reconnectAttempts, 1);

    // 恢复：要先真发 peripheralStart 成功才回到在线（不再只改状态骗人），
    // 所以这里等一次事件循环，让重发与回执跑完。
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await Future<void>.delayed(Duration.zero);
    expect(repo.peripheralSession?.state, PeripheralStreamState.active);
    expect(repo.peripheralSession?.reconnectAttempts, 0);
    // 停机翻转让状态机会回 disconnected，再上线先经 connecting 中转——
    // 下面这条断言锁住「掉线后心跳回来必须能恢复」，不能永远停离线。
    repo.dispose();
  });

  test('重连翻转后丢弃采样窗口，上一段会话字节/帧不串入新会话', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    speaker.emit(Uint8List.fromList([1, 2, 3]));
    await Future<void>.delayed(Duration.zero);
    expect(repo.qualityOf('p1', PeripheralRole.speaker), isNotNull);

    // 离线翻转：采样窗口随重连一并丢弃。
    repo.upsertPeer(PeerSession(
        device: _peer('p1').copyWith(online: false),
        status: ConnectionStatus.disconnected));
    expect(repo.qualityOf('p1', PeripheralRole.speaker), isNull);

    // 恢复在线：旧采样不残留，新会话从零开始采样。
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    await Future<void>.delayed(Duration.zero);
    expect(repo.qualityOf('p1', PeripheralRole.speaker), isNull);
    repo.dispose();
  });

  test('弱网下音频重排等待自适应加档（缺口超时 → 等更久）', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    // 小窗口便于在测试里几次事件就能结算。
    repo.audioGateTunerFactory = () => AudioGateTuner(window: 2, stepMs: 60);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);
    await Future<void>.delayed(Duration.zero);

    // 首帧建立闸门，期望序号从这里开始。
    speaker.emit(Uint8List.fromList([1]), seq: 0);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(repo.audioGateWaitMsOf('p1', PeripheralRole.speaker), 240);

    // 故意制造缺口：每次隔 300ms 才来一帧，且序号跳一格 → 缺口必然超时被放弃。
    for (var seq = 2; seq <= 8; seq += 2) {
      speaker.emit(Uint8List.fromList([seq]), seq: seq);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    // 两次结算都命中「超时率高」→ 加一档。
    expect(
      repo.audioGateWaitMsOf('p1', PeripheralRole.speaker)! > 240,
      isTrue,
    );
    repo.dispose();
  });

  test('ADPCM 协商下上行压缩、下行解回 PCM16（规格同步改回 pcm16）', () {
    final repo = MeshRepository(localDeviceId: 'local');
    final pcm = Uint8List(960 * 2);
    final view = ByteData.sublistView(pcm);
    for (var i = 0; i < 960; i++) {
      view.setInt16(i * 2, (i * 37) % 2000 - 1000, Endian.little);
    }

    const adpcmSpec = AudioStreamSpec(encoding: AudioEncoding.imaAdpcm);
    final encoded = repo.encodeAudioPayload(adpcmSpec, pcm);
    // 4:1 左右：960 样本 = 1920 字节 PCM → 483 字节。
    expect(encoded.length, AdpcmFrameCodec.headerBytes + 480);
    expect(encoded.length, lessThan(pcm.length ~/ 3));

    final (decoded, nativeSpec) = repo.decodeSinkAudio(
      adpcmSpec,
      adpcmSpec.toJson(),
      encoded,
    );
    // 解回 PCM16：字节数与原始一致（帧内自包含，不跨帧累积误差）。
    expect(decoded.length, pcm.length);
    expect(nativeSpec?['encoding'], AudioEncoding.pcm16.name,
        reason: '交给原生的规格必须写回 pcm16，否则原生会把 PCM 当 ADPCM 解释');

    // PCM16 协商下两端都原样透传，不额外压 / 解。
    const rawSpec = AudioStreamSpec();
    expect(identical(repo.encodeAudioPayload(rawSpec, pcm), pcm), isTrue);
    final (samePayload, sameSpec) =
        repo.decodeSinkAudio(rawSpec, rawSpec.toJson(), pcm);
    expect(identical(samePayload, pcm), isTrue);
    expect(sameSpec?['encoding'], AudioEncoding.pcm16.name);

    // 空帧不崩，也不生成空 ADPCM 帧。
    expect(repo.encodeAudioPayload(adpcmSpec, Uint8List(0)), isEmpty);
    repo.dispose();
  });

  test('sink 收到对端视频后按链路状况下发画质指令', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    // 置信窗口压到 1：一次坏采样即可触发，测试不必等三秒。
    repo.videoQualityGovernorFactory =
        () => VideoQualityGovernor(confirmations: 1);
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      capability: const DeviceCapability(
        supportedCommands: [DeviceCommand.videoQualitySet],
      ),
      status: ConnectionStatus.connected,
    ));

    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final screen = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, screen);
    await Future<void>.delayed(Duration.zero);

    // 隔 400ms 才来一帧、序号还跳格：实测帧率极低 + 缺帧 → 调节器判定「坏」。
    for (var seq = 0; seq < 4; seq++) {
      screen.emit(Uint8List.fromList([seq, 1, 2]), seq: seq * 2);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }

    final tune = control.sent.where((e) => e['command'] == 'videoQualitySet');

    expect(tune, isNotEmpty, reason: '弱链路应下发画质指令');
    expect(tune.first['quality'],
        VideoQualityGovernor(confirmations: 1).plan.jpegQuality - 10);
    expect(tune.first['maxFps'], 8);
    // 本地记的档位与最后一条下发一致（持续坏链路会连续降档，这里如实对齐）。
    final plan = repo.videoQualityOf('p1', PeripheralRole.extendedScreen);
    expect(plan.jpegQuality, tune.last['quality']);
    expect(plan.maxFps, tune.last['maxFps']);
    repo.dispose();
  });

  test('对端未声明画质命令时不下发（省掉必然 unsupported 的往返）', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.videoQualityGovernorFactory =
        () => VideoQualityGovernor(confirmations: 1);
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      capability: const DeviceCapability(supportedCommands: [
        DeviceCommand.volumeSet,
      ]),
      status: ConnectionStatus.connected,
    ));
    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final screen = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, screen);
    await Future<void>.delayed(Duration.zero);

    for (var seq = 0; seq < 3; seq++) {
      screen.emit(Uint8List.fromList([seq, 1, 2]), seq: seq);
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    expect(
        control.sent.where((e) => e['command'] == 'videoQualitySet'), isEmpty);
    repo.dispose();
  });

  test('原生采集帧只送本机采集方（source）会话，sink 会话不参与上行', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    final mic = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, mic);

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    repo.handleNativeAudioFrame(Uint8List.fromList([1, 2, 3]));

    expect(mic.sentCount, 1);
    expect(speaker.sentCount, 0);
  });

  test('sink 会话入站帧经桥接推送原生回放，source 会话不挂回放', () async {
    const channelName = 'devicemesh/bridge-test';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final calls = <Map<String, Object?>>[];
    final methods = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      methods.add(call.method);
      calls.add(
          (call.arguments as Map<Object?, Object?>).cast<String, Object?>());
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    // sink 会话（手机外放扬声器）：入站帧推原生回放。
    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    // source 会话（本机采集）：拉起原生采集循环，不参与回放桥接。
    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    final mic = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, mic);

    final frame = Uint8List.fromList([9, 8, 7]);
    speaker.emit(frame);
    mic.emit(frame);
    await Future<void>.delayed(Duration.zero);

    // 回放只对 sink 扬声器触发一次；source 采集走独立启动方法。
    expect(methods.where((m) => m == 'playAudioFrame'), hasLength(1));
    final playIdx = methods.indexOf('playAudioFrame');
    expect(calls[playIdx]['payload'], equals(frame));
    expect(methods, contains('startMicCapture'));
    final micIdx = methods.indexOf('startMicCapture');
    expect(calls[micIdx]['source'], 'mic');
  });

  test('speaker 作为 source 拉起系统声 loopback 采集，不走麦克风端点', () async {
    const channelName = 'devicemesh/bridge-loopback';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final methods = <String>[];
    final calls = <Map<String, Object?>>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      methods.add(call.method);
      calls.add(
          (call.arguments as Map<Object?, Object?>).cast<String, Object?>());
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );

    expect(methods, contains('startSystemAudioCapture'));
    expect(methods, isNot(contains('startMicCapture')));
    final sysIdx = methods.indexOf('startSystemAudioCapture');
    expect(calls[sysIdx]['source'], isNull);
    repo.dispose();
  });

  test('原生采集启动回执报失败时，会话落 error 态并释放轨道', () async {
    // Android 系统声采集需要用户授权屏幕录制：拒绝授权 / 版本过低 / 轨道初始化
    // 失败时原生回 {success:false, message}。仓库必须把该回执灌回会话错误态，
    // 而不是让 UI 继续显示“正在推流”。
    const channelName = 'devicemesh/bridge-source-fail';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final methods = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      methods.add(call.method);
      if (call.method == 'startSystemAudioCapture') {
        return const StandardMethodCodec().encodeSuccessEnvelope(
          <String, Object?>{
            'success': false,
            'message': '已拒绝屏幕录制授权，无法采集系统声',
          },
        );
      }
      return const StandardMethodCodec().encodeSuccessEnvelope(true);
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    // 回执异步回灌，让微任务跑完再断言。
    await Future<void>.delayed(Duration.zero);

    final session = repo.peripheralSessionOf('p1', PeripheralRole.speaker);
    expect(session, isNotNull);
    expect(session!.state, PeripheralStreamState.error);
    expect(session.errorMessage, contains('已拒绝屏幕录制授权'));
    // 半启动资源必须回收，避免留下悬空的采集轨道。
    expect(methods, contains('stopSystemAudioCapture'));
    repo.dispose();
  });

  test('喇叭会话激活时拉起后台音频保活，停止后释放且不重复下发', () async {
    // 把手机当电脑音响时屏幕会熄、App 会退后台：仓库必须在喇叭会话活跃期间
    // 让原生挂前台服务 + 唤醒锁，会话结束后立刻释放，且状态未翻转不重复调用。
    const channelName = 'devicemesh/bridge-bg-audio';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final enabled = <bool>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      if (call.method == 'setBackgroundAudio') {
        final args = call.arguments as Map<Object?, Object?>;
        enabled.add(args['enabled'] == true);
        return const StandardMethodCodec().encodeSuccessEnvelope(true);
      }
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    expect(enabled, [true]);

    // 幂等：状态已经是“开”，再次对齐不应重复下发。
    repo.syncBackgroundAudio();
    expect(enabled, [true]);

    await repo.stopPeripheral(peerId: 'p1', role: PeripheralRole.speaker);
    expect(enabled, [true, false]);
    repo.dispose();
  });

  test('通道先挂载时，发起 sink 会话激活后重挂回放桥接', () async {
    const channelName = 'devicemesh/bridge-order';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final methods = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      methods.add(call.method);
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    // 通道先于会话挂载：会话未建，此时桥接不挂。
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    // 发起 sink 会话并激活：激活后应重挂回放桥接。
    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );

    speaker.emit(Uint8List.fromList([1, 2, 3]));
    await Future<void>.delayed(Duration.zero);

    expect(methods.where((m) => m == 'playAudioFrame'), hasLength(1));
  });

  test('音频 sink 乱序帧按序号归一再回放，序号未知直通', () async {
    // 网络乱序时直接写回放轨道会出现杂音 / 卡顿：sink 侧先按序号归一。
    const channelName = 'devicemesh/bridge-audio-reorder';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final played = <int>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      if (call.method == 'playAudioFrame') {
        final args = call.arguments as Map<Object?, Object?>;
        played.add((args['payload']! as Uint8List).first);
      }
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    // 0 先到、2 插队、1 补到：交付顺序必须是 0 → 1 → 2。
    speaker.emit(Uint8List.fromList([0]), seq: 0);
    speaker.emit(Uint8List.fromList([2]), seq: 2);
    speaker.emit(Uint8List.fromList([1]), seq: 1);
    await Future<void>.delayed(Duration.zero);
    expect(played, [0, 1, 2]);

    // 非信封通道（无序号）不缓冲，原样直通，宁可多延迟也不吞帧。
    speaker.emit(Uint8List.fromList([9]));
    await Future<void>.delayed(Duration.zero);
    expect(played, [0, 1, 2, 9]);
    repo.dispose();
  });

  test('麦克风 sink 用 playAudioFrame 回放：手机当无线麦时电脑侧出声', () async {
    // 手机麦克风上行，电脑侧收到的对端人声要从本机输出放出来，
    // 与喇叭 sink 共用同一条回放轨道（playAudioFrame），不再回 unsupported。
    const channelName = 'devicemesh/bridge-mic-sink-playback';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final calls = <String>[];
    final played = <int>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      calls.add(call.method);
      if (call.method == 'playAudioFrame') {
        final args = call.arguments as Map<Object?, Object?>;
        played.add((args['payload']! as Uint8List).first);
      }
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final mic = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, mic);

    mic.emit(Uint8List.fromList([7]));
    await Future<void>.delayed(Duration.zero);
    expect(played, [7]);

    // 停止时同一套释放方法（stopSpeakerPlayback），不泄漏回放客户端。
    await repo.stopPeripheral(
      role: PeripheralRole.microphone,
      peerId: 'p1',
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, contains('stopSpeakerPlayback'));
    repo.dispose();
  });

  test('采集方也留最新帧：本机能预览自己推出去的画面', () async {
    // 摄像头 / 投屏上行时，采集端卡片也要看到画面，否则只能靠对端反馈判断
    // 到底采没采到；这里用同一份最新帧存储，帧仍照常进通道。
    const channelName = 'devicemesh/bridge-source-preview';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final nativeCalls = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      nativeCalls.add(call.method);
      return const StandardMethodCodec()
          .encodeSuccessEnvelope({'success': true, 'message': 'ok'});
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.source,
      videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
      peerId: 'p1',
    );
    final cam = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.camera, cam);

    final frame = Uint8List.fromList([1, 2, 3, 4]);
    repo.handleNativeVideoFrame(frame);
    await Future<void>.delayed(Duration.zero);

    expect(cam.sentCount, 1);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.camera), frame);
    // 上行采集仍走原生启动方法，不走原生渲染。
    expect(nativeCalls, contains('startCameraCapture'));
    expect(nativeCalls, isNot(contains('renderVideoFrame')));
    repo.dispose();
  });

  test('副屏采集参数带 monitorIndex / includeCursor，缺省抓第一块屏并合成光标', () async {
    const channelName = 'devicemesh/bridge-screen-args';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final recorded = <Map<String, dynamic>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      recorded.add({
        'method': call.method,
        'args': (call.arguments as Map?)?.cast<String, dynamic>() ?? {},
      });
      return true;
    });

    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: _StubControlChannel(() => CommandReceipt.ok()),
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.source,
      videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
      peerId: 'p1',
    );

    final start =
        recorded.firstWhere((e) => e['method'] == 'startScreenCapture');
    final args = start['args'] as Map<String, dynamic>;
    expect(args['monitorIndex'], -1);
    expect(args['includeCursor'], isTrue);

    // 切到第二块屏、关掉光标合成后重新起会话，参数跟着变。
    repo.monitorIndexForCapture = 1;
    repo.includeCursorInCapture = false;
    await repo.stopPeripheral(
        peerId: 'p1', role: PeripheralRole.extendedScreen);
    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.source,
      videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
      peerId: 'p1',
    );
    final last = recorded
        .where((e) => e['method'] == 'startScreenCapture')
        .last['args'] as Map<String, dynamic>;
    expect(last['monitorIndex'], 1);
    expect(last['includeCursor'], isFalse);
    repo.dispose();
  });

  test('投屏预览触摸 → 远端绝对指针：节流、参数与权限门控', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
    );
    final peer = _peer('p1');
    repo.upsertPeer(PeerSession(
      device: peer,
      capability: const DeviceCapability(supportedCommands: [
        DeviceCommand.pointerMove,
        DeviceCommand.pointerTap,
        DeviceCommand.pointerDrag,
        DeviceCommand.pointerScroll,
      ]),
      status: ConnectionStatus.connected,
    ));
    // 默认权限集不含 controlInput：不能控制对端指针。
    repo.movePointerOnPreview('p1', 0.5, 0.5);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent, isEmpty);

    repo.grantPermission('p1', Permission.controlInput);
    repo.movePointerOnPreview('p1', 0.5, 0.25, nowMs: 1000);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.single['command'], 'pointerMove');
    expect(control.sent.single['x'], 0.5);
    expect(control.sent.single['y'], 0.25);

    // 同一节流窗口内的后续移动被合并丢弃，避免每帧一条命令把通道打满。
    repo.movePointerOnPreview('p1', 0.6, 0.3, nowMs: 1010);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.length, 1);

    repo.movePointerOnPreview('p1', 0.9, 0.9, nowMs: 1100);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.length, 2);
    expect(control.sent.last['x'], 0.9);

    // 点按先落点再点击，保证点到的是看到的位置。
    control.sent.clear();
    repo.tapPointerOnPreview('p1', 0.25, 0.75);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.map((e) => e['command']).toList(),
        ['pointerMove', 'pointerTap']);
    expect(control.sent.first['x'], 0.25);
    expect(control.sent.last['button'], 'left');

    // 双击必须带 doubleTap 标记：远端靠它区分「点两下」和「两次独立单击」。
    control.sent.clear();
    repo.tapPointerOnPreview('p1', 0.4, 0.6, doubleTap: true);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.map((e) => e['command']).toList(),
        ['pointerMove', 'pointerTap']);
    expect(control.sent.last['doubleTap'], isTrue);

    control.sent.clear();
    repo.dragPointerOnPreview('p1', 'start', 0.1, 0.1);
    repo.dragPointerOnPreview('p1', 'move', 0.2, 0.2);
    repo.dragPointerOnPreview('p1', 'end', 0.3, 0.3);
    await Future<void>.delayed(Duration.zero);
    expect(
        control.sent.map((e) => e['phase']).toList(), ['start', 'move', 'end']);
    expect(control.sent.every((e) => e['command'] == 'pointerDrag'), isTrue);

    control.sent.clear();
    repo.scrollPointerOnPreview('p1', 1);
    await Future<void>.delayed(Duration.zero);
    expect(control.sent.single['command'], 'pointerScroll');
    expect(control.sent.single['dy'], 1);
    repo.dispose();
  });

  test('停掉视频会话时立刻丢弃最后一帧，不留残影', () async {
    const channelName = 'devicemesh/bridge-video-stop';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.source,
      videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
      peerId: 'p1',
    );
    repo.attachStreamChannel(
        'p1', PeripheralRole.extendedScreen, _StubStreamChannel());

    repo.handleNativeVideoFrame(Uint8List.fromList([9, 9, 9]));
    await Future<void>.delayed(Duration.zero);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
        isNotNull);

    await repo.stopPeripheral(
        peerId: 'p1', role: PeripheralRole.extendedScreen);

    // 不等 3 秒过期窗口：停会话当场就该看不到画面。
    expect(
        repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen), isNull);
    repo.dispose();
  });

  test('视频 sink 帧留在 Dart 侧供预览，不再下发给原生渲染', () async {
    // MJPEG 是完整帧，Dart 用 Image.memory 直接解码；原生 renderVideoFrame
    // 仍返回 unsupported，下发只会白跑一趟，所以这条路必须不走原生。
    const channelName = 'devicemesh/bridge-video-preview';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final nativeCalls = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      nativeCalls.add(call.method);
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.sink,
      videoSpec: const VideoStreamSpec(encoding: VideoEncoding.mjpeg),
      peerId: 'p1',
    );
    final screen = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, screen);

    expect(
        repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen), isNull);

    screen.emit(Uint8List.fromList([1, 2, 3]),
        seq: 0, codec: VideoEncoding.mjpeg);
    await Future<void>.delayed(Duration.zero);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
        Uint8List.fromList([1, 2, 3]));
    expect(nativeCalls.contains('renderVideoFrame'), isFalse);

    // 新帧覆盖旧帧：预览永远显示最新一帧，不缓存历史。
    screen.emit(Uint8List.fromList([9, 9]), seq: 1, codec: VideoEncoding.mjpeg);
    await Future<void>.delayed(Duration.zero);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
        Uint8List.fromList([9, 9]));
    repo.dispose();
  });

  test('音频缺口超过等待上限后跳过，不把后续声音卡死', () async {
    const channelName = 'devicemesh/bridge-audio-gap';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final played = <int>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      if (call.method == 'playAudioFrame') {
        final args = call.arguments as Map<Object?, Object?>;
        played.add((args['payload']! as Uint8List).first);
      }
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    speaker.emit(Uint8List.fromList([0]), seq: 0);
    await Future<void>.delayed(Duration.zero);
    expect(played, [0]);

    // 序号 1 丢失：2 到达后等超过上限（240ms），3 到达时跳过缺口。
    speaker.emit(Uint8List.fromList([2]), seq: 2);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    speaker.emit(Uint8List.fromList([3]), seq: 3);
    await Future<void>.delayed(Duration.zero);
    expect(played, [0, 2, 3]);
    repo.dispose();
  });

  test('停止会话后清理质量采样，重连同角色无旧残留', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);
    speaker.emit(Uint8List.fromList([1, 2, 3]));
    await Future<void>.delayed(Duration.zero);
    expect(repo.qualityOf('p1', PeripheralRole.speaker), isNotNull);

    await repo.stopPeripheral(peerId: 'p1', role: PeripheralRole.speaker);
    expect(repo.qualityOf('p1', PeripheralRole.speaker), isNull);
  });

  test('按帧序号缺口估算丢包率回填会话质量', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.sink,
      peerId: 'p1',
    );
    final speaker = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.speaker, speaker);

    // 序号 1、2、4、5，缺 3：到达 4 帧、丢失 1 帧。
    speaker.emit(Uint8List.fromList([1]), seq: 1);
    speaker.emit(Uint8List.fromList([2]), seq: 2);
    speaker.emit(Uint8List.fromList([4]), seq: 4);
    speaker.emit(Uint8List.fromList([5]), seq: 5);
    // 乱序 / 重复到达不回退基线，也不计新丢包。
    speaker.emit(Uint8List.fromList([2]), seq: 2);
    await Future<void>.delayed(Duration.zero);

    final quality = repo.qualityOf('p1', PeripheralRole.speaker);
    expect(quality, isNotNull);
    // arrived=5, lost=1 → 1/6。
    expect(quality!.packetLoss, closeTo(1 / 6, 1e-9));
  });

  test('摄像头 sink 会话入站帧推原生渲染并携带视频规范', () async {
    const channelName = 'devicemesh/bridge-video';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final calls = <Map<String, Object?>>[];
    String? invokedMethod;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      invokedMethod = call.method;
      calls.add(
          (call.arguments as Map<Object?, Object?>).cast<String, Object?>());
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    const videoSpec = VideoStreamSpec(width: 960, height: 540, fps: 25);
    await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.sink,
      videoSpec: videoSpec,
      peerId: 'p1',
    );
    final camera = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.camera, camera);

    final frame = Uint8List.fromList([1, 2, 3, 4]);
    camera.emit(frame, codec: VideoEncoding.mjpeg);
    await Future<void>.delayed(Duration.zero);

    expect(invokedMethod, isNot('renderVideoFrame'));
    expect(calls, isEmpty);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.camera), equals(frame));
    repo.dispose();
  });

  test('采集帧按音频/视频角色分流：麦克风收音频帧，摄像头收视频帧', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      peerId: 'p1',
    );
    final mic = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.microphone, mic);

    const videoSpec = VideoStreamSpec();
    await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.source,
      videoSpec: videoSpec,
      peerId: 'p1',
    );
    final camera = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.camera, camera);

    repo.handleNativeAudioFrame(Uint8List.fromList([1, 2]));
    repo.handleNativeVideoFrame(Uint8List.fromList([3, 4, 5, 6]));

    expect(mic.sentCount, 1);
    expect(camera.sentCount, 1);
  });

  test('副屏 sink 会话入站帧留在 Dart 侧供预览（不再下发原生渲染）', () async {
    const channelName = 'devicemesh/bridge-screen';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final channel =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final calls = <Map<String, Object?>>[];
    String? invokedMethod;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      invokedMethod = call.method;
      calls.add(
          (call.arguments as Map<Object?, Object?>).cast<String, Object?>());
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: channel,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    const videoSpec = VideoStreamSpec(width: 1024, height: 768, fps: 30);
    await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.sink,
      videoSpec: videoSpec,
      peerId: 'p1',
    );
    final screen = _StubStreamChannel();
    repo.attachStreamChannel('p1', PeripheralRole.extendedScreen, screen);

    final frame = Uint8List.fromList([5, 6, 7, 8]);
    screen.emit(
      frame,
      codec: VideoEncoding.mjpeg,
      keyFrame: true,
      timestampMs: 1700,
    );
    await Future<void>.delayed(Duration.zero);

    // 视频帧不再下发给原生 renderVideoFrame：MJPEG / 单帧由 Dart 侧解码显示。
    expect(invokedMethod, isNot('renderVideoFrame'));
    expect(calls, isEmpty);
    expect(repo.latestVideoFrameOf('p1', PeripheralRole.extendedScreen),
        equals(frame));
    // 会话的视频规范照旧协商并保留，UI / 日志仍可读到。
    expect(repo.peripheralSession?.videoSpec?.width, 1024);
    repo.dispose();
  });

  test('触摸回传：放行指针/文本命令，拒绝非输入类命令', () async {
    final control = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: control);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    final tap = await repo.sendPointerInput(
      'p1',
      DeviceCommand.pointerTap,
      {'button': 'left', 'x': 12, 'y': 34},
    );
    expect(tap.success, true);
    expect(control.sent.last['command'], DeviceCommand.pointerTap.name);

    final blocked = await repo.sendPointerInput(
      'p1',
      DeviceCommand.volumeSet,
      {'volume': 50},
    );
    expect(blocked.success, false);
    expect(blocked.errorCode, CommandError.invalidArg);
  });

  test('外设串流：未选对端返回失败回执，不建会话', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);

    final receipt = await repo.startPeripheral(
      role: PeripheralRole.speaker,
      direction: PeripheralStreamDirection.source,
    );

    expect(receipt.success, false);
    expect(repo.peripheralSession, isNull);
  });

  test('外设串流：摄像头会话携带视频规范并透传到信令', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    const videoSpec = VideoStreamSpec(width: 960, height: 540, fps: 25);
    final receipt = await repo.startPeripheral(
      role: PeripheralRole.camera,
      direction: PeripheralStreamDirection.source,
      videoSpec: videoSpec,
      peerId: 'p1',
    );

    expect(receipt.success, true);
    final session = repo.peripheralSession;
    expect(session?.videoSpec?.width, 960);
    expect(session?.videoSpec?.height, 540);
    expect(session?.videoSpec?.fps, 25);
    final start = channel.sent.firstWhere(
      (e) => e['command'] == DeviceCommand.peripheralStart.name,
    );
    expect(start['videoSpec'], videoSpec.toJson());
  });

  test('外设串流：麦克风会话携带音频规范并透传到信令', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    const audioSpec = AudioStreamSpec(
      sampleRate: 48000,
      channels: 1,
      encoding: AudioEncoding.opus,
    );
    final receipt = await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      spec: audioSpec,
      peerId: 'p1',
    );

    expect(receipt.success, true);
    final session = repo.peripheralSession;
    expect(session?.spec?.sampleRate, 48000);
    expect(session?.spec?.encoding, AudioEncoding.opus);
    expect(session?.videoSpec, isNull);
    final start = channel.sent.firstWhere(
      (e) => e['command'] == DeviceCommand.peripheralStart.name,
    );
    expect(start['spec'], audioSpec.toJson());
  });

  test('外设串流：按双端编码能力集合交集协商音频编码', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final localCap = DeviceCapability(
      supportedAudioEncodings: const [AudioEncoding.opus, AudioEncoding.pcm16],
    );
    final peerCap = DeviceCapability(
      supportedAudioEncodings: const [AudioEncoding.aac, AudioEncoding.pcm16],
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: channel,
      capability: localCap,
    );
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      status: ConnectionStatus.connected,
      capability: peerCap,
    ));

    const audioSpec = AudioStreamSpec(
      sampleRate: 48000,
      channels: 1,
      encoding: AudioEncoding.opus,
    );
    final receipt = await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      spec: audioSpec,
      peerId: 'p1',
    );

    expect(receipt.success, true);
    // 双端集合交集仅 pcm16，协商编码回落裸帧兜底，而非本机偏好 opus。
    expect(repo.peripheralSession?.spec?.encoding, AudioEncoding.pcm16);
  });

  test('外设串流：副屏会话为接收方向并携带视频规范', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(localDeviceId: 'local', channel: channel);
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));

    const videoSpec = VideoStreamSpec(width: 1920, height: 1080, fps: 60);
    final receipt = await repo.startPeripheral(
      role: PeripheralRole.extendedScreen,
      direction: PeripheralStreamDirection.sink,
      videoSpec: videoSpec,
      peerId: 'p1',
    );

    expect(receipt.success, true);
    final session = repo.peripheralSession;
    expect(session?.role, PeripheralRole.extendedScreen);
    expect(session?.direction, PeripheralStreamDirection.sink);
    expect(session?.videoSpec?.width, 1920);
    expect(session?.spec, isNull);
    final start = channel.sent.firstWhere(
      (e) => e['command'] == DeviceCommand.peripheralStart.name,
    );
    expect(start['videoSpec'], videoSpec.toJson());
    // 会话 ID 随信令透传，两端对齐为同一会话。
    expect(start['sessionId'], session?.sessionId);
  });

  test('入站外设：登记为待接纳，同意后进入协商', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: channel,
      localExecutor: (c, a) async => CommandReceipt.ok(),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.grantPermission('p1', Permission.controlPeripheral);

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': {
        'command': DeviceCommand.peripheralStart.name,
        'requestId': 'in-1',
        'args': {
          'peripheral': PeripheralRole.microphone.name,
          'direction': PeripheralStreamDirection.source.name,
          'sessionId': 'ps-remote-9',
          'spec': const AudioStreamSpec(encoding: AudioEncoding.opus).toJson(),
        },
      },
    });

    final inbound = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(inbound?.consent, PeripheralConsent.pending);
    expect(inbound?.spec?.encoding, AudioEncoding.opus);
    expect(inbound?.sessionId, 'ps-remote-9');

    repo.acceptInboundPeripheral('p1', PeripheralRole.microphone);
    final accepted = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(accepted?.consent, PeripheralConsent.accepted);
    expect(accepted?.state, PeripheralStreamState.negotiating);
  });

  test('入站外设：拒绝后落终态并回停止信令，停止信令移除会话', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: channel,
      localExecutor: (c, a) async => CommandReceipt.ok(),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.grantPermission('p1', Permission.controlPeripheral);

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': {
        'command': DeviceCommand.peripheralStart.name,
        'requestId': 'in-2',
        'args': {
          'peripheral': PeripheralRole.camera.name,
          'direction': PeripheralStreamDirection.source.name,
        },
      },
    });
    expect(repo.peripheralSessionOf('p1', PeripheralRole.camera), isNotNull);

    await repo.rejectInboundPeripheral('p1', PeripheralRole.camera, '用户拒绝');
    final rejected = repo.peripheralSessionOf('p1', PeripheralRole.camera);
    expect(rejected?.consent, PeripheralConsent.rejected);
    expect(rejected?.state, PeripheralStreamState.stopped);
    expect(rejected?.errorMessage, '用户拒绝');
    expect(
      channel.sent.any((e) =>
          e['command'] == DeviceCommand.peripheralStop.name &&
          e['peripheral'] == PeripheralRole.camera.name),
      isTrue,
    );

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': {
        'command': DeviceCommand.peripheralStop.name,
        'requestId': 'in-3',
        'args': {'peripheral': PeripheralRole.camera.name},
      },
    });
    expect(repo.peripheralSessionOf('p1', PeripheralRole.camera), isNull);
  });

  test('入站外设：未授予 controlPeripheral 时不登记待接纳会话', () async {
    final channel = _StubControlChannel(() => CommandReceipt.ok());
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: channel,
      localExecutor: (c, a) async => CommandReceipt.ok(),
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    // 注意：刻意不授予 Permission.controlPeripheral。

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': {
        'command': DeviceCommand.peripheralStart.name,
        'requestId': 'in-4',
        'args': {
          'peripheral': PeripheralRole.microphone.name,
          'direction': PeripheralStreamDirection.source.name,
        },
      },
    });

    expect(repo.peripheralSessionOf('p1', PeripheralRole.microphone), isNull);
  });

  test('入站外设信令：由会话层承接，不向原生侧车转发 executeCommand', () async {
    const channelName = 'devicemesh/bridge-signal';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    final methods = <String>[];
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      methods.add(call.method);
      return null;
    });

    final control = _StubControlChannel(() => CommandReceipt.ok());
    // 刻意不注入 localExecutor，走默认 _executeLocal，验证信令拦截路径。
    final repo = MeshRepository(
      localDeviceId: 'local',
      channel: control,
      platformBridge: bridge,
    );
    repo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    repo.grantPermission('p1', Permission.controlPeripheral);

    await repo.handleInboxMessage({
      'from': 'p1',
      'kind': MeshMessageKind.command,
      'payload': {
        'command': DeviceCommand.peripheralStart.name,
        'requestId': 'in-signal-1',
        'args': {
          'peripheral': PeripheralRole.microphone.name,
          'direction': PeripheralStreamDirection.source.name,
          'sessionId': 'ps-signal-1',
        },
      },
    });

    final inbound = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(inbound?.consent, PeripheralConsent.pending);
    // 会话信令不得被当成原生命令转发到侧车。
    expect(methods, isNot(contains('executeCommand')));
  });

  test('发起外设会话：本机请求规格与对端声明规格协商落参', () async {
    final peerCapability = DeviceCapability(
      preferredAudioSpec: const AudioStreamSpec(
        sampleRate: 44100,
        channels: 1,
        bitDepth: 16,
        encoding: AudioEncoding.pcm16,
      ),
    );
    final repo = MeshRepository(
      localDeviceId: 'local',
      capability: const DeviceCapability(),
    );
    repo.upsertPeer(PeerSession(
      device: _peer('p1'),
      capability: peerCapability,
      status: ConnectionStatus.connected,
    ));

    await repo.startPeripheral(
      role: PeripheralRole.microphone,
      direction: PeripheralStreamDirection.source,
      spec: const AudioStreamSpec(
        sampleRate: 48000,
        channels: 2,
        bitDepth: 16,
        encoding: AudioEncoding.opus,
      ),
      peerId: 'p1',
    );

    final session = repo.peripheralSessionOf('p1', PeripheralRole.microphone);
    expect(session, isNotNull);
    // 采样率 / 声道取保守下限；编码无交集回落兼容性最好的 pcm16。
    expect(session!.spec?.sampleRate, 44100);
    expect(session.spec?.channels, 1);
    expect(session.spec?.encoding, AudioEncoding.pcm16);
  });

  test('本地网络权限判断：未报告视为放行，任一被拒即未授予', () {
    // 旧系统 / 桌面不报告本地网络权限：不阻断发现。
    expect(MeshRepository.localNetworkGrantedFromStatus({}), true);
    // API 36 附近设备权限被拒。
    expect(
      MeshRepository.localNetworkGrantedFromStatus(
        {'android.permission.NEARBY_WIFI_DEVICES': false},
      ),
      false,
    );
    // API 37 本地网络权限授予。
    expect(
      MeshRepository.localNetworkGrantedFromStatus(
        {'android.permission.ACCESS_LOCAL_NETWORK': true},
      ),
      true,
    );
    // 任一本地网络权限被拒即整体未授予。
    expect(
      MeshRepository.localNetworkGrantedFromStatus({
        'android.permission.NEARBY_WIFI_DEVICES': false,
        'android.permission.ACCESS_LOCAL_NETWORK': true,
      }),
      false,
    );
  });

  test('启动局域网发现：本地网络权限被拒时记审计并中止，不拉起发现', () async {
    const channelName = 'devicemesh/lan-perm-test';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      // 状态与二次申请回包均返回权限被拒：未授予即中止发现。
      if (call.method == 'getPermissionStatus' ||
          call.method == 'requestRuntimePermissions') {
        return const StandardMethodCodec()
            .encodeSuccessEnvelope(<String, Object?>{
          'android.permission.NEARBY_WIFI_DEVICES': false,
        });
      }
      return null;
    });

    final lan =
        LanDiscovery(deviceId: 'local', info: const {'displayName': '手机'});
    final repo = MeshRepository(
      localDeviceId: 'local',
      lan: lan,
      platformBridge: bridge,
    );

    await repo.startLanDiscovery();

    expect(repo.localNetworkPermissionGranted, false);
    final failed = repo.audits
        .where((a) =>
            a.action == 'lan.discovery' && a.result == AuditResult.failed)
        .toList();
    expect(failed, hasLength(1));
    expect(failed.single.errorCode, 'lan-permission');
  });

  test('未捕获错误记入本机审计，区分框架 / 平台来源并带堆栈', () {
    final repo = MeshRepository(localDeviceId: 'local');
    repo.recordUncaughtError('boom',
        stackTrace: 'trace-line', source: 'platform');

    final audit = repo.audits.firstWhere((a) => a.action == 'uncaught.error');
    expect(audit.targetDeviceId, 'local');
    expect(audit.errorCode, 'platform');
    expect(audit.summary, contains('boom'));
    expect(audit.summary, contains('trace-line'));
    repo.dispose();
  });

  test('安装全局错误报告后，dispose 恢复原处理器', () {
    final previous = PlatformDispatcher.instance.onError;
    final repo = MeshRepository(localDeviceId: 'local');
    repo.installGlobalErrorReporting();
    expect(PlatformDispatcher.instance.onError, isNotNull);

    repo.dispose();
    expect(identical(PlatformDispatcher.instance.onError, previous), isTrue);
  });

  test('剪贴板上行：开关关闭或空文本不推送；桥有文本时构造条目出站', () async {
    const channelName = 'devicemesh/clipboard-test';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);

    String? clipboardText;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      if (call.method == 'getClipboard') {
        return const StandardMethodCodec()
            .encodeSuccessEnvelope(<String, Object?>{'text': clipboardText});
      }
      return null;
    });

    // 开关关闭：不推送。
    final offControl = _StubControlChannel(() => CommandReceipt.ok());
    final offRepo = MeshRepository(
      localDeviceId: 'local',
      channel: offControl,
      platformBridge: bridge,
      settings: const AppSettings(clipboardSync: false),
    );
    offRepo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(await offRepo.shareLocalClipboard('p1'), isFalse);
    expect(offControl.sent.where((e) => e['kind'] == MeshMessageKind.clipboard),
        isEmpty);

    // 桥返回空白文本：不推送。
    clipboardText = '   ';
    final emptyControl = _StubControlChannel(() => CommandReceipt.ok());
    final emptyRepo = MeshRepository(
      localDeviceId: 'local',
      channel: emptyControl,
      platformBridge: bridge,
      settings: const AppSettings(clipboardSync: true),
    );
    emptyRepo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(await emptyRepo.shareLocalClipboard('p1'), isFalse);

    // 桥返回文本：出站一条 clipboard 帧，文本与本机身份落参。
    clipboardText = 'hello mesh';
    final onControl = _StubControlChannel(() => CommandReceipt.ok());
    final onRepo = MeshRepository(
      localDeviceId: 'local',
      channel: onControl,
      platformBridge: bridge,
      settings: const AppSettings(clipboardSync: true),
    );
    onRepo.upsertPeer(
        PeerSession(device: _peer('p1'), status: ConnectionStatus.connected));
    expect(await onRepo.shareLocalClipboard('p1'), isTrue);
    final sent = onControl.sent
        .where((e) => e['kind'] == MeshMessageKind.clipboard)
        .single;
    final payload = (sent['payload'] as Map).cast<String, Object?>();
    expect(payload['text'], 'hello mesh');
    expect(payload['deviceId'], 'local');
    expect(payload['kind'], ClipboardKind.text.name);
  });

  test('读取本机剪贴板：文本去首尾空格落参，缺失/空值回落 null', () async {
    const channelName = 'devicemesh/clipboard-read-test';
    final messenger = TestDefaultBinaryMessenger(_FakeMessenger());
    final bridge =
        MethodChannel(channelName, const StandardMethodCodec(), messenger);

    Object? clipboardResult;
    messenger.setMockMessageHandler(channelName, (message) async {
      final call = const StandardMethodCodec().decodeMethodCall(message);
      if (call.method == 'getClipboard') {
        return const StandardMethodCodec()
            .encodeSuccessEnvelope(clipboardResult as Map<Object?, Object?>);
      }
      return null;
    });

    final repo = MeshRepository(localDeviceId: 'local', platformBridge: bridge);

    // 带首尾空格的文本：读取结果做 trim。
    clipboardResult = <String, Object?>{'text': '  hello mesh  '};
    expect(await repo.readLocalClipboardText(), 'hello mesh');

    // 无 text 字段：回落 null，不抛出。
    clipboardResult = <String, Object?>{};
    expect(await repo.readLocalClipboardText(), isNull);

    // 纯空白文本：回落 null。
    clipboardResult = <String, Object?>{'text': '   '};
    expect(await repo.readLocalClipboardText(), isNull);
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

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

class _MediaCollector implements SensorCollector {
  const _MediaCollector();

  @override
  List<String> supportedKeys() => const [];

  @override
  Future<List<TelemetryMetric>> collect() async => const [];

  @override
  Future<List<ProcessEntry>> collectProcesses() async => const [];

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async =>
      const MediaState(playing: true, title: '夜曲', artist: '周杰伦');

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

class _ConfigCollector implements SensorCollector {
  final List<TelemetryMetric> metrics;

  _ConfigCollector(this.metrics);

  @override
  List<String> supportedKeys() => const [];

  @override
  Future<List<TelemetryMetric>> collect() async => metrics;

  @override
  Future<List<ProcessEntry>> collectProcesses() async => const [];

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

/// 采集器桩：所有采集调用永不回包，用于验证超时兜底不会永久占用采集锁。
class _HangingCollector implements SensorCollector {
  final Completer<void> _hang = Completer<void>();

  @override
  List<String> supportedKeys() => const [];

  @override
  Future<List<TelemetryMetric>> collect() =>
      _hang.future.then((_) => <TelemetryMetric>[]);

  @override
  Future<List<ProcessEntry>> collectProcesses() =>
      _hang.future.then((_) => <ProcessEntry>[]);

  @override
  Future<List<BluetoothDevice>> collectBluetooth() =>
      _hang.future.then((_) => <BluetoothDevice>[]);

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

/// 采集器桩：本机指标采集直接抛错，用于验证采集异常被 catch 记错误态、
/// 释放采集锁，不向上抛未捕获异常。
class _FailingCollector implements SensorCollector {
  @override
  List<String> supportedKeys() => const [];

  @override
  Future<List<TelemetryMetric>> collect() =>
      Future.error(Exception('collect boom'));

  @override
  Future<List<ProcessEntry>> collectProcesses() async => const [];

  @override
  Future<List<BluetoothDevice>> collectBluetooth() async => const [];

  @override
  Future<List<DeviceNotification>> collectNotifications() async => const [];

  @override
  Future<ClipboardEntry?> collectClipboard() async => null;

  @override
  Future<MediaState?> collectMediaState() async => null;

  @override
  Future<SystemSummary> collectSummary() async => const SystemSummary();
}

/// 脚本化中继桩：首连注册可配置失败，之后恢复成功，用于验证断线重连自愈。
class _ScriptedRelay extends RelayClient {
  _ScriptedRelay({this.failRegisterFirst = false})
      : super(baseUrl: 'http://127.0.0.1:8760', deviceId: 'local');

  bool failRegisterFirst;
  int registerCalls = 0;

  @override
  Future<void> register() async {
    registerCalls++;
    if (failRegisterFirst) {
      failRegisterFirst = false;
      throw RelayException('模拟首连注册失败');
    }
  }

  @override
  Future<void> heartbeat() async {}

  @override
  Future<List<PeerDevice>> fetchPeers() async => const [];

  @override
  Future<List<Map<String, dynamic>>> pollInbox() async => const [];
}

/// 测试桩控制通道：按工厂回执返回结果，记录已下发命令。
class _StubControlChannel extends ControlChannel {
  final CommandReceipt Function() receiptBuilder;
  final List<Map<String, dynamic>> sent = [];

  _StubControlChannel(this.receiptBuilder);

  @override
  Stream<ConnectionStatus> get status => const Stream.empty();

  @override
  Stream<TelemetryPacket> get telemetry => const Stream.empty();

  @override
  Future<CommandReceipt> sendCommand(
    DeviceCommand command,
    Map<String, dynamic> args,
    String peerId,
  ) async {
    sent.add({'command': command.name, ...args});
    return receiptBuilder();
  }

  @override
  Future<void> sendTo(String peerId, String kind, Object? payload) async {
    sent.add({'kind': kind, 'payload': payload});
  }
}

/// 测试桩码流通道：记录是否关闭与已发送帧数，不做真实媒体收发。
class _StubStreamChannel implements StreamChannel {
  bool closed = false;
  int sentCount = 0;
  final StreamController<StreamFramePacket> _packets =
      StreamController<StreamFramePacket>.broadcast();

  @override
  bool get isOpen => !closed;

  @override
  Stream<Uint8List> get inbound => _packets.stream.map((p) => p.payload);

  @override
  Stream<StreamFramePacket> get inboundPackets => _packets.stream;

  void emit(
    Uint8List frame, {
    int? seq,
    VideoEncoding? codec,
    bool? keyFrame,
    int? timestampMs,
  }) =>
      _packets.add(StreamFramePacket(
        payload: frame,
        seq: seq,
        videoCodec: codec,
        keyFrame: keyFrame,
        timestampMs: timestampMs,
      ));

  @override
  Future<void> open() async {}

  @override
  Future<void> send(Uint8List frame) async {
    sentCount++;
  }

  @override
  Future<void> close() {
    closed = true;
    return Future.value();
  }
}

/// 极简 BinaryMessenger 假实现：仅用于承载 TestDefaultBinaryMessenger，
/// 不承接真实平台消息。
class _FakeMessenger implements BinaryMessenger {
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

/// 记录 Dart → 原生 invokeMethod 方法名的 BinaryMessenger 假实现；
/// 每条调用回成功信封，避免 MissingPluginException 干扰停止路径断言。
class _RecordingMessenger implements BinaryMessenger {
  final List<String> calls = <String>[];

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) async {}

  @override
  Future<ByteData?>? send(String channel, ByteData? message) async {
    final call = const StandardMethodCodec().decodeMethodCall(message);
    calls.add(call.method);
    return const StandardMethodCodec().encodeSuccessEnvelope(true);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {}
}
