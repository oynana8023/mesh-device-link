import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';
import 'desktop_sensor_collector.dart';

/// DeviceMesh Windows 客户端入口。
///
/// 本机读数经 MethodChannel 对接 Windows 原生侧车；原生侧尚未实现的指标
/// 由采集器返回空态，不编造。同网设备经局域网广播自动发现，跨网互联可在
/// 设置页配置中继 / 信令服务地址。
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
      localizationsDelegates: appLocalizationDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      locale: localeFromStorage(settings.language),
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
    'displayName': 'Windows 电脑',
    'type': 'windows',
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

    final localCollector = DesktopSensorCollector();
    // 桌面端双向定位：既作为控制端下发命令，也作为被控端执行本机命令。
    // 可执行命令仅按 Windows 侧车真实落地情况声明；未落地命令不进入对端可用入口。
    final capability = DeviceCapability(
      supportedMetrics: localCollector.supportedKeys(),
      supportedCommands: desktopImplementedCommands.toList(),
      features: const [],
      // 仅声明通道直传可用的裸帧兜底编码；压缩编码待侧车编码器落地后再补。
      supportedAudioEncodings: baselineAudioEncodings.toList(),
      supportedVideoEncodings: baselineVideoEncodings.toList(),
      // 外设复用角色：待原生采集 / 播放（WASAPI loopback / 桌面捕获 / 虚拟设备）
      // 落地后在此声明本机支持的角色；未落地前保持空，卡片禁用，不造假可用。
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
      platform: AppPlatformKind.desktop,
      // 通道未注册原生侧车时，采集器兜底返回空态；真实读数待 Windows 原生实现。
      localCollector: localCollector,
      relay: relay,
      lan: lan,
      channel: channel,
      capability: capability,
      // 被控命令经同一 MethodChannel 交 Windows 侧车；未实现命令回执 unsupported。
      platformBridge: const MethodChannel('com.devicemesh/control'),
      localDisplayName: 'Windows 电脑',
      localType: DeviceType.windows,
      settings: settings,
      settingsStore: widget.settingsStore,
    );

    _repo.installGlobalErrorReporting();
    _repo.startLocalPolling();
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
      appTitle: 'DeviceMesh · Windows',
    );
  }
}
