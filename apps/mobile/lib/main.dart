import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';
import 'app_version.dart';

import 'android_sensor_collector.dart';

/// DeviceMesh Android 客户端入口。
///
/// 本机读数由 [AndroidSensorCollector] 经原生通道采集；同网设备经局域网
/// 广播自动发现，跨网互联可在设置页配置中继 / 信令服务地址。未配置中继
/// 时仅走局域网发现与本机真实状态，不回填演示数据。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 敏感标识（设备 ID / 中继令牌）走原生加密后端：Windows DPAPI、Android Keystore；
  // 原生不可用时自动回退明文，不丢值。
  final settingsStore = SettingsStore(secretStore: PlatformSecretStore());
  final settings = await settingsStore.load();
  final deviceId = await settingsStore.loadDeviceId();

  final localInfo = <String, dynamic>{
    'displayName': 'Android 手机',
    'type': 'android',
  };

  final relay = settings.relayBaseUrl.isEmpty
      ? null
      : RelayClient(
          baseUrl: settings.relayBaseUrl,
          deviceId: deviceId,
          info: localInfo,
          token: settings.relayToken.isEmpty ? null : settings.relayToken,
        );

  final lan = LanDiscovery(
    deviceId: deviceId,
    info: localInfo,
    announceEnabled: settings.discoverable,
  );

  final localCollector = AndroidSensorCollector();
  // 仅声明原生侧已真实落地的命令，未落地命令不进入对端可用入口。
  // 原生视频编解码探测：只有侧车真的建得起编码器 / 解码器才声明 h264，
  // 不让「点了没反应」的假开关出现在对端入口里。
  const platformChannel = MethodChannel('com.devicemesh/control');
  final videoNative = await probeVideoCodecSupport(platformChannel);
  // 原生 AAC 能力探测：能编能解才声明，否则对端可能选到本机放不出来的编码。
  final audioNative = await probeAudioCodecSupport(platformChannel);
  final capability = DeviceCapability(
    supportedMetrics: localCollector.supportedKeys(),
    supportedCommands: mobileImplementedCommands.toList(),
    features: const ['telemetry', 'bluetooth'],
    // 音频：PCM16 裸帧 + IMA-ADPCM（Dart 侧纯算术 4:1，双端同构、无需平台编码器）；
    // Opus/AAC 要原生编码器，未就绪不声明。视频仍只有裸帧兜底编码。
    supportedAudioEncodings: audioNative.encodableAudioEncodings.toList(),
    // 编码（推流方向）：基线 JPEG 兜底 + 探测到原生编码器时追加 H.264。
    supportedVideoEncodings: videoNative.encodableVideoEncodings.toList(),
    // 解码（收流方向）：基线 JPEG + 探测到原生解码器时追加 H.264。
    supportedVideoDecodeEncodings: videoNative.decodableVideoEncodings.toList(),
    // 外设复用角色：只声明原生代码路径真的接通的角色。
    // 音频：麦克风（AudioRecord / eCapture）、喇叭（AudioTrack / WASAPI 回放与
    // loopback 采集）；视频：摄像头（Camera2 JPEG 直出 / Media Foundation
    // SourceReader）、副屏投屏（MediaProjection / DXGI 桌面复制，含 GDI 降级）。
    // 收音机仍未落地，保持不声明，卡片禁用，不造假可用入口。
    peripheralRoles: const [
      PeripheralRole.microphone,
      PeripheralRole.speaker,
      PeripheralRole.camera,
      PeripheralRole.extendedScreen,
    ],
  );
  final channel = relay == null
      ? null
      : RelayChannel(
          deviceId: deviceId,
          capability: capability,
          sender: (peerId, kind, payload) =>
              relay.sendSignal(to: peerId, kind: kind, payload: payload),
        );

  final repo = MeshRepository(
    localDeviceId: deviceId,
    platform: AppPlatformKind.mobile,
    appVersion: kAppVersion,
    localCollector: localCollector,
    relay: relay,
    lan: lan,
    channel: channel,
    capability: capability,
    localDisplayName: 'Android 手机',
    localType: DeviceType.android,
    settings: settings,
    settingsStore: settingsStore,
    platformBridge: platformChannel,
    // 传输历史落盘：重启后还能看见上次传过什么，不需要重新传一遍才记得。
    transferHistory: TransferHistoryStore(),
  );

  // 启动就把回声消除开关同步给原生：默认开，但用户关过就按关的来。
  repo.bootstrapEchoCancellation();

  runApp(DeviceMeshApp(repo: repo));
}

class DeviceMeshApp extends StatefulWidget {
  final MeshRepository repo;
  final bool startServices;

  const DeviceMeshApp(
      {super.key, required this.repo, this.startServices = true});

  @override
  State<DeviceMeshApp> createState() => _DeviceMeshAppState();
}

class _DeviceMeshAppState extends State<DeviceMeshApp> {
  @override
  void dispose() {
    widget.repo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repo;
    // 监听仓库：设置（含语言偏好）变更后重建 MaterialApp，使 locale 即时刷新，
    // 不必重启应用或切页才生效。
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        return MaterialApp(
          title: 'DeviceMesh',
          theme: DSTheme.light(),
          darkTheme: DSTheme.dark(),
          themeMode: ThemeMode.system,
          localizationsDelegates: appLocalizationDelegates,
          supportedLocales: const [Locale('zh'), Locale('en')],
          locale: localeFromStorage(repo.settings.language),
          home: HomePage(repo: repo, startServices: widget.startServices),
        );
      },
    );
  }
}

class HomePage extends StatefulWidget {
  final MeshRepository repo;
  final bool startServices;

  const HomePage({super.key, required this.repo, this.startServices = true});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late final MeshRepository _repo = widget.repo;

  @override
  void initState() {
    super.initState();
    if (!widget.startServices) return;
    // 熄屏 / 切后台回来要补齐被系统掐断的发现与通道，所以这里挂生命周期观察。
    WidgetsBinding.instance.addObserver(this);
    _repo.bootstrapBackgroundKeepAlive();
    _repo.bootstrapClipboardSync();
    unawaited(_repo.bootstrapLocalHardware());
    _repo.installGlobalErrorReporting();
    _repo.startLocalPolling();
    // 同网段自动发现，无需手动填写 IP。
    _repo.startLanDiscovery();
    // 常驻局域网 TCP 监听，接受同网段对端主动连入；中继配置时出站仍走中继。
    _repo.startDirectServer();
    // 内部已判空：未配置中继时直接返回。
    _repo.startRelayDiscovery();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 回到前台：发现定时器、直连监听、心跳都可能已被系统掐断，交给仓库补齐。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_repo.resumeFromBackground());
    }
  }

  @override
  Widget build(BuildContext context) {
    // 对端要征用本机摄像头 / 麦克风 / 喇叭时，先弹窗问一句再决定。
    return InboundConsentGate(
      repository: _repo,
      child: MeshHomeScaffold(
        repository: _repo,
        appTitle: 'DeviceMesh · Android',
      ),
    );
  }
}
