import 'package:material_ui/material_ui.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_ui/ds_ui.dart';

/// DeviceMesh Windows 客户端入口。
///
/// Windows 原生侧车尚未实现，本机读数分区保持空态；对端设备与信令经
/// 中继（[RelayClient]）发现。接入侧车后在此注入对应 [SensorCollector]。
void main() => runApp(const DeviceMeshApp());

class DeviceMeshApp extends StatelessWidget {
  const DeviceMeshApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DeviceMesh',
      theme: DSTheme.light(),
      darkTheme: DSTheme.dark(),
      themeMode: ThemeMode.system,
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final MeshRepository _repo;

  /// 中继服务地址；留空表示不接入中继。
  static const String _relayBaseUrl = '';

  @override
  void initState() {
    super.initState();
    final relay = _relayBaseUrl.isEmpty
        ? null
        : RelayClient(
            baseUrl: _relayBaseUrl,
            deviceId: 'pc-local',
            info: const <String, dynamic>{
              'displayName': 'Windows 电脑',
              'type': 'windows',
            },
          );

    _repo = MeshRepository(
      localDeviceId: 'pc-local',
      platform: AppPlatformKind.desktop,
      // Windows 侧车未实现：不注入采集器，本机分区为真实空态。
      localCollector: null,
      relay: relay,
    );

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
