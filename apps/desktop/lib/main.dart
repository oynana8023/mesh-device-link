import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

/// DeviceMesh Windows 客户端入口。
///
/// Windows 原生侧车尚未实现，本机读数分区保持空态；同网设备经局域网
/// 广播自动发现，跨网互联可在设置页配置中继 / 信令服务地址。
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

    _repo = MeshRepository(
      localDeviceId: _deviceId,
      platform: AppPlatformKind.desktop,
      // Windows 侧车未实现：不注入采集器，本机分区为真实空态。
      localCollector: null,
      relay: relay,
      lan: lan,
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
