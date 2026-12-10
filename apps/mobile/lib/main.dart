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

  static const String _deviceId = 'phone-local';

  static const Map<String, dynamic> _localInfo = {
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
          );

    final lan = LanDiscovery(deviceId: _deviceId, info: _localInfo);

    final localCollector = AndroidSensorCollector();
    final capability = DeviceCapability(
      supportedMetrics: localCollector.supportedKeys(),
      // 原生命令执行尚未落地：暂不声明可执行命令，避免暴露未实现入口。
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
      platform: AppPlatformKind.mobile,
      localCollector: localCollector,
      relay: relay,
      lan: lan,
      channel: channel,
      capability: capability,
      localDisplayName: 'Android 手机',
      localType: DeviceType.android,
      settings: settings,
      settingsStore: const SettingsStore(),
      platformBridge: const MethodChannel('com.devicemesh/control'),
    );

    _repo.startLocalPolling();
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
      appTitle: 'DeviceMesh · Android',
    );
  }
}
