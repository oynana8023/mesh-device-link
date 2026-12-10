import 'package:material_ui/material_ui.dart';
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
  final settings = await const SettingsStore().load();
  runApp(DeviceMeshApp(settings: settings));
}

class DeviceMeshApp extends StatelessWidget {
  final AppSettings settings;

  const DeviceMeshApp({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DeviceMesh',
      theme: DSTheme.light(),
      darkTheme: DSTheme.dark(),
      themeMode: ThemeMode.system,
      home: HomePage(settings: settings),
    );
  }
}

class HomePage extends StatefulWidget {
  final AppSettings settings;

  const HomePage({super.key, required this.settings});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final MeshRepository _repo;

  static const String _deviceId = 'pc-local';

  static const Map<String, dynamic> _localInfo = {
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
          );

    final lan = LanDiscovery(deviceId: _deviceId, info: _localInfo);

    final localCollector = DesktopSensorCollector();
    final capability = DeviceCapability(
      supportedMetrics: localCollector.supportedKeys(),
      // Windows 原生侧车尚未落地：暂不声明可执行命令。
      supportedCommands: const [],
      features: const [],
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
      localDisplayName: 'Windows 电脑',
      localType: DeviceType.windows,
      settings: settings,
      settingsStore: const SettingsStore(),
    );

    // 同网段自动发现，无需手动填写 IP。
    _repo.startLanDiscovery();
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
