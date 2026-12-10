import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_ui/ds_ui.dart';

import 'android_sensor_collector.dart';

/// DeviceMesh Android 客户端入口。
///
/// 本机读数由 [AndroidSensorCollector] 经原生通道采集；对端设备与信令
/// 经中继（[RelayClient]）发现。未配置中继地址时仅展示本机真实状态，
/// 不回填演示数据。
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

  /// 中继服务地址；留空表示不接入中继，仅本机采集。
  /// 联调时填同一局域网内运行 `apps/relay` 的地址，如 `http://192.168.1.10:8760`。
  static const String _relayBaseUrl = '';

  @override
  void initState() {
    super.initState();
    final relay = _relayBaseUrl.isEmpty
        ? null
        : RelayClient(
            baseUrl: _relayBaseUrl,
            deviceId: 'phone-local',
            info: const <String, dynamic>{
              'displayName': 'Android 手机',
              'type': 'android',
            },
          );

    _repo = MeshRepository(
      localDeviceId: 'phone-local',
      platform: AppPlatformKind.mobile,
      localCollector: AndroidSensorCollector(),
      relay: relay,
      platformBridge: const MethodChannel('com.devicemesh/control'),
    );

    _repo.startLocalPolling();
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
