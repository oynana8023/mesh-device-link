import 'package:ds_protocol/ds_protocol.dart';

import '../mesh_repository.dart';

/// 从仓库各子域聚合当前状态，组装一份可导出的 [DiagnosticSnapshot]。
///
/// 只读取仓储已有的内存快照与序列化结果，不发起新的控制 / 采集请求；
/// 原生侧车环境信息经仓库桥接方法读取，未落地时保持空态。
class DiagnosticCollector {
  final MeshRepository repository;

  const DiagnosticCollector(this.repository);

  Future<DiagnosticSnapshot> collect() async {
    final repo = repository;

    // 中继密钥属敏感项，诊断日志只标记是否配置，不回传明文。
    final settingsJson = Map<String, dynamic>.of(repo.settings.toJson());
    settingsJson.remove('relayToken');
    settingsJson['relayTokenConfigured'] = repo.settings.relayToken.isNotEmpty;

    final local = <String, dynamic>{
      'deviceId': repo.localDeviceId,
      'displayName': repo.localDisplayName,
      'type': repo.localType.name,
      'platform': repo.platform.name,
      'linkStatus': repo.linkStatus.name,
      if (repo.linkError != null) 'linkError': repo.linkError,
      if (repo.lanStatus != null) 'lanStatus': repo.lanStatus,
      'lanAddresses': List<String>.of(repo.localLanAddresses),
      if (repo.lanBroadcastError != null)
        'lanBroadcastError': repo.lanBroadcastError,
      if (repo.lanMulticastError != null)
        'lanMulticastError': repo.lanMulticastError,
      'networkPermissionGranted': repo.localNetworkPermissionGranted,
      if (repo.localCapability != null)
        'capability': repo.localCapability!.toJson(),
      if (repo.localHardware != null) 'hardware': repo.localHardware!.toJson(),
    };

    // 派生环境标签：Windows 营销版本名（按 BuildNumber）与 CPU 厂商，
    // 便于诊断日志一眼区分跨版本 / 跨厂商环境；识别不出留空，不猜测。
    final hardware = repo.localHardware;
    if (hardware != null) {
      final build = int.tryParse(hardware.kernelVersion);
      final marketing = windowsMarketingName(build);
      if (marketing.isNotEmpty) local['osMarketingName'] = marketing;
      final vendor = cpuVendorFromModel(hardware.cpu?.modelName ?? '');
      if (vendor.isNotEmpty) local['cpuVendor'] = vendor;
    }

    final nativeEnv = await repo.readDiagnosticEnv();

    return DiagnosticSnapshot(
      capturedAt: DateTime.now().millisecondsSinceEpoch,
      platform: repo.platform.name,
      local: local,
      peers: repo.peers.map((p) => p.toJson()).toList(),
      pendingPairings: repo.pendingPairings.map((p) => p.toJson()).toList(),
      alerts: repo.alerts.map((e) => e.toJson()).toList(),
      audits: repo.audits.map((e) => e.toJson()).toList(),
      transfers: repo.transfers.map((t) => t.toJson()).toList(),
      notifications: repo.notifications.map((n) => n.toJson()).toList(),
      clipboard: repo.clipboard.map((c) => c.toJson()).toList(),
      quickActions: repo.quickActions.map((a) => a.toJson()).toList(),
      peripheralSessions:
          repo.peripheralSessions.map((s) => s.toJson()).toList(),
      // 运行时指标：会话协商之外，真跑起来之后的闸门 / 时延 / 丢帧。
      streamRuntime: [
        for (final session in repo.peripheralSessions)
          if (session.peerId != null)
            {
              'peerId': session.peerId,
              'role': session.role.name,
              'direction': session.direction.name,
              'state': session.state.name,
              'gateWaitMs':
                  repo.audioGateWaitMsOf(session.peerId!, session.role),
              'linkDelayMs':
                  repo.audioLinkLatencyMsOf(session.peerId!, session.role),
              'lateDrops': repo.lateAudioDropsOf(session.peerId!, session.role),
              // 多久没来数据：链路绿着却没声音 / 没画面时，这一项是判据。
              'silentMs':
                  repo.streamHealthOf(session.peerId!, session.role)?.silentMs,
              'fps': repo.qualityOf(session.peerId!, session.role)?.fps,
            },
      ],
      // 最近一次下发命令的往返表现：一条就能看出是慢、是拒、还是值不对。
      commandTraces: [
        for (final peer in repo.peers)
          if (repo.commandTraceOf(peer.device.deviceId) != null)
            repo.commandTraceOf(peer.device.deviceId)!,
      ],
      settings: settingsJson,
      nativeEnv: nativeEnv,
    );
  }
}
