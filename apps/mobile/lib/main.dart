import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

import 'android_sensor_collector.dart';

/// DeviceMesh Android 客户端入口。
///
/// 本机读数由 [AndroidSensorCollector] 经原生通道采集；同网设备经局域网
/// 广播自动发现，跨网互联可在设置页配置中继 / 信令服务地址。未配置中继
/// 时仅走局域网发现与本机真实状态，不回填演示数据。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsStore = const SettingsStore();
  final settings = await settingsStore.load();
  final deviceId = await settingsStore.loadDeviceId();
  runApp(DeviceMeshApp(
    settings: settings,
    settingsStore: settingsStore,
    deviceId: deviceId,
  ));
}

class DeviceMeshApp extends StatelessWidget {
  final AppSettings settings;
  final SettingsStore settingsStore;
  final String deviceId;

  const DeviceMeshApp({
    super.key,
    required this.settings,
    required this.settingsStore,
    required this.deviceId,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DeviceMesh',
      theme: DSTheme.light(),
      darkTheme: DSTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomePage(
        settings: settings,
        settingsStore: settingsStore,
        deviceId: deviceId,
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  final AppSettings settings;
  final SettingsStore settingsStore;
  final String deviceId;

  const HomePage({
    super.key,
    required this.settings,
    required this.settingsStore,
    required this.deviceId,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final MeshRepository _repo;

  late final String _deviceId = widget.deviceId;

  late final Map<String, dynamic> _localInfo = {
    'displayName': 'Android 手机',
    'type': 'android',
  };

  @override
  void initState() {
    super.initState();
    final settings = widget.settings;

    final relay = settings.relayBaseUrl.isEmpty
        ? null
        : RelayClient(
            baseUrl: settings.relayBaseUrl,
            deviceId: _deviceId,
            info: _localInfo,
            token: settings.relayToken.isEmpty ? null : settings.relayToken,
          );

    final lan = LanDiscovery(
      deviceId: _deviceId,
      info: _localInfo,
      announceEnabled: settings.discoverable,
    );

    final localCollector = AndroidSensorCollector();
    // 仅声明原生侧已真实落地的命令，未落地命令不进入对端可用入口。
    final capability = DeviceCapability(
      supportedMetrics: localCollector.supportedKeys(),
      supportedCommands: const [
        DeviceCommand.volumeSet,
        DeviceCommand.displayBrightnessSet,
        DeviceCommand.flashlightToggle,
        DeviceCommand.ringPhone,
        DeviceCommand.mediaNext,
        DeviceCommand.mediaPrevious,
        DeviceCommand.mediaPlayPause,
        DeviceCommand.mediaStop,
        DeviceCommand.mediaMuteToggle,
      ],
      features: const ['telemetry', 'bluetooth'],
      // 仅声明通道直传可用的裸帧兜底编码；Opus/AAC、H.264/H.265 等压缩编码
      // 待侧车编码器落地后再补，未就绪不声明。
      supportedAudioEncodings: const [AudioEncoding.pcm16],
      supportedVideoEncodings: const [VideoEncoding.rawYuv],
      // 外设复用角色：待原生采集 / 播放（AudioRecord / AudioTrack / CameraX /
      // 虚拟设备）落地后在此声明本机支持的角色；未落地前保持空，卡片禁用，
      // 不把未接通的外设暴露为可用入口。
      peripheralRoles: const [],
    );
    final channel = relay == null
        ? null
        : RelayChannel(
            deviceId: _deviceId,
            capability: capability,
            sender: (peerId, kind, payload) =>
                relay.sendSignal(to: peerId, kind: kind, payload: payload),
          );

    _repo = MeshRepository(
      localDeviceId: _deviceId,
      platform: AppPlatformKind.mobile,
      localCollector: localCollector,
      relay: relay,
      lan: lan,
      channel: channel,
      capability: capability,
      localDisplayName: 'Android 手机',
      localType: DeviceType.android,
      settings: settings,
      settingsStore: widget.settingsStore,
      platformBridge: const MethodChannel('com.devicemesh/control'),
    );

    _repo.startLocalPolling();
    // 同网段自动发现，无需手动填写 IP。
    _repo.startLanDiscovery();
    // 常驻局域网 TCP 监听，接受同网段对端主动连入；中继配置时出站仍走中继。
    _repo.startDirectServer();
    if (relay != null) {
      _repo.startRelayDiscovery();
    }
  }

  @override
  void dispose() {
    _repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MeshHomeScaffold(
      repository: _repo,
      appTitle: 'DeviceMesh · Android',
    );
  }
}
