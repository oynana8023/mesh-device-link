import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:ds_app/ds_app.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';
import 'app_version.dart';
import 'desktop_sensor_collector.dart';

/// DeviceMesh Windows 客户端入口。
///
/// 本机读数经 MethodChannel 对接 Windows 原生侧车；原生侧尚未实现的指标
/// 由采集器返回空态，不编造。同网设备经局域网广播自动发现，跨网互联可在
/// 设置页配置中继 / 信令服务地址。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 敏感标识（设备 ID / 中继令牌）走原生加密后端：Windows DPAPI、Android Keystore；
  // 原生不可用时自动回退明文，不丢值。
  final settingsStore = SettingsStore(secretStore: PlatformSecretStore());
  final settings = await settingsStore.load();
  final deviceId = await settingsStore.loadDeviceId();

  final localInfo = <String, dynamic>{
    'displayName': 'Windows 电脑',
    'type': 'windows',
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

  final localCollector = DesktopSensorCollector();
  // 桌面端双向定位：既作为控制端下发命令，也作为被控端执行本机命令。
  // 可执行命令仅按 Windows 侧车真实落地情况声明；未落地命令不进入对端可用入口。
  // 原生视频编解码探测：只有侧车真的建得起编码器 / 解码器才声明 h264，
  // 不让「点了没反应」的假开关出现在对端入口里。
  const platformChannel = MethodChannel('com.devicemesh/control');
  final videoNative = await probeVideoCodecSupport(platformChannel);
  // 原生音频编解码探测：AAC 只在侧车真能编也能解时才声明。
  final audioNative = await probeAudioCodecSupport(platformChannel);
  final capability = DeviceCapability(
    supportedMetrics: localCollector.supportedKeys(),
    supportedCommands: desktopImplementedCommands.toList(),
    features: const [],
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
    platform: AppPlatformKind.desktop,
    // 通道未注册原生侧车时，采集器兜底返回空态；真实读数待 Windows 原生实现。
    localCollector: localCollector,
    relay: relay,
    lan: lan,
    channel: channel,
    capability: capability,
    // 被控命令经同一 MethodChannel 交 Windows 侧车；未实现命令回执 unsupported。
    platformBridge: const MethodChannel('com.devicemesh/control'),
    // 传输历史落盘：重启后还能看见上次传过什么，不需要重新传一遍才记得。
    transferHistory: TransferHistoryStore(),
    appVersion: kAppVersion,
    localDisplayName: 'Windows 电脑',
    localType: DeviceType.windows,
    settings: settings,
    settingsStore: settingsStore,
  );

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
    // 托盘行为：把落盘的「关闭即收起」设置同步给原生，避免运行期与设置不一致。
    _repo.bootstrapCloseToTray();
    _repo.bootstrapEchoCancellation();
    // 白名单要给原生一份运行期副本，否则重启后「命令执行」全部被拒。
    _repo.bootstrapCommandWhitelist();
    unawaited(_repo.bootstrapLocalHardware());
    _repo.installGlobalErrorReporting();
    _repo.startLocalPolling();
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
        appTitle: 'DeviceMesh · Windows',
      ),
    );
  }
}
