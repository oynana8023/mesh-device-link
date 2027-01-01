import 'package:flutter_test/flutter_test.dart';
import 'package:ds_protocol/ds_protocol.dart';

void main() {
  group('命令权限映射', () {
    test('每个命令都映射到明确权限位', () {
      for (final command in DeviceCommand.values) {
        expect(
          commandPermission.containsKey(command),
          true,
          reason: '$command 缺少权限映射',
        );
      }
    });

    test('权限集合可授予与撤销', () {
      final grants = PermissionSet.defaults()
          .grant(Permission.controlPhoneFlash)
          .grant(Permission.controlPeripheral);
      expect(grants.contains(Permission.controlPhoneFlash), true);
      final revoked = grants.revoke(Permission.controlPhoneFlash);
      expect(revoked.contains(Permission.controlPhoneFlash), false);
    });

    test('撤销不改变原集合（不可变），返回新实例', () {
      final grants =
          PermissionSet.defaults().grant(Permission.controlPhoneFlash);
      final revoked = grants.revoke(Permission.controlPhoneFlash);
      expect(grants.contains(Permission.controlPhoneFlash), true);
      expect(revoked.contains(Permission.controlPhoneFlash), false);
    });

    test('同权限集合相等且哈希一致，不同集合不等', () {
      final a = PermissionSet.from({Permission.controlVolume});
      final b = PermissionSet.from({Permission.controlVolume});
      final c = PermissionSet.from({Permission.controlMedia});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });

    test('values 返回不可变视图，外部修改抛错', () {
      final grants = PermissionSet.defaults();
      expect(
        () => grants.values.add(Permission.controlVolume),
        throwsUnsupportedError,
      );
    });

    test('空权限 JSON 回落默认仅查看遥测', () {
      final empty = PermissionSet.fromJson({'permissions': []});
      expect(empty, PermissionSet.defaults());
      expect(empty.contains(Permission.viewTelemetry), true);

      final nonList = PermissionSet.fromJson({'permissions': 'bad'});
      expect(nonList, PermissionSet.defaults());
    });

    test('levelOfSet 按最高位归级：basic / standard / full 混合', () {
      expect(levelOfSet({Permission.viewTelemetry}), PermissionLevel.basic);
      expect(
        levelOfSet({Permission.viewTelemetry, Permission.controlPhoneFlash}),
        PermissionLevel.standard,
      );
      expect(levelOfSet({Permission.controlInput}), PermissionLevel.full);
    });

    test('三级权限归级正确', () {
      expect(permissionsForLevel(PermissionLevel.basic),
          {Permission.viewTelemetry});

      final standard = permissionsForLevel(PermissionLevel.standard);
      expect(standard.contains(Permission.controlPhoneFlash), true);
      expect(standard.contains(Permission.controlMedia), true);
      expect(standard.contains(Permission.controlAudioDevice), true);
      expect(standard.contains(Permission.controlPeripheral), false);
      expect(standard.contains(Permission.controlInput), false);

      expect(
        permissionsForLevel(PermissionLevel.full).length,
        Permission.values.length,
      );
    });

    test('按等级构造集合并反推等级', () {
      expect(
        PermissionSet.fromLevel(PermissionLevel.basic).level,
        PermissionLevel.basic,
      );
      expect(
        PermissionSet.fromLevel(PermissionLevel.standard).level,
        PermissionLevel.standard,
      );
      expect(
        PermissionSet.fromLevel(PermissionLevel.full).level,
        PermissionLevel.full,
      );
      expect(levelOfPermission(Permission.controlPhoneLocator),
          PermissionLevel.standard);
      expect(levelOfPermission(Permission.controlInput), PermissionLevel.full);
      expect(levelOfSet(const {}), isNull);
    });

    test('协议层不提供远程关机命令', () {
      expect(
        DeviceCommand.values.map((e) => e.name),
        isNot(contains('shutdown')),
      );
    });
  });

  group('模型序列化往返', () {
    test('进程条目往返字段一致', () {
      const entry = ProcessEntry(
        name: '浏览器',
        pid: 2871,
        cpuPercent: 6.8,
        memoryMb: 1240,
        foreground: true,
        packageName: 'com.example.browser',
      );
      final restored = ProcessEntry.fromJson(entry.toJson());
      expect(restored.name, entry.name);
      expect(restored.pid, entry.pid);
      expect(restored.cpuPercent, entry.cpuPercent);
      expect(restored.memoryMb, entry.memoryMb);
      expect(restored.foreground, entry.foreground);
      expect(restored.packageName, entry.packageName);
    });

    test('进程条目脏 JSON 回落：负 pid / 越界 CPU / 负内存 / 非 bool 前台 / 非串名称', () {
      final entry = ProcessEntry.fromJson(<String, dynamic>{
        'name': 1,
        'pid': -3,
        'cpuPercent': 180,
        'memoryMb': -12,
        'foreground': 'yes',
        'packageName': 2,
      });

      expect(entry.name, '');
      expect(entry.pid, isNull);
      expect(entry.cpuPercent, 100.0);
      expect(entry.memoryMb, 0);
      expect(entry.foreground, isFalse);
      expect(entry.packageName, isNull);
    });

    test('蓝牙外设往返字段一致', () {
      const device = BluetoothDevice(
        name: '降噪耳机',
        address: 'AA:BB:CC:11:22:33',
        kind: BluetoothKind.headset,
        connected: true,
        batteryPercent: 80,
      );
      final restored = BluetoothDevice.fromJson(device.toJson());
      expect(restored.name, device.name);
      expect(restored.address, device.address);
      expect(restored.kind, device.kind);
      expect(restored.connected, device.connected);
      expect(restored.batteryPercent, device.batteryPercent);
    });

    test('外设会话往返字段一致', () {
      const session = PeripheralSession(
        sessionId: 's-1',
        role: PeripheralRole.camera,
        active: true,
        peerId: 'peer-9',
        startedAt: 1700000000000,
      );
      final restored = PeripheralSession.fromJson(session.toJson());
      expect(restored.sessionId, session.sessionId);
      expect(restored.role, session.role);
      expect(restored.active, session.active);
      expect(restored.peerId, session.peerId);
      expect(restored.startedAt, session.startedAt);
    });

    test('外设会话脏 JSON 回落到默认值，不抛异常', () {
      final session = PeripheralSession.fromJson(<String, dynamic>{
        'sessionId': 123,
        'role': 'not-a-role',
        'active': 'yes',
        'peerId': 456,
        'startedAt': -100,
      });

      expect(session.sessionId, '');
      expect(session.role, PeripheralRole.camera);
      expect(session.active, isFalse);
      expect(session.peerId, isNull);
      expect(session.startedAt, isNull);
    });

    test('外设会话 copyWith 未传保留原值，覆盖字段更新，身份字段恒定', () {
      const base = PeripheralSession(
        sessionId: 's-1',
        role: PeripheralRole.camera,
        active: true,
        peerId: 'peer-9',
        startedAt: 1700000000000,
      );

      final paused = base.copyWith(active: false);
      expect(paused.sessionId, base.sessionId);
      expect(paused.role, base.role);
      expect(paused.active, isFalse);
      expect(paused.peerId, base.peerId);
      expect(paused.startedAt, base.startedAt);

      final rebind = base.copyWith(peerId: 'peer-2');
      expect(rebind.active, isTrue);
      expect(rebind.peerId, 'peer-2');
      expect(rebind.startedAt, base.startedAt);

      final resumed = base.copyWith(active: true, startedAt: 1700000001000);
      expect(resumed.active, isTrue);
      expect(resumed.peerId, base.peerId);
      expect(resumed.startedAt, 1700000001000);
    });

    test('遥测信封往返指标一致', () {
      const packet = TelemetryPacket(
        deviceId: 'd-1',
        timestamp: 1700000000000,
        metrics: [
          TelemetryMetric(key: 'fan.speed', value: 1420, unit: 'rpm'),
        ],
      );
      final restored = TelemetryPacket.fromJson(packet.toJson());
      expect(restored.deviceId, packet.deviceId);
      expect(restored.metrics.length, packet.metrics.length);
      expect(restored.metrics.first.key, 'fan.speed');
      expect(restored.metrics.first.value, 1420);
    });

    test('目录清单往返一致', () {
      const dir = DirListing(
        path: '/docs',
        parent: '/',
        entries: [
          FileEntry(
              name: 'a.pdf', path: '/docs/a.pdf', isDir: false, size: 1024),
        ],
      );
      final restored = DirListing.fromJson(dir.toJson());
      expect(restored.path, dir.path);
      expect(restored.parent, dir.parent);
      expect(restored.entries.first.name, 'a.pdf');
    });

    test('目录清单脏条目过滤：非 List 回落空、非 Map 条目丢弃、缺省路径回落根', () {
      final empty =
          DirListing.fromJson(<String, dynamic>{'entries': 'not-a-list'});
      expect(empty.entries, isEmpty);
      expect(empty.path, '/');

      final mixed = DirListing.fromJson(<String, dynamic>{
        'entries': [
          'not-a-map',
          {'name': 'ok', 'path': '/ok', 'isDir': false},
          42,
        ],
      });
      expect(mixed.entries.length, 1);
      expect(mixed.entries.single.name, 'ok');
    });

    test('文件传输任务往返一致', () {
      const task = FileTransferTask(
        taskId: 't-1',
        name: 'a.pdf',
        remotePath: '/a.pdf',
        direction: TransferDirection.download,
        status: TransferStatus.transferring,
        transferredBytes: 512,
        totalBytes: 1024,
      );
      final restored = FileTransferTask.fromJson(task.toJson());
      expect(restored.carrier, TransferCarrier.unknown);
      expect(restored.taskId, task.taskId);
      expect(restored.status, task.status);
      expect(restored.progress, closeTo(0.5, 1e-9));
    });

    test('文件传输承载方式往返：直连/信令/未知回落', () {
      for (final carrier in TransferCarrier.values) {
        final task = FileTransferTask(
          taskId: 't-\${carrier.name}',
          name: 'a.bin',
          remotePath: '/a.bin',
          direction: TransferDirection.upload,
          status: TransferStatus.done,
          carrier: carrier,
        );
        expect(FileTransferTask.fromJson(task.toJson()).carrier, carrier);
      }
      // 旧版本对端不带这个字段：不能抛，回落 unknown。
      final legacy = FileTransferTask.fromJson(<String, dynamic>{
        'taskId': 't-legacy',
        'name': 'a.bin',
        'remotePath': '/a.bin',
      });
      expect(legacy.carrier, TransferCarrier.unknown);
      final bogus = FileTransferTask.fromJson(<String, dynamic>{
        'taskId': 't-bogus',
        'carrier': 'carrierPigeon',
      });
      expect(bogus.carrier, TransferCarrier.unknown);
    });

    test('平均速率：有起止时间与字节才算，缺一项给 null', () {
      const done = FileTransferTask(
        taskId: 't1',
        name: 'a.bin',
        remotePath: '/a.bin',
        direction: TransferDirection.upload,
        status: TransferStatus.done,
        transferredBytes: 4 * 1024 * 1024,
        totalBytes: 4 * 1024 * 1024,
        startedAt: 1000,
        finishedAt: 3000,
      );
      // 4 MiB / 2 s = 2 MiB/s
      expect(done.averageBytesPerSecond, closeTo(2 * 1024 * 1024, 1e-6));

      const running = FileTransferTask(
        taskId: 't2',
        name: 'a.bin',
        remotePath: '/a.bin',
        direction: TransferDirection.upload,
        status: TransferStatus.transferring,
        transferredBytes: 1024,
      );
      expect(running.averageBytesPerSecond, isNull);

      const empty = FileTransferTask(
        taskId: 't3',
        name: 'a.bin',
        remotePath: '/a.bin',
        direction: TransferDirection.upload,
        status: TransferStatus.done,
        transferredBytes: 0,
        startedAt: 0,
        finishedAt: 10,
      );
      expect(empty.averageBytesPerSecond, isNull);

      const instant = FileTransferTask(
        taskId: 't4',
        name: 'a.bin',
        remotePath: '/a.bin',
        direction: TransferDirection.upload,
        status: TransferStatus.done,
        transferredBytes: 10,
        startedAt: 500,
        finishedAt: 500,
      );
      expect(instant.averageBytesPerSecond, isNull);
    });

    test('审计条目往返一致', () {
      const entry = AuditEntry(
        timestamp: 1700000000000,
        actorDeviceId: 'a',
        targetDeviceId: 'b',
        action: 'ringPhone',
        permission: 'controlPhoneLocator',
        result: AuditResult.success,
        channel: 'lan',
      );
      final restored = AuditEntry.fromJson(entry.toJson());
      expect(restored.action, entry.action);
      expect(restored.result, entry.result);
      expect(restored.channel, entry.channel);
    });

    test('审计条目脏 JSON 回落：非法结果枚举 / 负时间戳 / 非串标识 / 非串通道', () {
      final entry = AuditEntry.fromJson(<String, dynamic>{
        'timestamp': -9,
        'actorDeviceId': 1,
        'targetDeviceId': 2,
        'action': 3,
        'result': 'bogus',
        'channel': 4,
      });

      expect(entry.timestamp, 0);
      expect(entry.actorDeviceId, '');
      expect(entry.targetDeviceId, '');
      expect(entry.action, '');
      expect(entry.result, AuditResult.failed);
      expect(entry.channel, 'unknown');
    });

    test('告警规则与事件往返一致', () {
      const rule = AlertRule(
        key: 'cpu.temperature',
        comparator: AlertComparator.gt,
        threshold: 80,
        message: '过热',
      );
      expect(rule.matches(85), true);
      expect(rule.matches(70), false);

      const event = AlertEvent(
        timestamp: 1700000000000,
        deviceId: 'b',
        key: 'cpu.temperature',
        level: AlertLevel.critical,
        message: '过热',
        value: 86,
      );
      final restored = AlertEvent.fromJson(event.toJson());
      expect(restored.level, AlertLevel.critical);
      expect(restored.value, 86);
    });

    test('告警规则五种比较器含边界等于判定', () {
      AlertRule rule(AlertComparator comparator) => AlertRule(
          key: 'cpu', comparator: comparator, threshold: 50, message: 'm');

      expect(rule(AlertComparator.gt).matches(51), true);
      expect(rule(AlertComparator.gt).matches(50), false);
      expect(rule(AlertComparator.gte).matches(50), true);
      expect(rule(AlertComparator.gte).matches(49), false);
      expect(rule(AlertComparator.lt).matches(49), true);
      expect(rule(AlertComparator.lt).matches(50), false);
      expect(rule(AlertComparator.lte).matches(50), true);
      expect(rule(AlertComparator.lte).matches(51), false);
      expect(rule(AlertComparator.eq).matches(50), true);
      expect(rule(AlertComparator.eq).matches(51), false);
    });

    test('告警规则脏 JSON 回落到默认值，不抛异常', () {
      final rule = AlertRule.fromJson(<String, dynamic>{
        'key': 123,
        'comparator': 'not-a-comparator',
        'threshold': 'hot',
        'enabled': 'yes',
        'message': 456,
        'cooldownMs': -100,
      });

      expect(rule.key, '');
      expect(rule.comparator, AlertComparator.gt);
      expect(rule.threshold, 0.0);
      expect(rule.enabled, isTrue);
      expect(rule.message, '');
      expect(rule.cooldownMs, 300000);
    });

    test('能力声明往返一致', () {
      const cap = DeviceCapability(
        supportedMetrics: ['cpu.usage'],
        supportedCommands: [DeviceCommand.ringPhone],
        peripheralRoles: [PeripheralRole.microphone],
        features: ['fileBrowse'],
        preferredAudioSpec: AudioStreamSpec(
          sampleRate: 48000,
          channels: 2,
          encoding: AudioEncoding.opus,
        ),
        preferredVideoSpec: VideoStreamSpec(
          width: 1920,
          height: 1080,
          fps: 30,
        ),
        supportedAudioEncodings: const [AudioEncoding.opus, AudioEncoding.aac],
        supportedVideoEncodings: const [VideoEncoding.h264, VideoEncoding.h265],
      );
      final restored = DeviceCapability.fromJson(cap.toJson());
      expect(restored.supportsCommand(DeviceCommand.ringPhone), true);
      expect(restored.supportsFeature('fileBrowse'), true);
      expect(restored.preferredAudioSpec?.sampleRate, 48000);
      expect(restored.preferredAudioSpec?.encoding, AudioEncoding.opus);
      expect(restored.preferredVideoSpec?.width, 1920);
      expect(restored.preferredVideoSpec?.fps, 30);
      expect(restored.supportedAudioEncodings,
          [AudioEncoding.opus, AudioEncoding.aac]);
      expect(restored.supportedVideoEncodings,
          [VideoEncoding.h264, VideoEncoding.h265]);
    });

    test('能力声明未声明规格时为 null，序列化不落键', () {
      const cap = DeviceCapability();
      final json = cap.toJson();
      expect(json.containsKey('preferredAudioSpec'), false);
      expect(json.containsKey('preferredVideoSpec'), false);
      final restored = DeviceCapability.fromJson(json);
      expect(restored.preferredAudioSpec, isNull);
      expect(restored.preferredVideoSpec, isNull);
    });

    test('应用设置往返一致', () {
      const settings = AppSettings(
        autoStart: false,
        sharedDirs: ['/shared'],
        clipboardSync: true,
        notifySync: true,
        telemetryShare: true,
        discoverable: false,
        relayBaseUrl: 'http://192.168.1.10:8760',
        relayToken: 'secret-token',
        language: 'en',
        backgroundKeepAlive: false,
        transferInboxPath: '/home/user/Downloads',
        closeToTray: false,
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.autoStart, false);
      expect(restored.sharedDirs, ['/shared']);
      expect(restored.clipboardSync, true);
      expect(restored.notifySync, true);
      expect(restored.telemetryShare, true);
      expect(restored.discoverable, false);
      expect(restored.relayBaseUrl, 'http://192.168.1.10:8760');
      expect(restored.relayToken, 'secret-token');
      expect(restored.language, 'en');
      expect(restored.backgroundKeepAlive, false);
      expect(restored.transferInboxPath, '/home/user/Downloads');
      expect(restored.closeToTray, false);
    });

    test('关闭即收起托盘默认开；旧配置缺键也按开处理', () {
      expect(const AppSettings().closeToTray, isTrue);
      expect(AppSettings.fromJson(const {}).closeToTray, isTrue);
      expect(
        AppSettings.fromJson(const {'closeToTray': false}).closeToTray,
        isFalse,
      );
      // 脏值回落 true：默认行为是"关窗口不退出"，符合后台常驻的用户预期。
      expect(
        AppSettings.fromJson(const {'closeToTray': 'nope'}).closeToTray,
        isTrue,
      );
      expect(const AppSettings().copyWith(closeToTray: false).closeToTray,
          isFalse);
    });

    test('后台常驻默认开；旧配置没这个键也按开处理', () {
      expect(AppSettings.fromJson(const {}).transferInboxPath, '');
      expect(
        const AppSettings().copyWith(transferInboxPath: '/x').transferInboxPath,
        '/x',
      );
      expect(
        AppSettings.fromJson(const {'transferInboxPath': 5}).transferInboxPath,
        '',
      );
      expect(AppSettings.fromJson(const {}).backgroundKeepAlive, isTrue);
      expect(const AppSettings().backgroundKeepAlive, isTrue);
      // 脏值（非布尔）回落默认 true：宁可多保活，也不因为一个坏值让用户掉线。
      expect(
        AppSettings.fromJson(const {'backgroundKeepAlive': 'yes'})
            .backgroundKeepAlive,
        isTrue,
      );
    });

    test('未记录语言时默认跟随系统（空串）', () {
      final restored = AppSettings.fromJson(const {});
      expect(restored.language, '');
    });

    test('sharedDirs 非 List 回落空表，非字符串元素被过滤；脏布尔回落默认', () {
      final nonList = AppSettings.fromJson(const {'sharedDirs': 'not-a-list'});
      expect(nonList.sharedDirs, isEmpty);

      final mixed = AppSettings.fromJson(const {
        'sharedDirs': [1, '/a', true, '/b'],
      });
      expect(mixed.sharedDirs, ['/a', '/b']);

      // 非布尔值回落默认：autoStart 默认 false，telemetryShare/discoverable 默认 true。
      final dirtyBool = AppSettings.fromJson(const {
        'autoStart': 'yes',
        'telemetryShare': 0,
        'discoverable': 'x',
      });
      expect(dirtyBool.autoStart, isFalse);
      expect(dirtyBool.telemetryShare, isTrue);
      expect(dirtyBool.discoverable, isTrue);
    });

    test('配对请求往返一致', () {
      const pair = PairingRequest(
        requestId: 'pr-1',
        peerId: 'b',
        displayName: '我的手机',
        deviceType: DeviceType.android,
        createdAt: 1700000000000,
        status: PairingStatus.pending,
      );
      final restored = PairingRequest.fromJson(pair.toJson());
      expect(restored.peerId, pair.peerId);
      expect(restored.status, PairingStatus.pending);
    });

    test('设备信息与会话视图往返字段一致，可空字段缺失回落 null', () {
      const info = DeviceInfo(
        deviceId: 'dev-1',
        displayName: '电脑',
        type: DeviceType.windows,
        systemVersion: 'Windows 11',
      );
      final peer = PeerDevice(
        deviceId: 'dev-1',
        info: info,
        online: true,
        permissions: PermissionSet.defaults(),
        lastHeartbeatAt: 1700000000000,
        channel: ChannelMode.lan,
        address: '10.0.0.5:37022',
      );
      final restored = PeerDevice.fromJson(peer.toJson());
      expect(restored.deviceId, peer.deviceId);
      expect(restored.info.displayName, info.displayName);
      expect(restored.info.type, DeviceType.windows);
      expect(restored.online, true);
      expect(restored.lastHeartbeatAt, 1700000000000);
      expect(restored.channel, ChannelMode.lan);
      expect(restored.address, '10.0.0.5:37022');

      // 可空字段缺失时回落 null，通道枚举回落 unknown。
      final bare = PeerDevice.fromJson(const <String, dynamic>{
        'deviceId': 'dev-2',
        'online': false,
      });
      expect(bare.lastHeartbeatAt, isNull);
      expect(bare.address, isNull);
      expect(bare.channel, ChannelMode.unknown);
    });

    test('媒体会话 / 通知 / 剪贴板条目往返字段一致', () {
      const media = MediaState(
        playing: true,
        title: '曲目',
        artist: '作者',
        hasNext: true,
        hasPrevious: false,
        positionMs: 3000,
        durationMs: 210000,
        muted: false,
      );
      final m2 = MediaState.fromJson(media.toJson());
      expect(m2.title, '曲目');
      expect(m2.artist, '作者');
      expect(m2.positionMs, 3000);
      expect(m2.durationMs, 210000);
      expect(m2.muted, false);

      const note = DeviceNotification(
        timestamp: 1700000000000,
        deviceId: 'dev-1',
        appName: '微信',
        title: '消息',
        body: '你好',
        kind: NotificationKind.message,
      );
      final n2 = DeviceNotification.fromJson(note.toJson());
      expect(n2.appName, '微信');
      expect(n2.body, '你好');
      expect(n2.kind, NotificationKind.message);

      const clip = ClipboardEntry(
        timestamp: 1700000000001,
        deviceId: 'dev-1',
        kind: ClipboardKind.text,
        text: 'hello',
        preview: 'hel',
      );
      final c2 = ClipboardEntry.fromJson(clip.toJson());
      expect(c2.text, 'hello');
      expect(c2.imageRef, isNull);
      expect(c2.kind, ClipboardKind.text);
    });

    test('文件条目与整机摘要往返字段一致，可空字段回落 null', () {
      const file = FileEntry(
        name: 'a.pdf',
        path: '/docs/a.pdf',
        isDir: false,
        size: 2048,
        modifiedAt: 1700000000000,
        mimeType: 'application/pdf',
      );
      final f2 = FileEntry.fromJson(file.toJson());
      expect(f2.name, 'a.pdf');
      expect(f2.path, '/docs/a.pdf');
      expect(f2.size, 2048);
      expect(f2.modifiedAt, 1700000000000);
      expect(f2.mimeType, 'application/pdf');

      const summary = SystemSummary(
        uptimeMs: 3600000,
        loadAverage1m: 0.8,
        loadAverage5m: 0.5,
        activeConnections: 12,
      );
      final s2 = SystemSummary.fromJson(summary.toJson());
      expect(s2.uptimeMs, 3600000);
      expect(s2.loadAverage1m, 0.8);
      expect(s2.activeConnections, 12);

      final bare = SystemSummary.fromJson(const <String, dynamic>{});
      expect(bare.loadAverage1m, isNull);
      expect(bare.activeConnections, isNull);
    });

    test('历史序列往返一致', () {
      const series = HistorySeries(
        key: 'cpu.temperature',
        label: 'CPU 温度',
        unit: '°C',
        points: [
          HistoryPoint(timestamp: 1700000000000, value: 58),
          HistoryPoint(timestamp: 1700000010000, value: 61.5),
        ],
      );
      final restored = HistorySeries.fromJson(series.toJson());
      expect(restored.key, series.key);
      expect(restored.values, [58, 61.5]);
      expect(restored.points.length, 2);
    });

    test('剪贴板条目往返一致', () {
      const entry = ClipboardEntry(
        timestamp: 1700000000000,
        deviceId: 'd-1',
        kind: ClipboardKind.text,
        text: 'hello',
        preview: 'he…',
      );
      final restored = ClipboardEntry.fromJson(entry.toJson());
      expect(restored.kind, ClipboardKind.text);
      expect(restored.text, 'hello');
      expect(restored.preview, 'he…');
    });

    test('通知条目往返一致', () {
      const note = DeviceNotification(
        timestamp: 1700000000000,
        deviceId: 'd-1',
        appName: '消息',
        title: '新消息',
        body: '今晚七点',
        kind: NotificationKind.message,
      );
      final restored = DeviceNotification.fromJson(note.toJson());
      expect(restored.appName, '消息');
      expect(restored.kind, NotificationKind.message);
      expect(restored.body, '今晚七点');
    });

    test('显示器信息往返一致', () {
      const display = DisplayInfo(
        id: 'disp-1',
        name: '主显示器',
        widthPx: 1920,
        heightPx: 1080,
        primary: true,
        brightnessPercent: 80,
      );
      final restored = DisplayInfo.fromJson(display.toJson());
      expect(restored.name, '主显示器');
      expect(restored.primary, true);
      expect(restored.brightnessPercent, 80);
    });

    test('显示器亮度百分比越界钳到 0–100，缺失回落 null', () {
      final hi = DisplayInfo.fromJson(
          const {'id': 'd', 'name': 'x', 'brightnessPercent': 250});
      expect(hi.brightnessPercent, 100);

      final lo = DisplayInfo.fromJson(
          const {'id': 'd', 'name': 'x', 'brightnessPercent': -10});
      expect(lo.brightnessPercent, 0);

      final none = DisplayInfo.fromJson(const {'id': 'd', 'name': 'x'});
      expect(none.brightnessPercent, isNull);
    });

    test('显示器信息脏 JSON 回落：非串标识 / 负尺寸 / 非 bool 主屏', () {
      final d = DisplayInfo.fromJson(<String, dynamic>{
        'id': 1,
        'name': 2,
        'widthPx': -3,
        'heightPx': -4,
        'primary': 'yes',
      });

      expect(d.id, '');
      expect(d.name, '');
      expect(d.widthPx, 0);
      expect(d.heightPx, 0);
      expect(d.primary, isFalse);
    });

    test('快捷动作与组合键往返一致', () {
      const action = QuickAction(
        id: 'qa-1',
        label: '复制',
        kind: QuickActionKind.shortcut,
        shortcut: ShortcutChord(ctrl: true, key: 'c'),
        iconHint: 'copy',
      );
      expect(action.shortcut!.label, 'ctrl+c');
      final restored = QuickAction.fromJson(action.toJson());
      expect(restored.label, '复制');
      expect(restored.kind, QuickActionKind.shortcut);
      expect(restored.shortcut!.label, 'ctrl+c');
    });

    test('组合键多修饰键按固定顺序拼接 label', () {
      const chord = ShortcutChord(
          ctrl: true, meta: true, shift: true, alt: true, key: 'enter');
      expect(chord.label, 'ctrl+alt+shift+meta+enter');
    });

    test('组合键无修饰键时 label 仅为主键', () {
      const chord = ShortcutChord(key: 'enter');
      expect(chord.label, 'enter');
    });

    test('组合键独立往返全修饰键一致，脏主键回落空串', () {
      const chord = ShortcutChord(
        ctrl: true,
        alt: true,
        shift: true,
        meta: true,
        key: 'tab',
      );
      final restored = ShortcutChord.fromJson(chord.toJson());
      expect(restored.ctrl, isTrue);
      expect(restored.alt, isTrue);
      expect(restored.shift, isTrue);
      expect(restored.meta, isTrue);
      expect(restored.key, 'tab');
      expect(restored.label, 'ctrl+alt+shift+meta+tab');

      final bare = ShortcutChord.fromJson(const <String, dynamic>{
        'ctrl': 'yes',
        'key': 123,
      });
      expect(bare.ctrl, isFalse);
      expect(bare.key, '');
    });

    test('快捷动作脏 JSON：未知 kind 回落 shortcut，shortcut 非 Map 回落 null', () {
      final action = QuickAction.fromJson(const <String, dynamic>{
        'id': 42,
        'label': ['x'],
        'kind': 'bogus',
        'shortcut': 'not-a-map',
        'target': 7,
      });
      expect(action.id, '');
      expect(action.label, '');
      expect(action.kind, QuickActionKind.shortcut);
      expect(action.shortcut, isNull);
      expect(action.target, isNull);
    });

    test('快捷动作 copyWith 部分覆盖保留其余字段', () {
      const action = QuickAction(
        id: 'qa-1',
        label: '复制',
        kind: QuickActionKind.shortcut,
        target: 'x',
      );
      final updated = action.copyWith(label: '粘贴', target: 'y');
      expect(updated.id, 'qa-1');
      expect(updated.label, '粘贴');
      expect(updated.kind, QuickActionKind.shortcut);
      expect(updated.target, 'y');
    });

    test('媒体状态往返一致', () {
      const media = MediaState(
        playing: true,
        title: '夜曲',
        artist: '某人',
        hasNext: true,
        hasPrevious: false,
        positionMs: 12000,
        durationMs: 240000,
      );
      final restored = MediaState.fromJson(media.toJson());
      expect(restored.playing, true);
      expect(restored.title, '夜曲');
      expect(restored.hasNext, true);
      expect(restored.positionMs, 12000);
    });

    test('整机概览往返一致', () {
      const summary = SystemSummary(
        uptimeMs: 3600000,
        loadAverage1m: 0.8,
        loadAverage5m: 0.6,
        activeConnections: 12,
      );
      final restored = SystemSummary.fromJson(summary.toJson());
      expect(restored.uptimeMs, 3600000);
      expect(restored.loadAverage1m, 0.8);
      expect(restored.activeConnections, 12);
    });
  });

  group('新增命令与权限', () {
    test('媒体 / 会话 / 输入命令均有明确权限映射', () {
      for (final command in [
        DeviceCommand.mediaPlayPause,
        DeviceCommand.mediaNext,
        DeviceCommand.mediaPrevious,
        DeviceCommand.mediaStop,
        DeviceCommand.mediaMuteToggle,
        DeviceCommand.systemLock,
        DeviceCommand.systemLogoff,
        DeviceCommand.sendShortcut,
        DeviceCommand.runQuickAction,
        DeviceCommand.scheduleAction,
        DeviceCommand.clipboardPush,
        DeviceCommand.displaySwitch,
      ]) {
        expect(commandPermission.containsKey(command), true,
            reason: '$command 缺少权限映射');
      }
    });

    test('会话权限不含关机，锁屏注销独立成位', () {
      final grants = PermissionSet.defaults().grant(Permission.controlSession);
      expect(grants.canRun(DeviceCommand.systemLock), true);
      expect(grants.canRun(DeviceCommand.systemLogoff), true);
      expect(
          DeviceCommand.values.map((e) => e.name), isNot(contains('shutdown')));
    });

    test('默认基础档未授予对应权限时，全部控制命令均被拒绝', () {
      final grants = PermissionSet.defaults(); // 仅 viewTelemetry
      for (final command in DeviceCommand.values) {
        expect(grants.canRun(command), false, reason: '基础档不应放行 $command');
      }
    });

    test('命令权限映射缺失时拒绝放行，不回落基础权限', () {
      final grants = PermissionSet.defaults();
      // 判定口径：映射表查不到权限位的命令一律视为无权限；
      // 全枚举映射完整性由 validatePlatformCatalog 与首条用例锁定。
      final unregistered = DeviceCommand.values
          .where((c) => !commandPermission.containsKey(c))
          .toList();
      for (final command in unregistered) {
        expect(grants.canRun(command), false, reason: '$command 未登记映射，应默认拒绝');
      }
    });
  });

  group('配对码', () {
    test('生成结果为 6 位数字', () {
      for (var i = 0; i < 20; i++) {
        final code = PairingCode.generate();
        expect(RegExp(r'^\d{6}$').hasMatch(code), true);
      }
    });

    test('格式校验：6 位数字通过，其余拒绝', () {
      expect(PairingCode.isValid('048213'), true);
      expect(PairingCode.isValid('12345'), false);
      expect(PairingCode.isValid('1234567'), false);
      expect(PairingCode.isValid('abc123'), false);
      expect(PairingCode.isValid(' 048213 '), true);
    });
  });

  group('枚举安全解码', () {
    test('缺失或未知枚举名回落默认值，不抛异常', () {
      expect(
        decodeEnum(Permission.values, null, Permission.viewTelemetry),
        Permission.viewTelemetry,
      );
      expect(
        decodeEnum(
            Permission.values, 'not-a-permission', Permission.viewTelemetry),
        Permission.viewTelemetry,
      );
      expect(
        decodeEnum(
            Permission.values, 'readNotification', Permission.viewTelemetry),
        Permission.readNotification,
      );
    });

    test('权限集合反序列化过滤未知权限名', () {
      final set = PermissionSet.fromJson({
        'permissions': [
          'controlPhoneFlash',
          'bogus.permission',
          'readNotification'
        ],
      });
      expect(set.contains(Permission.controlPhoneFlash), true);
      expect(set.contains(Permission.readNotification), true);
      expect(set.values.length, 2);
    });

    test('能力声明反序列化过滤未知命令与角色', () {
      final cap = DeviceCapability.fromJson({
        'supportedMetrics': ['cpu.usage'],
        'supportedCommands': ['volumeSet', 'bogusCommand'],
        'peripheralRoles': ['camera', 'bogusRole'],
        'features': ['clipboard'],
      });
      expect(cap.supportsCommand(DeviceCommand.volumeSet), true);
      expect(cap.supportedCommands.length, 1);
      expect(cap.peripheralRoles.length, 1);
    });

    test('能力声明列表字段非 List 回落空，编码脏枚举被过滤', () {
      final cap = DeviceCapability.fromJson({
        'supportedMetrics': 'not-a-list',
        'supportedCommands': 99,
        'peripheralRoles': null,
        'features': 7,
        'supportedAudioEncodings': ['opus', 'bogus-audio'],
        'supportedVideoEncodings': ['h264', 'bogus-video'],
      });
      expect(cap.supportedMetrics, isEmpty);
      expect(cap.supportedCommands, isEmpty);
      expect(cap.peripheralRoles, isEmpty);
      expect(cap.features, isEmpty);
      expect(cap.supportedAudioEncodings, [AudioEncoding.opus]);
      expect(cap.supportedVideoEncodings, [VideoEncoding.h264]);
    });

    test('supportsCommand / supportsFeature 不包含时返回 false', () {
      const cap = DeviceCapability(
        supportedCommands: [DeviceCommand.ringPhone],
        features: ['fileBrowse'],
      );
      expect(cap.supportsCommand(DeviceCommand.volumeSet), false);
      expect(cap.supportsFeature('clipboard'), false);
    });

    test('媒体状态静音态往返序列化，旧数据缺字段回落 false', () {
      const state = MediaState(playing: true, muted: true, title: '曲目');
      final restored = MediaState.fromJson(state.toJson());
      expect(restored.muted, true);
      expect(restored.title, '曲目');

      final legacy = MediaState.fromJson({'playing': false});
      expect(legacy.muted, false);
    });

    test('未知蓝牙 / 通知 / 剪贴板 / 告警级别回落默认', () {
      final bt = BluetoothDevice.fromJson({'kind': 'nope', 'name': '耳机'});
      expect(bt.kind, BluetoothKind.unknown);

      final nt = DeviceNotification.fromJson({'kind': 'nope', 'title': 't'});
      expect(nt.kind, NotificationKind.other);

      final cb = ClipboardEntry.fromJson({'kind': 'nope', 'text': 'x'});
      expect(cb.kind, ClipboardKind.unknown);

      final ev = AlertEvent.fromJson({'level': 'nope', 'message': 'm'});
      expect(ev.level, AlertLevel.info);

      final dirtyEv = AlertEvent.fromJson(<String, dynamic>{
        'timestamp': -5,
        'deviceId': 1,
        'key': ['x'],
        'level': 'nope',
        'message': true,
        'value': 'not-a-number',
      });
      expect(dirtyEv.timestamp, 0);
      expect(dirtyEv.deviceId, '');
      expect(dirtyEv.key, '');
      expect(dirtyEv.level, AlertLevel.info);
      expect(dirtyEv.message, '');
      expect(dirtyEv.value, isNull);
    });
  });

  group('脏数据类型兜底', () {
    test('信封字段缺失 / 类型不符时回落默认值，不抛异常', () {
      final packet = Packet.fromJson(<String, dynamic>{
        'packetType': 123,
        'deviceId': 456,
        'timestamp': 'not-a-number',
        'payload': 789,
      });
      expect(packet.deviceId, '');
      expect(packet.timestamp, 0);
      expect(packet.payload, isEmpty);
      expect(packet.packetType, PacketType.heartbeat);
      expect(packet.requestId, '');
      expect(packet.signature, isNull);

      // 空信封全部回落默认，不抛异常。
      final empty = Packet.fromJson(const {});
      expect(empty.packetType, PacketType.heartbeat);
      expect(empty.deviceId, '');
      expect(empty.timestamp, 0);
      expect(empty.payload, isEmpty);
    });

    test('遥测信封过滤非 Map 指标项，数值缺失回落 0', () {
      final telemetry = TelemetryPacket.fromJson(<String, dynamic>{
        'deviceId': 7,
        'timestamp': 'x',
        'metrics': [
          {'key': 'cpu.usage', 'value': 55},
          'not-a-map',
          99,
        ],
      });
      expect(telemetry.deviceId, '');
      expect(telemetry.timestamp, 0);
      expect(telemetry.metrics.length, 1);
      expect(telemetry.metrics.first.key, 'cpu.usage');
    });

    test('遥测指标脏 JSON 回落：非串键 / 非数数值 / 非串单位标签回落默认', () {
      final m = TelemetryMetric.fromJson(<String, dynamic>{
        'key': 1,
        'value': 'hot',
        'unit': 2,
        'label': 3,
      });

      expect(m.key, '');
      expect(m.value, 0);
      expect(m.unit, isNull);
      expect(m.label, isNull);
    });

    test('对端设备身份缺失时兜底为未知设备', () {
      final peer = PeerDevice.fromJson(<String, dynamic>{
        'deviceId': 1,
        'online': 'yes',
      });
      expect(peer.deviceId, '');
      expect(peer.info.type, DeviceType.unknown);
      expect(peer.online, false);
    });

    test('PeerDevice 全脏 JSON 回落：未知通道 / 负心跳 / 非 Map 权限 / 非串地址', () {
      final peer = PeerDevice.fromJson(<String, dynamic>{
        'channel': 'bogus',
        'lastHeartbeatAt': -5,
        'permissions': [1, 2],
        'address': 789,
      });

      expect(peer.channel, ChannelMode.unknown);
      expect(peer.lastHeartbeatAt, isNull);
      expect(peer.permissions, PermissionSet.defaults());
      expect(peer.address, isNull);
    });

    test('文件条目字段缺失回落空串与默认值', () {
      final entry = FileEntry.fromJson(<String, dynamic>{
        'name': 1,
        'path': null,
      });
      expect(entry.name, '');
      expect(entry.path, '');
      expect(entry.isDir, false);
    });

    test('信封 / 配对请求 / 告警冷却负时间戳与负时长回落', () {
      final packet = Packet.fromJson(<String, dynamic>{'timestamp': -7});
      expect(packet.timestamp, 0);

      final pairing = PairingRequest.fromJson(<String, dynamic>{
        'createdAt': -12,
        'deviceType': 1,
      });
      expect(pairing.createdAt, 0);

      // 旧拼写 `createAt` 别名兼容：老端 / 桌面端历史互通仍可解码。
      final legacyPairing = PairingRequest.fromJson(<String, dynamic>{
        'createAt': 1700000000123,
      });
      expect(legacyPairing.createdAt, 1700000000123);

      // 新旧键同时存在时以 `createdAt` 为准。
      final bothPairing = PairingRequest.fromJson(<String, dynamic>{
        'createdAt': 111,
        'createAt': 222,
      });
      expect(bothPairing.createdAt, 111);

      final dirtyPairing = PairingRequest.fromJson(<String, dynamic>{
        'requestId': 1,
        'peerId': ['x'],
        'displayName': true,
        'deviceType': 'bogus',
        'status': 'bogus',
        'channelHint': 7,
      });
      expect(dirtyPairing.requestId, '');
      expect(dirtyPairing.peerId, '');
      expect(dirtyPairing.displayName, '');
      expect(dirtyPairing.deviceType, DeviceType.unknown);
      expect(dirtyPairing.status, PairingStatus.pending);
      expect(dirtyPairing.channelHint, 'unknown');

      final rule = AlertRule.fromJson(<String, dynamic>{
        'key': 'cpu',
        'cooldownMs': -5,
      });
      expect(rule.cooldownMs, 300000);
    });

    test('文件传输任务负字节归一，进度钳到 0–1', () {
      final task = FileTransferTask.fromJson(<String, dynamic>{
        'taskId': 't1',
        'name': 'a.bin',
        'remotePath': '/a.bin',
        'transferredBytes': -10,
        'totalBytes': -5,
      });
      expect(task.transferredBytes, 0);
      expect(task.totalBytes, 0);
      expect(task.progress, isNull);

      final half = FileTransferTask.fromJson(<String, dynamic>{
        'taskId': 't2',
        'name': 'b.bin',
        'remotePath': '/b.bin',
        'transferredBytes': 150,
        'totalBytes': 100,
      });
      expect(half.progress, 1.0);
    });

    test('文件传输任务脏 JSON 回落：非法方向/状态枚举、非串标识、负时间戳', () {
      final task = FileTransferTask.fromJson(<String, dynamic>{
        'taskId': 1,
        'name': 2,
        'remotePath': 3,
        'direction': 'bogus',
        'status': 'bogus',
        'error': 4,
        'startedAt': -2,
        'finishedAt': -1,
      });

      expect(task.taskId, '');
      expect(task.name, '');
      expect(task.remotePath, '');
      expect(task.direction, TransferDirection.download);
      expect(task.status, TransferStatus.queued);
      expect(task.error, isNull);
      expect(task.startedAt, isNull);
      expect(task.finishedAt, isNull);
    });

    test('文件条目负大小 / 负时间戳回落 null', () {
      final entry = FileEntry.fromJson(<String, dynamic>{
        'name': 'f',
        'path': '/f',
        'size': -3,
        'modifiedAt': -1,
      });
      expect(entry.size, isNull);
      expect(entry.modifiedAt, isNull);
    });

    test('剪贴板 / 通知负时间戳回落 0', () {
      final clip = ClipboardEntry.fromJson(<String, dynamic>{
        'timestamp': -999,
        'deviceId': 1,
      });
      expect(clip.timestamp, 0);

      final note = DeviceNotification.fromJson(<String, dynamic>{
        'timestamp': -5,
        'deviceId': 1,
        'appName': 1,
        'title': 2,
      });
      expect(note.timestamp, 0);
    });

    test('剪贴板 / 通知文本字段脏 JSON 回落：非串内容回落 null 或空串', () {
      final clip = ClipboardEntry.fromJson(<String, dynamic>{
        'text': 1,
        'imageRef': 2,
        'preview': 3,
      });
      expect(clip.text, isNull);
      expect(clip.imageRef, isNull);
      expect(clip.preview, isNull);

      final note = DeviceNotification.fromJson(<String, dynamic>{'body': 4});
      expect(note.body, '');
    });

    test('媒体播放位置 / 时长为负或非有限时回落 null', () {
      final media = MediaState.fromJson(<String, dynamic>{
        'positionMs': -400,
        'durationMs': double.nan,
      });
      expect(media.positionMs, isNull);
      expect(media.durationMs, isNull);
    });

    test('媒体状态脏 JSON 回落：非 bool 标志 / 非串标题歌手回落默认', () {
      final m = MediaState.fromJson(<String, dynamic>{
        'playing': 'yes',
        'hasNext': 'x',
        'hasPrevious': 'y',
        'muted': 'z',
        'title': 1,
        'artist': 2,
      });

      expect(m.playing, isFalse);
      expect(m.hasNext, isFalse);
      expect(m.hasPrevious, isFalse);
      expect(m.muted, isFalse);
      expect(m.title, isNull);
      expect(m.artist, isNull);
    });

    test('蓝牙电量与 CPU 占用钳到 0–100', () {
      final bt = BluetoothDevice.fromJson(<String, dynamic>{
        'name': 'h',
        'address': 'aa:bb',
        'batteryPercent': 250,
      });
      expect(bt.batteryPercent, 100);

      final proc = ProcessEntry.fromJson(<String, dynamic>{
        'name': 'p',
        'cpuPercent': 140,
        'memoryMb': -4,
      });
      expect(proc.cpuPercent, 100);
      expect(proc.memoryMb, 0);
    });

    test('蓝牙设备脏 JSON 回落：非串名称/地址、非 bool 连接态、非电量数值回落 null', () {
      final bt = BluetoothDevice.fromJson(<String, dynamic>{
        'name': 1,
        'address': 2,
        'connected': 'yes',
        'batteryPercent': 'hot',
      });

      expect(bt.name, '');
      expect(bt.address, '');
      expect(bt.connected, isFalse);
      expect(bt.batteryPercent, isNull);
    });

    test('系统摘要负活跃连接 / 负运行时长 / 非有限负载回落 null 或 0', () {
      final summary = SystemSummary.fromJson(<String, dynamic>{
        'activeConnections': -3,
        'uptimeMs': -2,
        'loadAverage1m': 'hot',
        'loadAverage5m': 1 / 0,
      });
      expect(summary.activeConnections, isNull);
      expect(summary.uptimeMs, 0);
      expect(summary.loadAverage1m, isNull);
      expect(summary.loadAverage5m, isNull);
    });
  });
  group('音频 / 视频规范协商', () {
    test('音频编码取交集，无交集回落 pcm16', () {
      expect(
        commonAudioEncoding({AudioEncoding.opus}, {AudioEncoding.opus}),
        AudioEncoding.opus,
      );
      expect(
        commonAudioEncoding({AudioEncoding.pcm16}, {AudioEncoding.aac}),
        AudioEncoding.pcm16,
      );
    });

    test('协商音频规范：采样率 / 声道取下限，缓冲取上限', () {
      final a = const AudioStreamSpec(
        sampleRate: 48000,
        channels: 2,
        targetBufferMs: 60,
      );
      final b = const AudioStreamSpec(
        sampleRate: 44100,
        channels: 1,
        targetBufferMs: 160,
      );
      final spec = negotiateAudioSpec(a, b);
      expect(spec.sampleRate, 44100);
      expect(spec.channels, 1);
      expect(spec.targetBufferMs, 160);
    });

    test('协商视频规范：分辨率 / 帧率 / 码率取下限', () {
      final a = const VideoStreamSpec(width: 1920, height: 1080, fps: 60);
      final b = const VideoStreamSpec(width: 1280, height: 720, fps: 30);
      final spec = negotiateVideoSpec(a, b);
      expect(spec.width, 1280);
      expect(spec.height, 720);
      expect(spec.fps, 30);
    });

    test('任一端规范为空时回落默认协商结果', () {
      final spec = negotiateAudioSpec(null, null);
      expect(spec.sampleRate, 44100);
      final video = negotiateVideoSpec(null, null);
      expect(video.fps, 30);
    });

    test('仅一端声明时保留已声明规格，不向下收敛到默认', () {
      const local = AudioStreamSpec(
        sampleRate: 48000,
        channels: 2,
        encoding: AudioEncoding.opus,
      );
      expect(negotiateAudioSpec(local, null), local);
      expect(negotiateAudioSpec(null, local), local);

      const localVideo = VideoStreamSpec(width: 1920, height: 1080, fps: 60);
      expect(negotiateVideoSpec(localVideo, null), localVideo);
      expect(negotiateVideoSpec(null, localVideo), localVideo);
    });

    test('音频按支持编码集合交集选编码，无交集回落 pcm16', () {
      const local = AudioStreamSpec(encoding: AudioEncoding.aac);
      const remote = AudioStreamSpec(encoding: AudioEncoding.pcm16);
      // 偏好序 opus 不在远端，aac 命中 → aac。
      final spec = negotiateAudioSpec(
        local,
        remote,
        localCodecs: {AudioEncoding.opus, AudioEncoding.aac},
        remoteCodecs: {AudioEncoding.aac, AudioEncoding.pcm16},
      );
      expect(spec.encoding, AudioEncoding.aac);
      expect(spec.isFallback, false, reason: '交集命中不应标记降级');

      // 集合无共同项 → 回落 pcm16。
      final none = negotiateAudioSpec(
        local,
        remote,
        localCodecs: {AudioEncoding.opus},
        remoteCodecs: {AudioEncoding.aac},
      );
      expect(none.encoding, AudioEncoding.pcm16);
      expect(none.isFallback, true, reason: '无交集回落基线应标记降级');
    });

    test('视频按支持编码集合交集选编码，无交集回落 h264', () {
      const local = VideoStreamSpec();
      const remote = VideoStreamSpec();
      final spec = negotiateVideoSpec(
        local,
        remote,
        localCodecs: {VideoEncoding.h264, VideoEncoding.h265},
        remoteCodecs: {VideoEncoding.h265, VideoEncoding.rawYuv},
      );
      expect(spec.encoding, VideoEncoding.h265);
      expect(spec.isFallback, false);

      // 两端编码集合完全无交集时回落基线 h264，并标记降级。
      expect(
        commonVideoEncoding({VideoEncoding.h265}, {VideoEncoding.rawYuv}),
        VideoEncoding.h264,
      );
      final none = negotiateVideoSpec(
        const VideoStreamSpec(),
        const VideoStreamSpec(),
        localCodecs: {VideoEncoding.h265},
        remoteCodecs: {VideoEncoding.rawYuv},
      );
      expect(none.encoding, VideoEncoding.h264);
      expect(none.isFallback, true);
    });

    test('编码集合缺省时回落单条规格编码做交集（旧行为兼容）', () {
      const local = AudioStreamSpec(encoding: AudioEncoding.opus);
      const remote = AudioStreamSpec(encoding: AudioEncoding.aac);
      expect(negotiateAudioSpec(local, remote).encoding, AudioEncoding.pcm16);
    });

    test('一端规格为空时，编码集合交集仍生效', () {
      const local = AudioStreamSpec(encoding: AudioEncoding.opus);
      final spec = negotiateAudioSpec(
        local,
        null,
        localCodecs: {AudioEncoding.opus, AudioEncoding.pcm16},
        remoteCodecs: {AudioEncoding.aac, AudioEncoding.pcm16},
      );
      expect(spec.encoding, AudioEncoding.pcm16);
    });
  });

  group('链路质量采样模型', () {
    test('序列化往返一致，脏数据被 clamp', () {
      const q = StreamQualityStats(
        fps: 30,
        bytesPerSec: 120000,
        jitterMs: 12,
        packetLoss: 0.02,
        rttMs: 40,
        bufferDepthMs: 120,
        batteryPct: 80,
      );
      final restored = StreamQualityStats.fromJson(q.toJson());
      expect(restored.fps, 30);
      expect(restored.packetLoss, closeTo(0.02, 1e-9));
      expect(restored.batteryPct, 80);
      expect(restored.grade, 'fair');

      final dirty = StreamQualityStats.fromJson(const {
        'packetLoss': 3,
        'fps': -5,
        'jitterMs': -100,
        'batteryPct': 200,
      });
      expect(dirty.packetLoss, 1);
      expect(dirty.fps, 0);
      expect(dirty.jitterMs, 0);
      expect(dirty.batteryPct, 100);
    });

    test('会话质量字段 JSON 往返一致', () {
      const session = PeripheralStreamSession(
        sessionId: 'q-1',
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        quality: StreamQualityStats(fps: 25, jitterMs: 20),
        reconnectAttempts: 2,
      );
      final restored = PeripheralStreamSession.fromJson(session.toJson());
      expect(restored.quality?.fps, 25);
      expect(restored.reconnectAttempts, 2);
    });

    test('质量分级 good/fair/poor 按丢包与抖动阈值取最高档', () {
      expect(
          const StreamQualityStats(packetLoss: 0, jitterMs: 0).grade, 'good');
      // 丢包落在 fair 区间。
      expect(const StreamQualityStats(packetLoss: 0.02, jitterMs: 0).grade,
          'fair');
      // 抖动落在 fair 区间。
      expect(
          const StreamQualityStats(packetLoss: 0, jitterMs: 50).grade, 'fair');
      // 丢包达 poor 阈值。
      expect(const StreamQualityStats(packetLoss: 0.06, jitterMs: 0).grade,
          'poor');
      // 抖动达 poor 阈值。
      expect(
          const StreamQualityStats(packetLoss: 0, jitterMs: 90).grade, 'poor');
    });

    test('规格派生 getter：每采样字节数与总像素', () {
      expect(const AudioStreamSpec(bitDepth: 16).bytesPerSample, 2);
      expect(const AudioStreamSpec(bitDepth: 8).bytesPerSample, 1);
      expect(
          const VideoStreamSpec(width: 1920, height: 1080).pixels, 1920 * 1080);
    });

    test('音频协商：采样率/声道/位宽取保守下限，缓冲取上限，编码无交集回落', () {
      const local = AudioStreamSpec(
          sampleRate: 48000,
          channels: 2,
          bitDepth: 16,
          encoding: AudioEncoding.opus,
          targetBufferMs: 80);
      const remote = AudioStreamSpec(
          sampleRate: 44100,
          channels: 1,
          bitDepth: 24,
          encoding: AudioEncoding.aac,
          targetBufferMs: 160);

      final agreed = negotiateAudioSpec(local, remote);
      expect(agreed.sampleRate, 44100);
      expect(agreed.channels, 1);
      expect(agreed.bitDepth, 16);
      expect(agreed.targetBufferMs, 160);
      expect(agreed.encoding, AudioEncoding.pcm16);
      expect(agreed.isFallback, true);
    });

    test('音频协商：编码集合有交集按优先级取共同编码，非降级', () {
      const local = AudioStreamSpec(encoding: AudioEncoding.opus);
      const remote = AudioStreamSpec(encoding: AudioEncoding.aac);

      final agreed = negotiateAudioSpec(
        local,
        remote,
        localCodecs: {AudioEncoding.opus, AudioEncoding.pcm16},
        remoteCodecs: {AudioEncoding.aac, AudioEncoding.pcm16},
      );
      expect(agreed.encoding, AudioEncoding.pcm16);
      expect(agreed.isFallback, false);
    });

    test('音频协商：编码集合无交集标记降级并回落基线', () {
      final agreed = negotiateAudioSpec(
        const AudioStreamSpec(),
        const AudioStreamSpec(),
        localCodecs: {AudioEncoding.opus},
        remoteCodecs: {AudioEncoding.aac},
      );
      expect(agreed.encoding, AudioEncoding.pcm16);
      expect(agreed.isFallback, true);
    });

    test('音频协商：一端缺省保留另一端规范，两端缺省回落默认规格', () {
      const local = AudioStreamSpec(
          sampleRate: 48000, encoding: AudioEncoding.opus, channels: 2);
      final oneSided = negotiateAudioSpec(local, null);
      expect(oneSided.sampleRate, 48000);
      expect(oneSided.channels, 2);
      expect(oneSided.encoding, AudioEncoding.opus);
      expect(oneSided.isFallback, false);

      final bothNull = negotiateAudioSpec(null, null);
      expect(bothNull.encoding, AudioEncoding.pcm16);
    });

    test('视频协商：分辨率/帧率/码率取保守下限，编码无交集回落', () {
      const local = VideoStreamSpec(
          width: 1920,
          height: 1080,
          fps: 30,
          encoding: VideoEncoding.h265,
          bitrateKbps: 2000);
      const remote = VideoStreamSpec(
          width: 1280,
          height: 720,
          fps: 24,
          encoding: VideoEncoding.h264,
          bitrateKbps: 1000);

      final agreed = negotiateVideoSpec(local, remote);
      expect(agreed.width, 1280);
      expect(agreed.height, 720);
      expect(agreed.fps, 24);
      expect(agreed.bitrateKbps, 1000);
      expect(agreed.encoding, VideoEncoding.h264);
      expect(agreed.isFallback, true);
    });

    test('视频协商：编码集合有交集取共同编码，一端缺省保留另一端', () {
      const local = VideoStreamSpec(encoding: VideoEncoding.h265);
      const remote = VideoStreamSpec(encoding: VideoEncoding.h264);

      final agreed = negotiateVideoSpec(
        local,
        remote,
        localCodecs: {VideoEncoding.h265, VideoEncoding.h264},
        remoteCodecs: {VideoEncoding.h264},
      );
      expect(agreed.encoding, VideoEncoding.h264);
      expect(agreed.isFallback, false);

      final oneSided = negotiateVideoSpec(null, remote);
      expect(oneSided.width, 1280);
      expect(oneSided.encoding, VideoEncoding.h264);
    });
  });

  group('外设方向与会话状态', () {
    test('角色默认方向：喇叭/副屏为 sink，其余为 source', () {
      expect(defaultDirectionFor(PeripheralRole.speaker),
          PeripheralStreamDirection.sink);
      expect(defaultDirectionFor(PeripheralRole.extendedScreen),
          PeripheralStreamDirection.sink);
      expect(defaultDirectionFor(PeripheralRole.camera),
          PeripheralStreamDirection.source);
      expect(defaultDirectionFor(PeripheralRole.microphone),
          PeripheralStreamDirection.source);
      expect(defaultDirectionFor(PeripheralRole.radio),
          PeripheralStreamDirection.source);
    });

    test('isActive / isPending 由会话状态与接纳决策派生', () {
      const active = PeripheralStreamSession(
        sessionId: 's1',
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        state: PeripheralStreamState.active,
      );
      expect(active.isActive, true);
      expect(active.isPending, false);

      const pending = PeripheralStreamSession(
        sessionId: 's2',
        role: PeripheralRole.microphone,
        direction: PeripheralStreamDirection.source,
        consent: PeripheralConsent.pending,
      );
      expect(pending.isActive, false);
      expect(pending.isPending, true);
    });

    test('copyWith 不传保留原值，显式传 null 清空质量与断线时间', () {
      final base = PeripheralStreamSession(
        sessionId: 's3',
        role: PeripheralRole.camera,
        direction: PeripheralStreamDirection.source,
        quality: const StreamQualityStats(fps: 30),
        lastDisconnectedAt: 1700000000000,
      );

      // 不传 quality / lastDisconnectedAt：保留原值。
      final kept = base.copyWith(reconnectAttempts: 3);
      expect(kept.quality?.fps, 30);
      expect(kept.lastDisconnectedAt, 1700000000000);
      expect(kept.reconnectAttempts, 3);

      // 显式传 null：清空对应字段。
      final cleared = base.copyWith(quality: null, lastDisconnectedAt: null);
      expect(cleared.quality, isNull);
      expect(cleared.lastDisconnectedAt, isNull);
    });
  });

  group('配对锁定守卫', () {
    test('达到阈值失败后锁定，超时前不可尝试', () {
      var t = 1000;
      final g = PairingGuard(
          maxAttempts: 3, lockout: const Duration(minutes: 2), now: () => t);
      g.recordFailure();
      g.recordFailure();
      expect(g.canAttempt, true);
      g.recordFailure();
      expect(g.isLocked, true);
      expect(g.canAttempt, false);
      expect(g.remainingLockout, isNotNull);
    });

    test('成功清空计数；锁定超时后可重试', () {
      var t = 1000;
      final g = PairingGuard(
          maxAttempts: 2, lockout: const Duration(seconds: 30), now: () => t);
      g.recordFailure();
      g.recordSuccess();
      expect(g.failures, 0);
      g.recordFailure();
      g.recordFailure();
      expect(g.isLocked, true);
      t += 31000;
      expect(g.isLocked, false);
    });

    test('maxAttempts 0 / 负值归一为 1，首次失败即锁定', () {
      for (final bad in [0, -3]) {
        final g = PairingGuard(maxAttempts: bad, now: () => 1000);
        expect(g.failures, 0);
        g.recordFailure();
        expect(g.isLocked, true, reason: 'maxAttempts=$bad 应归一为 1');
      }
    });

    test('lockout 负值归一为零时长，锁定后立即过期', () {
      var t = 1000;
      final g = PairingGuard(
          maxAttempts: 1,
          lockout: const Duration(milliseconds: -50),
          now: () => t);
      g.recordFailure();
      expect(g.isLocked, false);
      expect(g.remainingLockout, isNull);
    });

    test('reset 提前解锁并清空计数', () {
      var t = 1000;
      final g = PairingGuard(maxAttempts: 2, now: () => t);
      g.recordFailure();
      g.recordFailure();
      expect(g.isLocked, true);
      g.reset();
      expect(g.isLocked, false);
      expect(g.failures, 0);
      expect(g.canAttempt, true);
    });

    test('锁定窗口内 remainingLockout 返回剩余毫秒', () {
      var t = 1000;
      final g = PairingGuard(
          maxAttempts: 1, lockout: const Duration(seconds: 30), now: () => t);
      g.recordFailure();
      t += 5000;
      expect(g.remainingLockout, const Duration(seconds: 25));
    });

    test('主动 lock 立即进入锁定窗口，无需累计失败', () {
      var t = 1000;
      final g = PairingGuard(
          maxAttempts: 5, lockout: const Duration(seconds: 30), now: () => t);
      expect(g.isLocked, false);

      g.lock();
      expect(g.isLocked, true);
      expect(g.canAttempt, false);
      expect(g.remainingLockout, const Duration(seconds: 30));
    });
  });

  group('配对扫码载荷', () {
    test('编码解码往返一致', () {
      const p = PairingPayload(
          peerId: 'dev-1', code: '048213', endpoint: '192.168.1.5:37022');
      final restored = PairingPayload.decode(p.encode());
      expect(restored, p);
    });

    test('无直连地址时 endpoint 为 null，往返一致', () {
      const p = PairingPayload(peerId: 'dev-1', code: '048213');
      final restored = PairingPayload.decode(p.encode());
      expect(restored, p);
      expect(restored?.endpoint, isNull);
    });

    test('脏数据 / 非法配对码返回 null', () {
      expect(PairingPayload.decode('https://example.com'), isNull);
      expect(PairingPayload.decode('dm-mesh://pair?peer=x&code=12'), isNull);
      expect(PairingPayload.decode(''), isNull);
      // host 段不符、缺 peer、缺 code 均回落 null。
      expect(
          PairingPayload.decode('dm-mesh://other?peer=x&code=123456'), isNull);
      expect(PairingPayload.decode('dm-mesh://pair?code=123456'), isNull);
      expect(PairingPayload.decode('dm-mesh://pair?peer=x'), isNull);
    });
  });

  group('音视频规范序列化往返', () {
    test('音频 / 视频 isFallback 经 JSON 往返保持', () {
      const audio =
          AudioStreamSpec(encoding: AudioEncoding.pcm16, isFallback: true);
      final audioBack = AudioStreamSpec.fromJson(audio.toJson());
      expect(audioBack, audio);
      expect(audioBack.isFallback, isTrue);

      const video =
          VideoStreamSpec(encoding: VideoEncoding.h264, isFallback: true);
      final videoBack = VideoStreamSpec.fromJson(video.toJson());
      expect(videoBack, video);
      expect(videoBack.isFallback, isTrue);
    });

    test('缺省 isFallback 回落 false，脏数据不置真', () {
      final audio = AudioStreamSpec.fromJson(const {'encoding': 'pcm16'});
      expect(audio.isFallback, isFalse);
      final video = VideoStreamSpec.fromJson(const {'encoding': 'h264'});
      expect(video.isFallback, isFalse);
    });

    test('非法编码回落默认，数值越界按 clamp 收口', () {
      final audio = AudioStreamSpec.fromJson(const {
        'encoding': 'bogus',
        'sampleRate': 1,
        'channels': 9,
        'bitDepth': 1,
      });
      expect(audio.encoding, AudioEncoding.pcm16);
      expect(audio.sampleRate, 8000);
      expect(audio.channels, 2);
      expect(audio.bitDepth, 8);

      final video = VideoStreamSpec.fromJson(const {
        'encoding': 'bogus',
        'width': 1,
        'height': 1,
        'fps': 500,
      });
      expect(video.encoding, VideoEncoding.h264);
      expect(video.width, 16);
      expect(video.height, 16);
      expect(video.fps, 120);
    });
  });

  group('设备信息往返与兜底', () {
    test('DeviceInfo 往返字段一致', () {
      const info = DeviceInfo(
        deviceId: 'd-1',
        displayName: '我的手机',
        type: DeviceType.android,
        systemVersion: 'Android 14',
      );
      final restored = DeviceInfo.fromJson(info.toJson());
      expect(restored.deviceId, 'd-1');
      expect(restored.displayName, '我的手机');
      expect(restored.type, DeviceType.android);
      expect(restored.systemVersion, 'Android 14');
    });

    test('DeviceInfo 脏 JSON 缺字段回落空串与 unknown', () {
      final info = DeviceInfo.fromJson(<String, dynamic>{'type': 'bogus'});
      expect(info.deviceId, '');
      expect(info.displayName, '');
      expect(info.type, DeviceType.unknown);
      expect(info.systemVersion, '');
    });
  });

  group('连接诊断健康判定', () {
    DiagnosticIssue issue(String code, DiagnosticSeverity s) =>
        DiagnosticIssue(code: code, message: code, severity: s);

    test('在线且有控制通道、无 error 级视为健康', () {
      const d = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: true,
        channel: ChannelMode.lan,
        hasControlChannel: true,
        lastError: null,
        issues: [
          DiagnosticIssue(
              code: 'info', message: 'ok', severity: DiagnosticSeverity.info),
        ],
      );
      expect(d.isHealthy, true);
      expect(d.worstSeverity, DiagnosticSeverity.info);
    });

    test('离线 / 无控制通道 / 存在 error 级均不健康', () {
      final offline = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: false,
        channel: ChannelMode.lan,
        hasControlChannel: true,
        lastError: null,
        issues: const [],
      );
      expect(offline.isHealthy, false);

      final noChannel = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: true,
        channel: ChannelMode.relay,
        hasControlChannel: false,
        lastError: null,
        issues: const [],
      );
      expect(noChannel.isHealthy, false);

      final hasError = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: true,
        channel: ChannelMode.lan,
        hasControlChannel: true,
        lastError: 'E1',
        issues: [issue('e', DiagnosticSeverity.error)],
      );
      expect(hasError.isHealthy, false);
    });

    test('worstSeverity 空问题为 ok，多级别取最高', () {
      expect(
        const ConnectionDiagnostics(
          peerId: 'p1',
          peerSeen: false,
          peerOnline: false,
          channel: ChannelMode.unknown,
          hasControlChannel: false,
          lastError: null,
          issues: [],
        ).worstSeverity,
        DiagnosticSeverity.ok,
      );

      final mixed = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: true,
        channel: ChannelMode.lan,
        hasControlChannel: true,
        lastError: null,
        issues: [
          issue('i', DiagnosticSeverity.info),
          issue('w', DiagnosticSeverity.warn),
          issue('e', DiagnosticSeverity.error),
        ],
      );
      expect(mixed.worstSeverity, DiagnosticSeverity.error);

      final warnOnly = ConnectionDiagnostics(
        peerId: 'p1',
        peerSeen: true,
        peerOnline: true,
        channel: ChannelMode.lan,
        hasControlChannel: true,
        lastError: null,
        issues: [issue('w', DiagnosticSeverity.warn)],
      );
      expect(warnOnly.worstSeverity, DiagnosticSeverity.warn);
    });

    test('DiagnosticIssue 等值与 hashCode；脏 JSON 回落默认', () {
      const a = DiagnosticIssue(
          code: 'c', message: 'm', severity: DiagnosticSeverity.warn);
      const b = DiagnosticIssue(
          code: 'c', message: 'm', severity: DiagnosticSeverity.warn);
      expect(a == b, true);
      expect(a.hashCode, b.hashCode);

      final dirty = DiagnosticIssue.fromJson(const {'severity': 'bogus'});
      expect(dirty.severity, DiagnosticSeverity.info);
      expect(dirty.code, '');
      expect(dirty.message, '');
    });

    test('ConnectionDiagnostics 脏 issues 类型不抛异常，回落空列表', () {
      final dirty = ConnectionDiagnostics.fromJson(const {
        'peerId': 'p',
        'issues': 'not-a-list',
      });
      expect(dirty.issues, isEmpty);

      final mixed = ConnectionDiagnostics.fromJson(const {
        'peerId': 'p',
        'issues': [
          {'code': 'ok', 'message': 'm', 'severity': 'error'},
          'not-a-map',
          123,
        ],
      });
      expect(mixed.issues, hasLength(1));
      expect(mixed.issues.single.code, 'ok');
    });

    test('ConnectionDiagnostics 脏布尔/字符串字段回落默认，不抛异常', () {
      final dirty = ConnectionDiagnostics.fromJson(const {
        'peerId': 42,
        'peerSeen': 1,
        'peerOnline': 'yes',
        'hasControlChannel': 0,
        'lastError': 123,
        'channel': 7,
      });
      expect(dirty.peerId, '');
      expect(dirty.peerSeen, false);
      expect(dirty.peerOnline, false);
      expect(dirty.hasControlChannel, false);
      expect(dirty.lastError, isNull);
      expect(dirty.channel, ChannelMode.unknown);

      final issueDirty = DiagnosticIssue.fromJson(const {
        'code': 9,
        'message': 8,
        'severity': 5,
      });
      expect(issueDirty.code, '');
      expect(issueDirty.message, '');
      expect(issueDirty.severity, DiagnosticSeverity.info);
    });

    test('解码 helper：NaN/Infinity/负值/非类型回落 fallback，百分比钳 0–100', () {
      expect(asNumOr(double.nan, 7), 7);
      expect(asNumOr(double.infinity, 7), 7);
      expect(asNumOr(3.5, 7), 3.5);

      expect(asNonNegativeInt(-5, 3), 3);
      expect(asNonNegativeInt(double.nan, 3), 3);
      expect(asNonNegativeInt(12, 3), 12);
      expect(asNullableNonNegativeInt(-5), isNull);

      expect(asBoolOr(1, false), false);
      expect(asBoolOr(true, false), true);

      expect(asPercent(150, 50), 100);
      expect(asPercent(-20, 50), 0);
      expect(asNullablePercent(double.nan), isNull);

      expect(decodeEnumOrNull(Permission.values, 'nope'), isNull);
      expect(decodeEnumOrNull(Permission.values, null), isNull);
    });
  });

  group('历史样本模型', () {
    test('HistoryPoint 往返一致：时间戳 / 数值', () {
      const point = HistoryPoint(timestamp: 1700000000123, value: 42.5);
      final restored = HistoryPoint.fromJson(point.toJson());

      expect(restored.timestamp, 1700000000123);
      expect(restored.value, 42.5);
    });

    test('HistorySeries 往返保留键 / 标签 / 单位与点序列，values 对齐', () {
      const series = HistorySeries(
        key: 'cpu.usage',
        label: 'CPU',
        unit: '%',
        points: [
          HistoryPoint(timestamp: 1000, value: 30),
          HistoryPoint(timestamp: 2000, value: 55.5),
        ],
      );
      final restored = HistorySeries.fromJson(series.toJson());

      expect(restored.key, 'cpu.usage');
      expect(restored.label, 'CPU');
      expect(restored.unit, '%');
      expect(restored.points.length, 2);
      expect(restored.values, [30, 55.5]);
    });

    test('HistoryPoint 脏时间戳 / 数值回落默认，不抛异常', () {
      final dirty = HistoryPoint.fromJson(const {
        'timestamp': -7,
        'value': 'not-a-number',
      });
      expect(dirty.timestamp, 0);
      expect(dirty.value, 0);

      final missing = HistoryPoint.fromJson(const {});
      expect(missing.timestamp, 0);
      expect(missing.value, 0);
    });

    test('HistorySeries 脏字符串 / 非列表 points 回落默认并过滤脏条目', () {
      final dirty = HistorySeries.fromJson(const {
        'key': 123,
        'label': true,
        'unit': ['x'],
        'points': 'not-a-list',
      });
      expect(dirty.key, '');
      expect(dirty.label, isNull);
      expect(dirty.unit, isNull);
      expect(dirty.points, isEmpty);

      final mixed = HistorySeries.fromJson(const {
        'key': 'battery.level',
        'points': [
          {'timestamp': 1000, 'value': 80},
          'dirty-entry',
          42,
        ],
      });
      expect(mixed.points.length, 1);
      expect(mixed.values, [80]);
    });
  });
}
