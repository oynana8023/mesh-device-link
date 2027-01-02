import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show ChangeNotifier, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_sensor/ds_sensor.dart';
import 'package:ds_ui/ds_ui.dart' show AppPlatformKind;

import 'error_reporting.dart';
import 'error_reporting/error_reporter.dart';
import 'pages/page_common.dart';
import 'audit/audit_log.dart';
import 'device_state/device_state_store.dart';
import 'inbox/inbox_log.dart';
import 'file_transfer/file_transfer_store.dart';
import 'file_transfer/inbound_file_sink.dart';
import 'file_transfer/saf_incoming_dir.dart';
import 'file_transfer/prefix_crc.dart';
import 'file_transfer/transfer_failure.dart';
import 'file_transfer/transfer_history.dart';
import 'telemetry/telemetry_store.dart';
import 'alert/alert_store.dart';
import 'audio_output.dart';
import 'background_keepalive.dart';
import 'l10n/app_localizations.dart';
import 'settings_store.dart';
import 'power/wake_on_lan.dart';
import 'update/app_version.dart';
import 'update/release_feed.dart';
import 'update/update_service.dart';

/// 设备链路状态：驱动界面加载 / 在线 / 离线 / 错误态。
enum MeshLinkStatus {
  /// 未启动连接。
  disconnected,

  /// 正在注册 / 建链。
  connecting,

  /// 链路在线。
  online,

  /// 曾在线，当前心跳超时 / 离线。
  offline,

  /// 连接失败或采集出错（携带 [MeshRepository.linkError]）。
  error,
}

/// 应用层统一状态仓：聚合本机设置、对端会话、遥测、进程、蓝牙、
/// 告警、审计、文件传输与目录浏览。双端（Android / Windows）复用。
///
/// 真实数据源通过构造注入：
/// - [SensorCollector] 采集本机系统读数；
/// - [RelayClient] 经中继做设备发现与信令收发；
/// - [ControlChannel] 下发命令并接收回执。
/// 未注入对应数据源时，相关分区保持空态，不回填演示数据。
class MeshRepository extends ChangeNotifier {
  MeshRepository({
    required this.localDeviceId,
    ControlChannel? channel,
    SensorCollector? localCollector,
    RelayClient? relay,
    LanDiscovery? lan,
    MethodChannel? platformBridge,
    SafIncomingDirectory? safIncomingDir,
    AppSettings? settings,
    SettingsStore? settingsStore,
    DeviceCapability? capability,
    String? localDisplayName,
    DeviceType? localType,
    this.platform = AppPlatformKind.mobile,
    CommandExecutor? localExecutor,
    SecureCipher? cipher,
    PairingGuard? pairingGuard,
    ErrorReporter? errorReporter,
    Future<ServerSocket> Function(int port)? mediaServerBinder,
    Future<ServerSocket> Function(int port)? fileServerBinder,
    TransferHistoryStore? transferHistory,
    UpdateService? updateService,
    WakeOnLanService? wakeOnLan,
    RecoveryPolicy recoveryPolicy = const RecoveryPolicy(),
    String appVersion = '',
  })  : _channel = channel,
        _recoveryPolicy = recoveryPolicy,
        _wakeOnLan = wakeOnLan,
        _updateService = updateService,
        _appVersion = appVersion,
        _transferHistory = transferHistory,
        _localCollector = localCollector,
        _relay = relay,
        _lan = lan,
        _platformBridge = platformBridge,
        _safIncomingDir =
            safIncomingDir ?? SafIncomingDirectory(platformBridge),
        _localCapability = capability,
        _localDisplayName = localDisplayName,
        _localType = localType,
        _settingsStore = settingsStore,
        _localExecutor = localExecutor,
        _mediaServerBinder = mediaServerBinder,
        _fileServerBinder = fileServerBinder,
        _cipher = cipher ?? const PlainCipher(),
        _pairingGuard = pairingGuard ?? PairingGuard(),
        _settings = settings ?? const AppSettings() {
    configureTransferInbox(_settings.transferInboxPath);
    _errorReporter = CompositeErrorReporter([
      AuditErrorReporter(sink: addAudit, localDeviceId: localDeviceId),
      if (errorReporter != null) errorReporter,
    ]);
    _bootstrapQuickActions();
    _historyLoaded = _restoreTransferHistory();
    _platformBridge?.setMethodCallHandler(_handlePlatformCall);
  }

  /// 原生 → Dart 桥接回调分发。承接外置麦克风采集帧与摄像头采集帧；
  /// 未识别方法返回 null，不阻塞其他通道。
  Future<dynamic> _handlePlatformCall(MethodCall call) async {
    switch (call.method) {
      case 'onAudioFrame':
        final args = call.arguments;
        if (args is List) {
          handleNativeAudioFrame(Uint8List.fromList(args.cast<int>()));
        }
        return null;
      case 'onClipboardChanged':
        handleNativeClipboardChanged(call.arguments);
        return null;
      case 'onVideoFrame':
        final args = call.arguments;
        if (args is List) {
          // 旧口径：裸字节 = MJPEG。
          handleNativeVideoFrame(Uint8List.fromList(args.cast<int>()));
        } else if (args is Map) {
          // 新口径：{data, codec, keyframe}。编码随帧走，编码器回落时也不解错。
          final map = args.cast<Object?, Object?>();
          final data = map['data'];
          Uint8List? bytes;
          if (data is Uint8List) {
            bytes = data;
          } else if (data is List) {
            bytes = Uint8List.fromList(data.cast<int>());
          }
          if (bytes != null && bytes.isNotEmpty) {
            final codec = decodeEnumOrNull(
                  VideoEncoding.values,
                  asStringOrNull(map['codec']),
                ) ??
                VideoEncoding.mjpeg;
            handleNativeVideoFrame(
              bytes,
              codec: codec,
              keyframe: map['keyframe'] != false,
            );
          }
        }
        return null;
      case 'onSystemVolumeChanged':
        // Windows 侧 Core Audio 音量回调：混音器 / 音量键 / 其它播放器改音量时
        // 立刻推一条，手机端不必等 5s 采样才发现数字变了。
        final args = call.arguments;
        final raw = args is Map ? args['volume'] : null;
        if (raw is num) {
          unawaited(pushLocalMetricPatch(
            'audio.volume',
            raw.toDouble().clamp(0, 100).toDouble(),
            unit: '%',
          ));
        }
        return null;
      case 'onHardwareInfo':
        final args = call.arguments;
        if (args is Map) {
          try {
            final hardware =
                HardwareInfo.fromJson(args.cast<String, dynamic>());
            // 空快照不覆盖既有记录，与 bootstrapLocalHardware 口径一致。
            if (!hardware.isEmpty) setLocalHardware(hardware);
          } catch (_) {
            // 脏快照不覆盖既有记录，保持诚实口径。
          }
        }
        return null;
      default:
        return null;
    }
  }

  /// 本机设备 ID。
  final String localDeviceId;

  /// 断链恢复节奏（重试次数与退避）；由构造注入，测试可压到毫秒级。
  final RecoveryPolicy _recoveryPolicy;

  /// 每个外设会话最近一次的启动入参，断链后按它原样重发。
  final Map<String, _PeripheralLaunch> _peripheralLaunches = {};

  /// 等待中的恢复定时器，键为 peerId:role。
  final Map<String, Timer> _recoveryTimers = {};

  /// 每个会话本轮已失败的重试次数。
  final Map<String, int> _recoveryFailures = {};

  /// 平台种类（桌面 / 手机），驱动响应式布局分流。
  final AppPlatformKind platform;

  ControlChannel? _channel;

  /// 当前挂载的局域网直连链路（主动连出 / 测试注入）；无直连时为 null。
  P2pTcpLink? _directLink;

  /// 常驻局域网 TCP 监听：接受同网段对端主动连入，入站帧回灌收件箱。
  P2pTcpLink? _directServer;

  /// 服务端链路对应的直连出站通道；首个入站帧到达后挂载，未连入时为 null。
  P2pDirectChannel? _directServerChannel;

  final SensorCollector? _localCollector;

  /// 本机对外声明的能力边界。
  final DeviceCapability? _localCapability;

  /// 本机静态硬件规格快照；原生侧车尚未上报时为 null，不伪造读数。
  HardwareInfo? _localHardware;

  /// 本机对外展示名（配对邀请使用）。
  final String? _localDisplayName;

  /// 本机设备类型（配对邀请使用）。
  final DeviceType? _localType;
  final RelayClient? _relay;
  final LanDiscovery? _lan;
  final MethodChannel? _platformBridge;

  /// 接收目录（Android SAF）：收到的文件默认落内部收件箱，配了它再导出一份。
  final SafIncomingDirectory _safIncomingDir;

  /// 自动更新服务/版本号：可注入（测试与自更新场景），也可懒建。
  UpdateService? _updateService;
  final String _appVersion;

  /// Wake-on-LAN：对端关机时唯一能把它拉起来的手段（要网卡与主板都开了 WoL）。
  WakeOnLanService? _wakeOnLan;

  SafIncomingDirectory get safIncomingDir => _safIncomingDir;
  final CommandExecutor? _localExecutor;
  final SettingsStore? _settingsStore;

  /// 后台连接常驻后端（Android 前台服务）；桌面端返回 false。
  final BackgroundKeepAlive _keepAlive = BackgroundKeepAlive();

  /// 常驻是否已开启（以原生回执为准）。
  bool get backgroundKeepAliveActive => _keepAlive.active;

  /// 媒体监听套接字工厂；测试注入桩以复用并断言 bind 次数，默认真实绑定。
  final Future<ServerSocket> Function(int port)? _mediaServerBinder;

  /// 文件 TCP 监听的 bind 实现（测试注入；真机默认绑 [fileTcpPort]）。
  final Future<ServerSocket> Function(int port)? _fileServerBinder;

  /// 端到端加解密实现；默认透传，接入真实加密后端后注入替换。
  final SecureCipher _cipher;

  /// 错误上报通道；默认审计面板通道，可注入聚合通道接入后端 / 文件上报。
  late final ErrorReporter _errorReporter;

  /// 配对失败锁定守卫；会话内防暴力猜解配对码。
  final PairingGuard _pairingGuard;

  AppSettings _settings;
  AppSettings get settings => _settings;

  /// 仓库层文案字典：按本机设置语言取中文 / 英文，不依赖 BuildContext。
  /// 跟随系统（`''`）在仓库侧固定中文，避免测试 / 无 locale 环境回落不确定语言。
  AppStringsDictionary get _dict => AppStringsDictionary(
      _settings.language == 'en' ? AppLocale.en : AppLocale.zh);

  /// 链路状态与最近错误信息。
  MeshLinkStatus _linkStatus = MeshLinkStatus.disconnected;
  MeshLinkStatus get linkStatus => _linkStatus;
  String? _linkError;
  String? get linkError => _linkError;

  /// 局域网发现最近状态（供 UI 排查单向可见 / 收不到宣告）；null 未启动。
  String? _lanStatus;
  String? get lanStatus => _lanStatus;

  /// 本机非回环 IPv4 地址，供诊断核对两台是否同网段。
  List<String> get localLanAddresses => _lan?.localAddresses ?? const [];

  /// 最近一次广播发送失败原因；无失败为 null。
  String? get lanBroadcastError => _lan?.lastBroadcastError;

  /// 最近一次组播发送失败原因；无失败为 null。
  String? get lanMulticastError => _lan?.lastMulticastError;

  /// 本地网络 / 附近设备权限是否已授予（桌面或未注册桥接时视为 true）。
  bool _localNetworkPermissionGranted = true;
  bool get localNetworkPermissionGranted => _localNetworkPermissionGranted;

  /// 本地网络权限未授予时的可读说明，供配对 / 诊断面板展示。
  String? _localNetworkPermissionNote;
  String? get localNetworkPermissionNote => _localNetworkPermissionNote;

  /// E2EE 握手器：一次只服务一个对端（当前网格一次只有一个活跃对端）。
  final E2eeHandshake _e2eeHandshake = E2eeHandshake();

  /// 本次握手针对的对端；换对端时重置握手。
  String? _e2eePeerId;

  /// 握手失败原因（握手器内部已记，这里留一份方便 UI 直接读）。
  String? _e2eeError;

  /// 已建立的会话指纹（16 个十六进制字符）。
  String? _e2eeFingerprint;

  /// 对端是否已用会话密钥解开了我们的确认帧（双向一致才算真通）。
  bool _e2eePeerConfirmed = false;

  /// 自动发起只尝试一次：失败后交给用户手动重试，避免每次心跳都重发。
  bool _e2eeAutoAttempted = false;

  final List<PeerSession> _peers = [];
  List<PeerSession> get peers => List.unmodifiable(_peers);

  /// 本机展示名（回落「本机」），供统一设备网格置顶卡片使用。
  String get localDisplayName => _localDisplayName ?? _dict.selfLabel;

  /// 本机对外声明的能力边界。
  DeviceCapability? get localCapability => _localCapability;

  /// 本机静态硬件规格快照；未上报时为 null。
  HardwareInfo? get localHardware => _localHardware;

  /// 原生侧车回填本机硬件快照；空快照清空既有记录，不保留陈旧读数。
  void setLocalHardware(HardwareInfo? hardware) {
    _localHardware = hardware;
    _notify();
  }

  /// 本机设备类型；未声明时回落 unknown。
  DeviceType get localType => _localType ?? DeviceType.unknown;

  /// 待本机确认的配对邀请。
  final List<PairingRequest> _pendingPairings = [];
  List<PairingRequest> get pendingPairings =>
      List.unmodifiable(_pendingPairings);

  /// 本机主动发出、等待对端回执的配对邀请（含已接受 / 已拒绝终态，供界面回显）。
  final List<PairingRequest> _outgoingPairings = [];
  List<PairingRequest> get outgoingPairings =>
      List.unmodifiable(_outgoingPairings);

  /// 查询本机向某对端发出的邀请状态；无记录返回 null。
  PairingStatus? outgoingStatusOf(String peerId) {
    final match = _outgoingPairings
        .where((r) => r.peerId == peerId)
        .toList(growable: false);
    if (match.isEmpty) return null;
    match.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return match.first.status;
  }

  /// 当前选中查看 / 控制的对端设备 ID；为空时概览退化为本机空态。
  String? _selectedPeerId;
  String? get selectedPeerId => _selectedPeerId;

  /// 用户是否已手动点选过设备；一旦手动选择，后续对端心跳 / 状态刷新不再
  /// 自动把选中切走，避免切回本机面板后又被下一条消息抢回对端。
  bool _userPickedPeer = false;

  /// 选中的对端会话；选中项已不在列表中时返回 null。
  PeerSession? get selectedPeer {
    final id = _selectedPeerId;
    if (id == null) return null;
    final index = _peers.indexWhere((p) => p.device.deviceId == id);
    return index < 0 ? null : _peers[index];
  }

  /// 切换当前选中设备；[peerId] 为 null 表示选中本机，ID 不在列表中时忽略。
  void selectPeer(String? peerId) {
    if (peerId != null && !_peers.any((p) => p.device.deviceId == peerId))
      return;
    _userPickedPeer = true;
    _selectedPeerId = peerId;
    _notify();
  }

  final AlertStore _alertsStore = AlertStore();
  final AuditLog _auditLog = AuditLog();
  final DeviceStateStore _stateStore = DeviceStateStore();
  final InboxLog _inbox = InboxLog();
  final FileTransferStore _fileStore = FileTransferStore();

  /// 传输历史落盘仓；未注入就不落盘（纯内存，测试与轻量宿主用得上）。
  final TransferHistoryStore? _transferHistory;

  /// 首次历史读取的 future：测试与宿主可以等它，界面不必等。
  late final Future<void> _historyLoaded;

  /// 历史写入防抖：一次传输收尾会连发好几条 upsert，攒一拍再落盘。
  Timer? _historySaveTimer;
  final TelemetryStore _telemetry = TelemetryStore();
  final List<QuickAction> _quickActions = [];

  Timer? _localTimer;
  Timer? _relayTimer;
  Timer? _lanTimer;

  /// 单轮采集超时所对应的一次性定时器；纳入清单以便 dispose 统一取消，
  /// 避免测试 / 退出后残留挂起定时器。
  final List<Timer> _pendingTimers = [];

  /// 是否已释放；异步回调到达后不再触发通知。
  bool _disposed = false;

  /// 全局错误处理器卸载函数；安装后由 dispose 恢复原处理器。
  void Function()? _restoreGlobalHandlers;

  /// 通知监听者；已释放后不再回调，避免对已 dispose 的 ChangeNotifier 触发通知。
  ///
  /// 每次状态变化顺手对齐一次原生后台音频保活：喇叭会话一活跃就要挂前台服务 +
  /// 唤醒锁，会话结束立刻释放（见 [syncBackgroundAudio]）。
  void _notify() {
    if (_disposed) return;
    syncBackgroundAudio();
    notifyListeners();
  }

  /// 后台音频保活当前是否已拉起；只有翻转时才下发原生调用。
  bool _backgroundAudioOn = false;

  /// 对齐原生后台音频保活：存在活跃喇叭会话时开，否则关。
  ///
  /// 场景：把手机当电脑音响时，用户不会盯着界面——屏幕会熄、App 会退到后台。
  /// 这条开关让原生挂 `mediaPlayback` 前台服务并持有唤醒锁 / Wi-Fi 锁，
  /// 声音才能继续走；没有活跃喇叭会话就立刻释放，不留常驻耗电。
  /// 幂等：状态未翻转不跨平台调用。
  @visibleForTesting
  void syncBackgroundAudio() {
    if (_disposed) return;
    final wanted = _peripheralControllers.values.any(
      (controller) =>
          controller.isActive &&
          controller.session.role == PeripheralRole.speaker,
    );
    if (wanted == _backgroundAudioOn) return;
    _backgroundAudioOn = wanted;
    _platformBridge
        ?.invokeMethod<Object?>('setBackgroundAudio', <String, dynamic>{
      'enabled': wanted,
    }).catchError((_) => null);
  }

  /// 周期任务防重入：上一轮未返回时跳过本轮，避免长轮询 / 采集并发堆积。
  bool _localBusy = false;
  bool _relayBusy = false;

  /// 单轮本机采集超时；超时后回落空态并释放采集锁，避免永久占用。
  Duration _collectTimeout = const Duration(seconds: 3);

  /// 中继是否已成功完成注册；未注册时每轮先尝试 register，失败下轮重试。
  bool _relayRegistered = false;

  /// 中继连续失败轮次；成功一轮后清零，供上层呈现重试进度。
  int _relayFailures = 0;

  /// 在途命令去重表：同一对端 + 命令 + 参数的请求合并，防止重复提交。
  final Map<String, Future<CommandReceipt>> _inFlight = {};

  /// 在途命令按对端归集（dedupKey 集合），供 UI 显示控制中状态。
  final Map<String, Set<String>> _inFlightByPeer = {};

  /// 每个对端最近一次命令回执，供 UI 呈现失败 / 超时 / 无响应提示。
  final Map<String, CommandReceipt> _lastReceipt = {};

  /// 每个对端最近一次下发命令的往返表现（诊断暗门用）。
  final Map<String, Map<String, dynamic>> _commandTraces = {};

  /// 外设串流会话表：key = `peerId:role`，支持多角色并发；无会话为空。
  final Map<String, PeripheralStreamController> _peripheralControllers = {};

  /// 会话对应的二进制码流通道表：与会话同 key；采集 / 回放经原生侧车
  /// 接入本通道，仓库只做挂载、取用与释放，不伪造媒体管线。
  final Map<String, StreamChannel> _streamChannels = {};

  /// sink 会话媒体桥接订阅：把通道入站帧按角色推给原生回放 / 渲染桥接；
  /// 与会话同 key。
  final Map<String, StreamSubscription<StreamFramePacket>> _sinkBridgeSubs = {};

  /// 音频 sink 的重排闸门（每路会话一条）：对端帧可能乱序到达或短缺口，
  /// 直接写回放轨道会出现杂音 / 卡顿，先按序号归一再交付。
  final Map<String, JitterBuffer<StreamFramePacket>> _audioGates = {};

  /// 视频 sink 会话的最新一帧（MJPEG 字节），按 `peerId:role` 索引。
  /// Dart 侧直接 `Image.memory` 解码显示，不经过原生渲染管线。
  final Map<String, Uint8List> _latestVideoFrames = {};

  /// 最近一次 video 帧通知时间（ms）：限流 10fps 重绘，避免每帧都重建整页。
  final Map<String, int> _lastVideoNotifyAt = {};

  /// 入站 H.264 连续解码失败次数（按会话）：容器解码器偶发丢帧会自己恢复，
  /// 连续失败到阈值才说明这台设备真的解不了，此时停止尝试并落审计。
  final Map<String, int> _h264DecodeFailures = {};

  /// 已放弃 H.264 解码的会话：对端编码协商不会自动改回来，避免每帧都空转。
  final Set<String> _h264DecodeDisabled = {};

  /// 每个会话已向对端求过几次关键帧（补 IDR 是补救手段，别求个没完）。
  final Map<String, int> _h264KeyFrameRequests = {};

  /// 连续失败阈值：5 帧 ≈ 半秒，足够扛过网络抖造成的缺参考帧。
  static const int _h264DecodeFailureLimit = 5;

  /// 每个会话最多求两次关键帧：一次救不回来（真解不了）就别再烦对端。
  static const int _h264KeyFrameRequestLimit = 2;

  /// 入站 H.264 帧解码钩子（测试注入；默认走平台侧车 `decodeH264Frame`）。
  Future<Uint8List?> Function(Uint8List frame)? h264FrameDecoder;

  /// 各会话帧采样器：按时间窗口估算 fps / 码率 / 抖动，与会话同 key。
  final Map<String, _FrameSample> _streamSamples = {};

  /// 视频 sink 的画质调节器（每路一条）：接收端按实测帧率 / 缺帧率决定要不要
  /// 让采集端降质量、降帧率，或往回升。与会话同 key。
  final Map<String, VideoQualityGovernor> _videoGovernors = {};

  /// 上一次调画质的时间（ms），按会话限流——每秒最多下发一次，避免把命令通道
  /// 刷满（调节器自己还有置信计数，这里只是兜底节流）。
  final Map<String, int> _lastVideoTuneAt = {};

  /// 视频调画质最小间隔（毫秒）。
  static const int videoQualityTuneMinIntervalMs = 1000;

  /// 画质调节器工厂；测试注入小置信窗口，生产用默认参数。
  @visibleForTesting
  VideoQualityGovernor Function() videoQualityGovernorFactory =
      VideoQualityGovernor.new;

  /// 服务端常驻媒体监听套接字：媒体端口只 bind 一次，多角色会话复用同一
  /// 监听；订阅只挂一份，入站连接按 [_pendingServerChannels] 顺序分派。
  ServerSocket? _mediaServer;
  StreamSubscription<Socket>? _mediaServerSub;
  final List<MediaTcpChannel> _pendingServerChannels = [];

  /// 媒体监听 bind 的就绪 Future 缓存：并发会话复用同一 Future，避免
  /// await bind 释放事件循环间隙被第二次进入判定为未绑定而重复 bind。
  Future<ServerSocket>? _mediaServerReady;

  /// 文件 TCP 监听：按需启动，bind 的就绪 Future 缓存复用，避免重复 bind。
  ServerSocket? _fileServer;
  StreamSubscription<Socket>? _fileServerSub;
  Future<ServerSocket>? _fileServerReady;

  /// 已声明的入站文件任务：taskId → 发起方与文件元信息。
  ///
  /// TCP 连接本身不带身份，所以只接受「刚刚用 fileProbe 声明过这个 taskId」的
  /// 连接：没声明过的帧一律不认，避免同网段任意主机往收件箱里塞东西。
  final Map<String, _InboundFileClaim> _fileClaims = {};

  /// 在途文件 TCP 链路：连接断开时统一收尾（按 taskId 记录）。
  final Map<String, FileTcpLink> _fileLinks = {};

  String _peripheralKey(String peerId, PeripheralRole role) => '$peerId:$role';

  /// 该对端是否有在途命令。
  bool hasInFlight(String peerId) =>
      _inFlightByPeer[peerId]?.isNotEmpty ?? false;

  /// 某命令对当前选中对端是否可下发：有控制通道、对端在线、权限覆盖、
  /// 且对端能力声明中包含该命令。任一不满足即禁用，避免暴露未落地入口。
  bool commandAvailable(String? peerId, DeviceCommand command) {
    if (peerId == null || !hasControlChannel) return false;
    final peer = _sessionOf(peerId);
    if (peer == null || !peer.online) return false;
    if (!peer.device.permissions.canRun(command)) return false;
    final capability = peer.capability;
    return capability != null && capability.supportsCommand(command);
  }

  /// 取该对端最近一次命令回执；无记录为 null。
  CommandReceipt? lastReceiptOf(String peerId) => _lastReceipt[peerId];

  /// 最近一次下发命令的往返记录：命令名、结果、错误码、往返耗时(ms)、
  /// 对端回读值、请求号、发生时间。无记录返回 null。
  Map<String, dynamic>? commandTraceOf(String peerId) => _commandTraces[peerId];

  List<TelemetryMetric> metricsOf(String peerId) =>
      _telemetry.metricsOf(peerId);

  /// 取某对端最近一次某指标读数；未上报该键返回 null。
  double? metricValueOf(String peerId, String key) =>
      _telemetry.metricValueOf(peerId, key);

  /// 该设备是否曾上报过遥测帧（区分"未收到帧"与"对端暂无读数"）。
  bool hasTelemetrySeen(String peerId) => _telemetry.hasTelemetrySeen(peerId);
  List<ProcessEntry> processesOf(String peerId) =>
      _telemetry.processesOf(peerId);
  List<BluetoothDevice> bluetoothOf(String peerId) =>
      _telemetry.bluetoothOf(peerId);
  List<AlertEvent> get alerts => _alertsStore.alerts;
  List<AuditEntry> get audits => _auditLog.entries;
  List<FileTransferTask> get transfers => _fileStore.transfers;
  DirListing? dirOf(String peerId) => _fileStore.dirOf(peerId);

  /// 已请求取消的任务：发送循环在每个分片边界检查，命中就停手。
  final Set<String> _cancelRequested = <String>{};

  /// 已由本机叫停的入站任务：晚到的分片直接丢弃，不把任务从 canceled 复活。
  final Set<String> _canceledInbound = <String>{};

  /// 入站任务的对端：下载方向取消时要按它回发 `fileCancel`。
  final Map<String, String> _inboundPeer = <String, String>{};

  /// 出站 TCP 直连链路：取消时直接断链，让阻塞中的写立刻失败，不必等当前帧。
  final Map<String, FileTcpLink> _outboundLinks = <String, FileTcpLink>{};

  /// 对端叫停的原因：`writeFailed` 表示它那边写不进去（磁盘满 / 权限），
  /// 这种情况要在本机报失败而不是「已取消」——用户需要知道该去清空间。
  /// 值存 `reason` 与可选 `detail` 的组合，展示时再翻译成本机文案。
  final Map<String, String> _peerCancelReason = <String, String>{};
  final Map<String, String> _peerCancelDetail = <String, String>{};

  /// 请求取消一条传输任务（上传 / 下载都支持）。
  ///
  /// 已经结束的任务返回 false（没什么可取消的）。上传方向：在下一个分片边界
  /// 停下，状态落到 `canceled`、已发字节保留，对端的 `.part` 也保留，之后点重发
  /// 就是续传。下载方向：反过来叫停对端（发 `fileCancel`），本地立刻落 `canceled`
  /// 并释放写句柄，`.part` 同样保留，对端重发时按已收字节续传。
  bool cancelTransfer(String taskId) {
    final task = _fileStore.transfers
        .where((t) => t.taskId == taskId)
        .cast<FileTransferTask?>()
        .firstWhere((t) => true, orElse: () => null);
    if (task == null) return false;
    if (task.status != TransferStatus.transferring &&
        task.status != TransferStatus.queued) {
      return false;
    }
    if (task.direction == TransferDirection.upload) {
      _cancelRequested.add(taskId);
      // 直连 TCP 上写一次可能要等好几秒（对端读得慢、链路拥塞）：直接断链，
      // 让那次阻塞的写立刻报错，取消就是「现在」生效，而不是「这一帧发完」。
      final link = _outboundLinks.remove(taskId);
      link?.abort();
      return true;
    }
    _cancelDownload(task);
    return true;
  }

  /// 下载方向取消：通知对端停发 + 本地落 canceled + 关句柄保留 `.part`。
  void _cancelDownload(FileTransferTask task) {
    final taskId = task.taskId;
    // 记下来：对端没收到通知、后续分片继续飘过来时，直接丢弃，不把任务复活。
    _canceledInbound.add(taskId);
    while (_canceledInbound.length > 256) {
      _canceledInbound.remove(_canceledInbound.first);
    }
    final sink = _inboundFiles.remove(taskId);
    if (sink != null) unawaited(sink.abort());
    _fileClaims.remove(taskId);
    upsertTransfer(task.copyWith(
      status: TransferStatus.canceled,
      finishedAt: DateTime.now().millisecondsSinceEpoch,
    ));
    final peerId = _inboundPeer[taskId];
    final channel = _channel;
    if (peerId != null && channel != null) {
      unawaited(channel.sendTo(peerId, MeshMessageKind.fileCancel, {
        'taskId': taskId,
      }));
    }
  }

  /// 对端叫停：把它记进取消集合，发送循环在下一个分片边界收手。
  void _handleFileCancel(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.fileCopy, MeshMessageKind.fileCancel)) {
      return;
    }
    final taskId = asStringOrNull(payload['taskId']);
    if (taskId == null || taskId.isEmpty) return;
    final reason = asStringOrNull(payload['reason']);
    if (reason != null && reason.isNotEmpty) {
      _peerCancelReason[taskId] = reason;
    }
    final detail = asStringOrNull(payload['detail']);
    if (detail != null && detail.isNotEmpty) {
      _peerCancelDetail[taskId] = detail;
    }
    _cancelRequested.add(taskId);
  }

  /// 清空已结束的传输记录，返回清掉条数。有变化才通知界面重建。
  int clearFinishedTransfers() {
    final removed = _fileStore.clearFinishedTransfers();
    if (removed > 0) {
      // 清理是用户的明确动作：立刻落盘，别等防抖那一拍（进程可能这就被杀）。
      _historySaveTimer?.cancel();
      _historySaveTimer = null;
      final store = _transferHistory;
      if (store != null) unawaited(store.save(_fileStore.transfers));
      notifyListeners();
    }
    return removed;
  }

  List<ClipboardEntry> get clipboard => _inbox.clipboard;
  List<DeviceNotification> get notifications => _inbox.notifications;
  List<QuickAction> get quickActions => List.unmodifiable(_quickActions);
  List<DisplayInfo> displaysOf(String peerId) => _stateStore.displaysOf(peerId);
  MediaState? mediaOf(String peerId) => _stateStore.mediaOf(peerId);
  SystemSummary? summaryOf(String peerId) => _stateStore.summaryOf(peerId);
  int? latencyOf(String peerId) => _stateStore.latencyOf(peerId);

  /// 取某指标键在某对端的历史序列。
  HistorySeries seriesOf(String peerId, String key) =>
      _telemetry.seriesOf(peerId, key);

  /// 注入 / 替换控制通道。
  void attachChannel(ControlChannel channel) {
    _channel = channel;
    _notify();
  }

  /// 接入一条局域网 TCP 直连链路，替换当前控制通道。
  ///
  /// [link] 为已启动（或即将启动）的直连链路：入站帧回灌通用收件箱，
  /// 出站经链路定向发出。[peerId] 为对端设备 ID，帧缺 `from` 时回填，
  /// 供收件箱按身份鉴权。旧直连链路随替换 / [dispose] 一并释放。
  void attachDirectLink(
    P2pTcpLink link, {
    String? peerId,
    DeviceCapability? capability,
  }) {
    final directChannel = P2pDirectChannel(
      deviceId: localDeviceId,
      capability: capability ?? _localCapability ?? const DeviceCapability(),
      sender: link.tcpLinkSender(localDeviceId),
    );

    _directLink?.dispose();
    _directLink = link;

    link.bindHandlers(
      onFrame: (frame) {
        if (_disposed) return;
        final message = Map<String, dynamic>.of(frame);
        if (peerId != null && message['from'] == null) {
          message['from'] = peerId;
        }
        handleInboxMessage(message);
      },
      onStatus: (status) {
        directChannel.setStatus(status);
        switch (status) {
          case ConnectionStatus.connected:
          case ConnectionStatus.relay:
            _setLink(MeshLinkStatus.online, null);
            if (peerId != null) unawaited(_reportCapabilityTo(peerId));
          case ConnectionStatus.connecting:
            _setLink(MeshLinkStatus.connecting, null);
          case ConnectionStatus.disconnected:
            _setLink(MeshLinkStatus.offline, _dict.linkDirectDropped);
        }
      },
    );

    attachChannel(directChannel);
  }

  /// 局域网 TCP 直连默认监听端口（与 [LanDiscovery.directTcpPort] 对齐）。
  static const int defaultDirectTcpPort = 37022;

  /// 独立媒体 TCP 端口：音视频码流与信令 JSON 帧隔离，不复用信令连接混帧。
  static const int mediaTcpPort = 37023;

  /// 文件传输专用 TCP 端口：64 KiB 分片直发，不比信令通道多套一层 base64。
  static const int fileTcpPort = 37024;

  /// 启动常驻局域网 TCP 监听，接受同网段对端主动连入。
  ///
  /// 入站帧直接回灌收件箱；监听失败记审计但不阻断本机采集与发现。
  /// [link] 仅供测试注入桩链路，真机默认按 [port] 起监听。
  Future<void> startDirectServer({
    int port = defaultDirectTcpPort,
    P2pTcpLink? link,
  }) async {
    if (_disposed || _directServer != null) return;
    final server = link ?? P2pTcpLink.server(port: port);
    final directChannel = P2pDirectChannel(
      deviceId: localDeviceId,
      capability: _localCapability ?? const DeviceCapability(),
      sender: server.tcpLinkSender(localDeviceId),
    );
    _directServer = server;
    _directServerChannel = directChannel;
    server.bindHandlers(
      onFrame: (frame) {
        if (_disposed) return;
        // 服务端首个入站帧到达后挂出站通道；已有中继 / 客户端通道时不覆盖。
        if (_channel == null) attachChannel(directChannel);
        directChannel.setStatus(ConnectionStatus.connected);
        handleInboxMessage(Map<String, dynamic>.of(frame));
      },
      onStatus: (status) {
        if (_disposed) return;
        directChannel.setStatus(status);
        switch (status) {
          case ConnectionStatus.connected:
          case ConnectionStatus.relay:
            _setLink(MeshLinkStatus.online, null);
          case ConnectionStatus.connecting:
            _setLink(MeshLinkStatus.connecting, null);
          case ConnectionStatus.disconnected:
            _setLink(MeshLinkStatus.offline, _dict.linkListenDropped);
        }
      },
    );
    try {
      await server.start();
    } catch (e) {
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: localDeviceId,
        action: 'direct.server',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'direct-server-error',
        channel: 'direct',
        summary: _dict.listenStartFailed(e),
        requestId: 'dserver-${DateTime.now().microsecondsSinceEpoch}',
      ));
    }
  }

  /// 局域网发现对端后，在未接中继、尚无活动直连时主动建链。
  ///
  /// 两端按设备 ID 字典序由较小一方主动连出，避免双向同时建链；地址
  /// 解析失败或已存在通道时静默跳过，交由本机监听侧等待入站。
  void maybeConnectDirect(PeerDevice peer) {
    if (_disposed || _channel != null || _directLink != null) return;
    final hostPort = splitHostPort(peer.address);
    if (hostPort == null) return;
    if (localDeviceId.compareTo(peer.deviceId) >= 0) return;

    final client = P2pTcpLink.client(host: hostPort.$1, port: hostPort.$2);
    attachDirectLink(client, peerId: peer.deviceId);
    client.start();
  }

  /// 解析 `host:port` 直连地址；非法格式或端口越界（非 1–65535）返回 null。
  static (String, int)? splitHostPort(String? address) {
    if (address == null || address.isEmpty) return null;
    final idx = address.lastIndexOf(':');
    if (idx <= 0 || idx == address.length - 1) return null;
    final host = address.substring(0, idx);
    final port = int.tryParse(address.substring(idx + 1));
    if (host.isEmpty || port == null || port < 1 || port > 65535) return null;
    return (host, port);
  }

  /// 手动填写对端 `host:port` 发起 TCP 直连兜底。
  ///
  /// 用于自动发现受网络隔离（AP 隔离 / 不同子网 / 广播被丢弃）时，绕过
  /// 组播 / 广播直接建链。[address] 形如 `192.168.1.20:37022`；解析失败
  /// 返回 false。已有直连链路被替换；建链成败由直连状态回调回灌。
  bool connectToHost(String address) {
    if (_disposed) return false;
    final hostPort = splitHostPort(address.trim());
    if (hostPort == null) return false;
    final client = P2pTcpLink.client(host: hostPort.$1, port: hostPort.$2);
    attachDirectLink(client);
    client.start();
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'direct.manual',
      permission: null,
      result: AuditResult.success,
      errorCode: null,
      channel: 'direct',
      summary: _dict.manualConnect(hostPort.$1, hostPort.$2),
      requestId: 'dmanual-${DateTime.now().microsecondsSinceEpoch}',
    ));
    return true;
  }

  /// 是否存在可用控制通道（中继 / 直连）。
  ///
  /// 无通道时局域网设备仅处于"被发现"状态，不可下发命令 / 收发业务消息，
  /// 控制入口应据此禁用，避免把仅发现的设备当作可控制。
  bool get hasControlChannel => _channel != null;

  void updateSettings(AppSettings settings) {
    _settings = settings;
    _lan?.announceEnabled = settings.discoverable;
    // 收件目录跟着设置走：改了立刻生效，清空则回到系统默认收件箱。
    configureTransferInbox(settings.transferInboxPath);
    _settingsStore?.save(settings);
    _applyAutoStart(settings.autoStart);
    _applyBackgroundKeepAlive(settings.backgroundKeepAlive);
    unawaited(_applyClipboardWatch(settings.clipboardSync));
    _applyCloseToTray(settings.closeToTray);
    _applyEchoCancellation(settings.echoCancellation);
    _applyCommandWhitelist(settings.commandWhitelist);
    _notify();
  }

  /// 把后台常驻开关下发到原生（Android 前台服务）；桌面端无此语义，静默跳过。
  void _applyBackgroundKeepAlive(bool enabled) {
    unawaited(enabled ? _keepAlive.start() : _keepAlive.stop());
  }

  /// 本机是否已在电池优化白名单内；null 表示无此机制 / 查询失败。
  Future<bool?> batteryExemptionStatus() =>
      _keepAlive.ignoringBatteryOptimizations();

  /// 拉起系统电池优化白名单授权页；返回是否成功拉起。
  Future<bool> requestBatteryExemption() =>
      _keepAlive.requestIgnoreBatteryOptimizations();

  /// 启动时按设置拉起后台常驻；用户关掉开关就不开，尊重用户选择。
  void bootstrapBackgroundKeepAlive() {
    if (_settings.backgroundKeepAlive) unawaited(_keepAlive.start());
  }

  /// 从熄屏 / 切后台回来时补齐被系统掐断的链路：
  /// 发现定时器、局域网直连监听、中继心跳，缺哪个补哪个。
  /// 不做「重复启动」——三个入口自身幂等，已在跑就直接返回。
  Future<void> resumeFromBackground() async {
    if (_disposed) return;
    if (_settings.backgroundKeepAlive) unawaited(_keepAlive.start());
    if (_lan != null && _lanTimer == null) {
      unawaited(startLanDiscovery());
    }
    unawaited(startDirectServer());
    final relay = _relay;
    if (relay != null) {
      try {
        await relay.heartbeat();
      } catch (_) {
        // 心跳失败由下一轮轮询重试；这里不改变链路状态，避免抖动。
      }
    }
    _notify();
  }

  /// 把「回声消除」开关下发到原生；未落地该桥的平台静默忽略。
  ///
  /// Windows 侧车是软件 AEC（NLMS），Android 走系统 AcousticEchoCanceler。
  void _applyEchoCancellation(bool enabled) {
    _platformBridge?.invokeMethod<bool>('setEchoCancellation', {
      'enabled': enabled,
    }).catchError((_) => null);
  }

  /// 启动时同步一次回声消除设置，避免落盘的开关与运行期不一致。
  void bootstrapEchoCancellation() =>
      _applyEchoCancellation(_settings.echoCancellation);

  /// 把「关闭窗口最小化到托盘」开关下发到原生（Windows）；无此语义的平台静默忽略。
  void _applyCloseToTray(bool enabled) {
    _platformBridge?.invokeMethod<bool>(
        'setCloseToTray', {'enabled': enabled}).catchError((_) => null);
  }

  /// 把本机「命令白名单」下发给原生（只有 Windows 执行；其它平台静默忽略）。
  ///
  /// 白名单只存在一处（本机设置），原生拿运行期副本，能执行什么完全由这份清单决定。
  void _applyCommandWhitelist(List<CommandWhitelistEntry> entries) {
    _platformBridge?.invokeMethod<bool>('setCommandWhitelist', {
      'entries': entries.map((entry) => entry.toJson()).toList(),
    }).catchError((_) => null);
  }

  /// 启动时把白名单同步给原生，避免「重启后白名单为空、命令全被拒」。
  void bootstrapCommandWhitelist() =>
      _applyCommandWhitelist(_settings.commandWhitelist);

  /// 新增 / 替换一条白名单（id 相同即覆盖），返回是否写入。
  bool upsertCommandWhitelistEntry(CommandWhitelistEntry entry) {
    if (!entry.isUsable) return false;
    final next = [
      ..._settings.commandWhitelist.where((item) => item.id != entry.id),
      entry,
    ];
    updateSettings(_settings.copyWith(commandWhitelist: next));
    return true;
  }

  /// 删除一条白名单，返回是否真的删掉了。
  bool removeCommandWhitelistEntry(String id) {
    final next =
        _settings.commandWhitelist.where((item) => item.id != id).toList();
    if (next.length == _settings.commandWhitelist.length) return false;
    updateSettings(_settings.copyWith(commandWhitelist: next));
    return true;
  }

  /// 启动时按设置同步一次托盘行为，避免落盘的设置与运行期不一致。
  void bootstrapCloseToTray() => _applyCloseToTray(_settings.closeToTray);

  /// 把自启动开关下发到原生侧车落盘；桌面侧车未落地该方法或缺桥接时静默忽略。
  void _applyAutoStart(bool enabled) {
    _platformBridge?.invokeMethod<bool>(
        'setAutoStart', {'enabled': enabled}).catchError((_) => null);
  }

  /// 新增或更新对端会话。
  ///
  /// 双通道合并：同一设备同时被局域网与中继发现时，直连（lan）优先，
  /// 中继结果不覆盖已有直连条目；合并时保留本机已授予的权限，避免被
  /// 新一轮发现重置为默认档位。
  void upsertPeer(PeerSession session) {
    final index =
        _peers.indexWhere((p) => p.device.deviceId == session.device.deviceId);
    if (index >= 0) {
      final old = _peers[index];
      if (old.device.channel == ChannelMode.lan &&
          session.device.channel == ChannelMode.relay) {
        return;
      }
      final merged = session.device.copyWith(
        permissions: old.device.permissions,
        // 增量帧未携带硬件快照时保留既有记录，避免空帧把规格清成空态。
        hardware: session.device.hardware ?? old.device.hardware,
      );
      // 会话状态转移受状态机约束：非法跳变保持原状态，避免界面出现矛盾态。
      var mergedStatus =
          ConnectionStateMachine.transition(old.status, session.status);
      // 但「掉线后心跳又来了」是必须放行的：状态机不认 disconnected → connected，
      // 若照抄就会永远停在 disconnected —— 界面一直离线，连带的断链恢复也会
      // 因为「对端不在线」而永远发不出 peripheralStart。心跳已证明可达，
      // 因此经 connecting 中转过一次，仍然是合法转移，不破坏约束语义。
      if (mergedStatus != session.status &&
          session.device.online &&
          (session.status == ConnectionStatus.connected ||
              session.status == ConnectionStatus.relay)) {
        mergedStatus = ConnectionStateMachine.transition(
          ConnectionStateMachine.transition(
            old.status,
            ConnectionStatus.connecting,
          ),
          session.status,
        );
      }
      final mergedSession = PeerSession(
        device: merged,
        capability: session.capability ?? old.capability,
        status: mergedStatus,
        peripheral: session.peripheral,
        lastHeartbeatAt: session.lastHeartbeatAt,
      );
      _peers[index] = mergedSession;
      // 设备在线标识不受连接状态机约束，按 device.online 判定链路可达翻转。
      _syncPeripheralLinkState(
        session.device.deviceId,
        old.device.online,
        merged.online,
      );
    } else {
      _peers.add(session);
    }
    // 尚未手动选过设备时，默认选中新出现的首台设备；用户手动点过本机 / 对端后
    // 不再随心跳自动抢占选中。
    if (_selectedPeerId == null && !_userPickedPeer) {
      _selectedPeerId = session.device.deviceId;
    }
    _notify();
  }

  void removePeer(String peerId) {
    _peers.removeWhere((p) => p.device.deviceId == peerId);
    _telemetry.removePeer(peerId);
    _fileStore.removePeer(peerId);
    _stateStore.removePeer(peerId);
    final inflightKeys = _inFlightByPeer.remove(peerId);
    if (inflightKeys != null) {
      for (final key in inflightKeys) _inFlight.remove(key);
    }
    _lastReceipt.remove(peerId);
    _commandTraces.remove(peerId);
    if (_peripheralControllers.keys.every((k) => !k.startsWith('$peerId:'))) {
      // 该对端的会话都清掉了，心跳没活干就收工。
      _healthTicker?.cancel();
      _healthTicker = null;
    }
    for (final entry in _peripheralControllers.entries
        .where((e) => e.key.startsWith('$peerId:'))) {
      _nativeStopPeripheral(entry.value);
    }
    // 对端被移除：恢复定时器 / 入参 / 失败计数全部作废，防止对着已删除的
    // 设备一直重发 peripheralStart。
    for (final key in _recoveryTimers.keys
        .where((k) => k.startsWith('$peerId:'))
        .toList()) {
      _cancelRecovery(key);
    }
    _peripheralLaunches.removeWhere((k, _) => k.startsWith('$peerId:'));
    _peripheralControllers.removeWhere((k, _) => k.startsWith('$peerId:'));
    _streamSamples.removeWhere((k, _) => k.startsWith('$peerId:'));
    _audioGates.removeWhere((k, _) => k.startsWith('$peerId:'));
    _gateTuners.removeWhere((k, _) => k.startsWith('$peerId:'));
    _playbackAligners.removeWhere((k, _) => k.startsWith('$peerId:'));
    _videoGovernors.removeWhere((k, _) => k.startsWith('$peerId:'));
    _lastVideoTuneAt.removeWhere((k, _) => k.startsWith('$peerId:'));
    _sinkBridgeSubs.removeWhere((k, sub) {
      if (k.startsWith('$peerId:')) {
        unawaited(sub.cancel());
        return true;
      }
      return false;
    });
    _streamChannels.removeWhere((k, ch) {
      if (k.startsWith('$peerId:')) {
        unawaited(ch.close());
        return true;
      }
      return false;
    });
    _inbox.removePeer(peerId);
    // 一并清理该设备的告警冷却记录，避免解绑后旧冷却抑制重新配对后的首条告警。
    _alertsStore.removePeer(peerId);
    // 清理仍指向该设备的待确认配对邀请，避免解绑后残留可响应条目。
    _pendingPairings.removeWhere((r) => r.peerId == peerId);
    _outgoingPairings.removeWhere((r) => r.peerId == peerId);
    if (_selectedPeerId == peerId) _selectedPeerId = null;
    _notify();
  }

  /// 登记一条收到的配对邀请；重复邀请按 requestId 覆盖。
  void submitPairingInvite(PairingRequest request) {
    final idx =
        _pendingPairings.indexWhere((r) => r.requestId == request.requestId);
    if (idx >= 0) {
      _pendingPairings[idx] = request;
    } else {
      _pendingPairings.add(request);
    }
    _pruneExpiredPairings(DateTime.now().millisecondsSinceEpoch);
    _notify();
  }

  /// 响应待确认邀请：接受则以 basic 权限纳入网格；拒绝则移除该邀请，
  /// 并把接受 / 拒绝结果经通道回送给邀请方。处理后邀请从待确认列表移除，
  /// 避免已接受条目残留为可重复点击的卡片。
  void respondPairing(String requestId, bool accepted) {
    final idx = _pendingPairings.indexWhere((r) => r.requestId == requestId);
    if (idx < 0) return;
    final req = _pendingPairings[idx];
    _pendingPairings.removeAt(idx);
    if (accepted) {
      _adoptPeer(req);
      _pairingGuard.recordSuccess();
    } else {
      _pairingGuard.recordFailure();
    }
    final status = accepted ? PairingStatus.accepted : PairingStatus.declined;
    unawaited(_sendOutbound(
      req.peerId,
      MeshMessageKind.pairing,
      req.copyWith(status: status).toJson(),
      'pair.reply',
      requireSession: false,
    ));
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: req.peerId,
      action: accepted ? 'pair.accept' : 'pair.decline',
      permission: null,
      result: accepted ? AuditResult.success : AuditResult.denied,
      errorCode: null,
      channel: 'pairing',
      summary: accepted
          ? _dict.acceptPairInvite(req.displayName)
          : _dict.declinePairInvite(req.displayName),
      requestId: req.requestId,
    ));
    _notify();
  }

  /// 以 basic 权限把邀请对端纳入网格。
  void _adoptPeer(PairingRequest req) {
    final device = PeerDevice(
      deviceId: req.peerId,
      info: DeviceInfo(
        deviceId: req.peerId,
        displayName: req.displayName,
        type: req.deviceType,
        systemVersion: '',
      ),
      online: true,
      permissions: PermissionSet.fromLevel(PermissionLevel.basic),
      channel: ChannelMode.unknown,
    );
    upsertPeer(PeerSession(device: device, status: ConnectionStatus.connected));
  }

  /// 当前是否允许发起配对尝试（锁定窗口内为 false）。
  bool get pairingAllowed => _pairingGuard.canAttempt;

  /// 端到端加解密实现（默认透传）。
  SecureCipher get cipher => _cipher;

  /// 配对失败锁定守卫（供 UI 展示锁定态与剩余时长）。
  PairingGuard get pairingGuard => _pairingGuard;

  /// 向指定在线对端发起配对邀请；经通道投递，等待对端接受 / 拒绝响应。
  ///
  /// 返回是否成功投递。无控制通道（仅被局域网发现、未接中继 / 直连）时
  /// 记审计失败并返回 false，不静默假成功。
  Future<bool> sendPairingInvite(String peerId) async {
    if (!_pairingGuard.canAttempt) {
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: peerId,
        action: 'pair.invite',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'pair-locked',
        channel: 'unknown',
        summary: _dict.pairingLocked,
        requestId: 'pair-lock-${DateTime.now().microsecondsSinceEpoch}',
      ));
      return false;
    }
    final channel = _channel;
    if (channel == null) {
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: peerId,
        action: 'pair.invite',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'no-channel',
        channel: 'unknown',
        summary: _dict.noChannelInvitePeer(peerId),
        requestId: 'pair-noc-${DateTime.now().microsecondsSinceEpoch}',
      ));
      return false;
    }
    final request = PairingRequest(
      requestId: 'pair-${DateTime.now().microsecondsSinceEpoch}',
      peerId: peerId,
      displayName: _localDisplayName ?? _dict.selfLabel,
      deviceType: _localType ?? DeviceType.unknown,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      status: PairingStatus.pending,
      channelHint: 'relay',
    );
    try {
      await channel.sendTo(
        peerId,
        MeshMessageKind.pairing,
        request.toJson(),
      );
    } catch (e) {
      // 投递异常：不登记本机等待态、不记假成功，回执失败供 UI 呈现。
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: peerId,
        action: 'pair.invite',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'send-failed',
        channel: 'pairing',
        summary: _dict.commandExecException(e),
        requestId: request.requestId,
      ));
      _notify();
      return false;
    }
    // 登记本机发出邀请，供界面回显"等待确认 / 已接受 / 已拒绝"；
    // 同一对端重复发起按最新一条覆盖旧记录。
    _outgoingPairings.removeWhere((r) => r.peerId == peerId);
    _outgoingPairings.add(request);
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: peerId,
      action: 'pair.invite',
      permission: null,
      result: AuditResult.success,
      errorCode: null,
      channel: 'pairing',
      summary: _dict.invitePeer(peerId),
      requestId: request.requestId,
    ));
    return true;
  }

  /// 授予对端某权限位。
  void grantPermission(String peerId, Permission permission) {
    _mutatePeerPermissions(peerId, (set) => set.grant(permission));
  }

  /// 撤销对端某权限位。
  void revokePermission(String peerId, Permission permission) {
    _mutatePeerPermissions(peerId, (set) => set.revoke(permission));
  }

  /// 按授权等级替换对端权限集合（基础 / 二级 / 全部）。
  ///
  /// 双向互联时，两端各自维护对方授予本机的权限；本方法作用于本机视角下
  /// 授予对端的权限档位。切换档位后，低档位已放行的敏感项一并收回。
  void applyPermissionLevel(String peerId, PermissionLevel level) {
    final index = _peers.indexWhere((p) => p.device.deviceId == peerId);
    if (index < 0) return;
    final old = _peers[index];
    final newDevice = old.device.copyWith(
      permissions: PermissionSet.fromLevel(level),
    );
    _peers[index] = PeerSession(
      device: newDevice,
      capability: old.capability,
      status: old.status,
      peripheral: old.peripheral,
      lastHeartbeatAt: old.lastHeartbeatAt,
    );
    _notify();
  }

  void _mutatePeerPermissions(
    String peerId,
    PermissionSet Function(PermissionSet) change,
  ) {
    final index = _peers.indexWhere((p) => p.device.deviceId == peerId);
    if (index < 0) return;
    final old = _peers[index];
    final newDevice = old.device.copyWith(
      permissions: change(old.device.permissions),
    );
    _peers[index] = PeerSession(
      device: newDevice,
      capability: old.capability,
      status: old.status,
      peripheral: old.peripheral,
      lastHeartbeatAt: old.lastHeartbeatAt,
    );
    _notify();
  }

  /// 推送一条遥测快照（同时写入短时历史缓冲）。
  void pushTelemetry(TelemetryPacket packet) {
    _telemetry.pushTelemetry(packet);
    _notify();
  }

  /// 推送一条对端剪贴板条目。
  void addClipboard(ClipboardEntry entry) {
    _inbox.addClipboard(entry);
    _notify();
  }

  /// 推送一条对端通知。
  void addNotification(DeviceNotification notification) {
    _inbox.addNotification(notification);
    _notify();
  }

  void replaceDisplays(String peerId, List<DisplayInfo> displays) {
    _stateStore.replaceDisplays(peerId, displays);
    _notify();
  }

  void replaceMedia(String peerId, MediaState state) {
    _stateStore.replaceMedia(peerId, state);
    _notify();
  }

  void replaceSummary(String peerId, SystemSummary summary) {
    _stateStore.replaceSummary(peerId, summary);
    _notify();
  }

  /// 出站消息统一兜底：通道不可达静默返回；发送异常记审计，
  /// 不向上抛未捕获错误，避免 Future 异常无声冒泡。
  ///
  /// [requireSession] 为 true 时要求对端已在会话表（周期遥测 / 状态推送）；
  /// 配对回执、命令回执等接纳前上行，对端可能尚未纳入 peers，传 false 仅判通道存在。
  Future<void> _sendOutbound(
    String peerId,
    String kind,
    Object? payload,
    String action, {
    bool requireSession = true,
  }) async {
    final channel = _channel;
    if (channel == null) return;
    if (requireSession && _sessionOf(peerId) == null) return;
    try {
      await channel.sendTo(peerId, kind, payload);
    } catch (e) {
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: peerId,
        action: action,
        permission: null,
        result: AuditResult.failed,
        errorCode: 'send-failed',
        channel: kind,
        summary: _dict.commandExecException(e),
        requestId: '$action-${DateTime.now().microsecondsSinceEpoch}',
      ));
      _notify();
    }
  }

  /// 端到端加密：当前握手状态。
  E2eeHandshakeState get e2eeState => _e2eeHandshake.state;

  /// 会话密钥指纹；未建立时为 null。
  String? get e2eeFingerprint =>
      _e2eeFingerprint ?? _e2eeHandshake.session?.fingerprint;

  /// 握手失败原因；成功或未开始时为 null。
  String? get e2eeError => _e2eeError ?? _e2eeHandshake.error;

  /// 本次握手针对的对端。
  String? get e2eePeerId => _e2eePeerId;

  /// 会话是否已建立。
  bool get e2eeEstablished => _e2eeHandshake.established;

  /// 对端是否已回确认（用会话密钥解开了我们的确认帧）。
  bool get e2eePeerConfirmed => _e2eePeerConfirmed;

  /// 本机会话密钥（供上层加密自定义载荷）；未建立时 null。
  E2eeSession? get e2eeSession => _e2eeHandshake.session;

  /// 主动发起 E2EE 握手（也用作「重新协商」）。
  ///
  /// 只有设置了端到端加密、且是本机与对端里 id 较小的一方自动发起，避免双方
  /// 同时发 offer 抢同一会话；手动触发不受这条限制。
  Future<void> startE2eeHandshake(String peerId, {bool manual = false}) async {
    if (!_settings.e2eeEnabled && !manual) return;
    if (_channel == null) return;
    if (_e2eePeerId != null && _e2eePeerId != peerId) {
      _resetE2ee();
    }
    _e2eePeerId = peerId;
    _e2eePeerConfirmed = false;
    if (_e2eeHandshake.state == E2eeHandshakeState.pending) return;
    _e2eeHandshake.reset();
    _e2eeError = null;
    _e2eeFingerprint = null;
    final offer = await _e2eeHandshake.createOffer();
    if (offer == null) {
      final reason = _e2eeHandshake.error ?? '发起握手失败';
      _e2eeError = reason;
      _recordE2eeAudit(peerId, 'e2ee.offer', AuditResult.failed, reason);
      _notify();
      return;
    }
    await _sendOutbound(
      peerId,
      MeshMessageKind.e2eeOffer,
      offer.toJson(),
      'e2ee.offer',
      requireSession: false,
    );
    _recordE2eeAudit(peerId, 'e2ee.offer', AuditResult.success, '已发出握手公钥');
    _notify();
  }

  /// 处理对端 offer：生成自己的密钥对、派生会话密钥并回 reply。
  Future<void> _handleE2eeOffer(
      String from, Map<String, dynamic> payload) async {
    if (!_settings.e2eeEnabled) {
      _recordE2eeAudit(
          from, 'e2ee.offer', AuditResult.denied, '本机已关闭端到端加密，忽略握手');
      _notify();
      return;
    }
    final offer = KeyExchangeOffer.fromJson(payload);
    // 双方同时发起时以 id 较小的一方为准，本机让路。
    if (_e2eeHandshake.state == E2eeHandshakeState.pending) {
      _e2eeHandshake.reset();
    }
    _e2eePeerId = from;
    _e2eePeerConfirmed = false;
    _e2eeFingerprint = null;
    final reply = await _e2eeHandshake.acceptOffer(offer);
    if (reply == null) {
      final reason = _e2eeHandshake.error ?? '应答握手失败';
      _e2eeError = reason;
      _recordE2eeAudit(from, 'e2ee.accept', AuditResult.failed, reason);
      _notify();
      return;
    }
    _e2eeError = null;
    _e2eeFingerprint = _e2eeHandshake.session?.fingerprint;
    await _sendOutbound(
      from,
      MeshMessageKind.e2eeReply,
      reply.toJson(),
      'e2ee.reply',
      requireSession: false,
    );
    _recordE2eeAudit(
      from,
      'e2ee.accept',
      AuditResult.success,
      '已派生会话密钥，指纹 ${_e2eeFingerprint ?? '未知'}',
    );
    _notify();
  }

  /// 发起方收到应答：校验后派生会话密钥，并用会话密钥回一条确认帧。
  Future<void> _handleE2eeReply(
      String from, Map<String, dynamic> payload) async {
    if (_e2eePeerId != null && _e2eePeerId != from) {
      _recordE2eeAudit(
          from, 'e2ee.reply', AuditResult.denied, '应答来自非当前握手对端，丢弃');
      _notify();
      return;
    }
    _e2eePeerId = from;
    final reply = KeyExchangeReply.fromJson(payload);
    final ok = await _e2eeHandshake.completeWithReply(reply);
    if (!ok) {
      final reason = _e2eeHandshake.error ?? '应答校验失败';
      _e2eeError = reason;
      _recordE2eeAudit(from, 'e2ee.reply', AuditResult.failed, reason);
      _notify();
      return;
    }
    _e2eeError = null;
    _e2eeFingerprint = _e2eeHandshake.session?.fingerprint;
    // 应答方在 reply 里带了自己算出的指纹：一致即证明它持有同一把密钥
    // （不同密钥不可能算出同一指纹），发起方这一侧的双向校验由此完成。
    _e2eePeerConfirmed = reply.fingerprint.isNotEmpty;
    final session = _e2eeHandshake.session;
    if (session != null) {
      final sealed = await session.sealJson({
        'fingerprint': _e2eeFingerprint,
        'sessionId': reply.sessionId,
      });
      await _sendOutbound(
        from,
        MeshMessageKind.e2eeConfirm,
        {'sealed': sealed},
        'e2ee.confirm',
        requireSession: false,
      );
    }
    _recordE2eeAudit(
      from,
      'e2ee.reply',
      AuditResult.success,
      '会话密钥已建立，指纹 ${_e2eeFingerprint ?? '未知'}',
    );
    _notify();
  }

  /// 应答方收到确认帧：解开即证明双方密钥一致（双向校验闭环）。
  Future<void> _handleE2eeConfirm(
      String from, Map<String, dynamic> payload) async {
    final session = _e2eeHandshake.session;
    if (session == null) {
      _recordE2eeAudit(
          from, 'e2ee.confirm', AuditResult.failed, '尚未建立会话密钥，无法校验确认帧');
      _notify();
      return;
    }
    final sealed = asStringOrNull(payload['sealed']) ?? '';
    final opened = await session.openJson(sealed);
    if (opened is! Map) {
      _e2eePeerConfirmed = false;
      _recordE2eeAudit(
          from, 'e2ee.confirm', AuditResult.failed, '确认帧解不开（密钥不一致或被篡改）');
      _notify();
      return;
    }
    final peerFingerprint = asStringOrNull(opened['fingerprint']) ?? '';
    final mine = session.fingerprint;
    if (peerFingerprint.isNotEmpty &&
        peerFingerprint.toUpperCase() != mine.toUpperCase()) {
      _e2eePeerConfirmed = false;
      _recordE2eeAudit(from, 'e2ee.confirm', AuditResult.failed,
          '对端指纹 $peerFingerprint 与本机 $mine 不一致');
      _notify();
      return;
    }
    _e2eePeerConfirmed = true;
    _e2eePeerId = from;
    _recordE2eeAudit(
        from, 'e2ee.confirm', AuditResult.success, '双向校验通过，指纹 $mine');
    _notify();
  }

  /// 用会话密钥加密一段 JSON，返回 base64；未建立会话时返回 null。
  Future<String?> sealE2eeJson(Object? payload) async {
    final session = _e2eeHandshake.session;
    if (session == null) return null;
    return session.sealJson(payload);
  }

  /// 用会话密钥解开一段 base64 JSON；解不开返回 null。
  Future<Object?> openE2eeJson(String sealed) async {
    final session = _e2eeHandshake.session;
    if (session == null) return null;
    return session.openJson(sealed);
  }

  /// 清空握手与会话（切换对端 / 断开链路时调用）。
  void _resetE2ee() {
    _e2eeHandshake.reset();
    _e2eePeerId = null;
    _e2eeError = null;
    _e2eeFingerprint = null;
    _e2eePeerConfirmed = false;
    _e2eeAutoAttempted = false;
  }

  /// 开关端到端加密；关掉时清空已建立的会话，回到明文控制面。
  Future<void> setE2eeEnabled(bool enabled) async {
    if (_settings.e2eeEnabled == enabled) return;
    updateSettings(_settings.copyWith(e2eeEnabled: enabled));
    if (!enabled) {
      _resetE2ee();
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: '',
        action: 'e2ee.disable',
        permission: null,
        result: AuditResult.success,
        errorCode: null,
        channel: 'settings',
        summary: '已关闭端到端加密，会话密钥清空',
        requestId: null,
      ));
    }
    _notify();
  }

  /// 自动发起：只在从未尝试过、且本机 id 较小时触发，避免双方对撞。
  void _maybeAutoStartE2ee(String peerId, String kind) {
    if (!_settings.e2eeEnabled) return;
    if (_e2eeAutoAttempted) return;
    if (_e2eeHandshake.established) return;
    if (_e2eeHandshake.state == E2eeHandshakeState.pending) return;
    if (kind.startsWith('e2ee')) return;
    if (localDeviceId.compareTo(peerId) >= 0) return;
    _e2eeAutoAttempted = true;
    unawaited(startE2eeHandshake(peerId));
  }

  void _recordE2eeAudit(
    String peerId,
    String action,
    AuditResult result,
    String summary,
  ) {
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: peerId,
      action: action,
      permission: null,
      result: result,
      errorCode: result == AuditResult.success ? null : 'e2ee-failed',
      channel: _channelLabelOf(peerId),
      summary: summary,
      requestId: null,
    ));
  }

  /// 把本机剪贴板条目推送给指定对端。
  Future<void> sendClipboard(String peerId, ClipboardEntry entry) async {
    if (!_settings.clipboardSync) return;
    final outgoing = entry.copyWith(deviceId: localDeviceId);
    await _sendOutbound(
      peerId,
      MeshMessageKind.clipboard,
      outgoing.toJson(),
      'clipboard.push',
    );
  }

  /// 启动时从原生侧车拉取本机静态硬件快照；桥未挂载、返回空或采集失败时
  /// 保持 [localHardware] 为 null，不构造估算读数。
  Future<void> bootstrapLocalHardware() async {
    final bridge = _platformBridge;
    if (bridge == null) return;
    try {
      final result =
          await bridge.invokeMethod<Map<Object?, Object?>>('getHardwareInfo');
      if (result == null) return;
      final json = result.map((k, v) => MapEntry(k.toString(), v));
      final hardware = HardwareInfo.fromJson(json);
      if (!hardware.isEmpty) setLocalHardware(hardware);
    } on MissingPluginException {
      return;
    } catch (_) {
      // 脏快照不落库：保持既有记录或空态。
    }
  }

  /// 经原生桥读取本机系统环境信息（OS 版本 / 机型 / 原生错误缓冲等）；
  /// 桥未挂载、方法未落地或读取失败时返回 null，不构造估算环境。
  /// 诊断日志导出时调用，作为快照 [DiagnosticSnapshot.nativeEnv] 来源。
  Future<Map<String, dynamic>?> readDiagnosticEnv() async {
    final bridge = _platformBridge;
    if (bridge == null) return null;
    try {
      final result =
          await bridge.invokeMethod<Map<Object?, Object?>>('getDiagnosticEnv');
      if (result == null) return null;
      return result.map((k, v) => MapEntry(k.toString(), v));
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 经原生桥把诊断日志文本落盘 / 调起分享；返回原生给出的保存路径，
  /// 未落地或失败时返回 null，UI 仍以可复制文本作为兜底。
  Future<String?> exportDiagnosticLog(String text) async {
    final bridge = _platformBridge;
    if (bridge == null) return null;
    try {
      final result = await bridge.invokeMethod<String>(
        'exportDiagnosticLog',
        <String, Object?>{'text': text},
      );
      if (result == null || result.isEmpty) return null;
      return result;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 经原生桥读取本机系统剪贴板文本；无文本、桥未挂载或读取失败时返回 null。
  Future<String?> readLocalClipboardText() async {
    final bridge = _platformBridge;
    if (bridge == null) return null;
    try {
      final result =
          await bridge.invokeMethod<Map<Object?, Object?>>('getClipboard');
      final raw = result?['text'];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      return null;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 最近一次已同步的剪贴板文本：两端来回弹同一条内容会让剪贴板不停跳。
  String? _lastClipboardText;

  /// 原生剪贴板变化（Windows 监听线程 / Android 监听器）→ 推给所有允许同步的对端。
  ///
  /// 开关关掉、文本为空、与上次同步内容相同都不推；对端没授 `clipboardSync`
  /// 权限也不推（发送前本地先过一遍，省得对方丢了还记一条 denied 审计）。
  void handleNativeClipboardChanged(Object? raw) {
    if (!_settings.clipboardSync) return;
    if (raw is! Map) return;
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) return;
    if (text == _lastClipboardText) return;
    _lastClipboardText = text;
    final preview = text.length > 60 ? '${text.substring(0, 60)}…' : text;
    final entry = ClipboardEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      deviceId: localDeviceId,
      kind: ClipboardKind.text,
      text: text,
      preview: preview,
    );
    for (final session in _peers) {
      if (!session.online) continue;
      if (!session.device.permissions.contains(Permission.clipboardSync)) {
        continue;
      }
      unawaited(sendClipboard(session.device.deviceId, entry));
    }
  }

  /// 把文本写进本机剪贴板；桥未挂载 / 原生拒绝时返回 false。
  Future<bool> writeLocalClipboard(String text) async {
    final bridge = _platformBridge;
    if (bridge == null || text.isEmpty) return false;
    try {
      final ok =
          await bridge.invokeMethod<bool>('setClipboard', {'text': text});
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 用系统能力打开本机路径：Windows 在资源管理器里定位，Android 用能读它的
  /// 应用打开（FileProvider 授权）。文件夹在 Android 上没有通用入口，返回 false。
  Future<bool> openLocalPath(String path) async {
    final bridge = _platformBridge;
    if (bridge == null || path.isEmpty) return false;
    try {
      final ok = await bridge.invokeMethod<bool>('openPath', {'path': path});
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 本应用版本号（由各端 `main.dart` 从 pubspec 的版本传入）。
  String get appVersion => _appVersion;

  /// 自动更新走的仓库（与 CI 发布同源）。
  static const String updateRepoSlug = 'oynana8023/mesh-device-link';

  /// 自动更新服务：懒建，只有真的点「检查更新」才建。
  UpdateService get updateService => _updateService ??= _buildUpdateService();

  UpdateService _buildUpdateService() {
    final platformName =
        platform == AppPlatformKind.desktop ? 'windows' : 'android';
    final transport = HttpUpdateTransport();
    return UpdateService(
      releasesUri: Uri.parse(
          'https://api.github.com/repos/$updateRepoSlug/releases?per_page=20'),
      currentVersion:
          AppVersion.tryParse(_appVersion) ?? const AppVersion(0, 0, 0),
      platform: platformName,
      fetchJson: transport.fetchJson,
      fetchBytes: transport.fetchBytes,
      launchInstaller: _launchInstaller,
      stagingDirectory: _updateStagingDirectory,
    );
  }

  /// 安装包暂存在系统临时目录下的独立子目录，装完/失败都不会混进收件箱。
  Future<String> _updateStagingDirectory() async =>
      '${Directory.systemTemp.path}${Platform.pathSeparator}device-mesh-updates';

  Future<bool> _launchInstaller(String path) async {
    final bridge = _platformBridge;
    if (bridge == null || path.isEmpty) return false;
    try {
      return await bridge
              .invokeMethod<bool>('launchInstaller', {'path': path}) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 检查更新。失败不抛异常，只写一条审计让用户在流水里看到发生了什么。
  Future<UpdateCheckResult> checkForUpdate() async {
    final result = await updateService.check();
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'update.check',
      permission: null,
      result: result.ok ? AuditResult.success : AuditResult.failed,
      errorCode: result.ok ? null : 'update-check',
      channel: 'local',
      summary: !result.ok
          ? '检查更新失败：${result.error}'
          : result.hasUpdate
              ? '发现新版本 ${result.candidate!.version}'
              : '已是最新版本 ${result.latest ?? currentVersionText}',
      requestId: 'upd-${DateTime.now().microsecondsSinceEpoch}',
    ));
    return result;
  }

  String get currentVersionText => _appVersion.isEmpty ? '?' : _appVersion;

  /// 下载新版本安装包（下载前后各留一条审计，校验结论写进摘要）。
  Future<UpdateDownloadResult> downloadUpdate(
    UpdateCandidate candidate, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final result =
        await updateService.download(candidate, onProgress: onProgress);
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'update.download',
      permission: null,
      result: result.ok ? AuditResult.success : AuditResult.failed,
      errorCode: result.ok ? null : 'update-download',
      channel: 'local',
      summary: result.ok
          ? '已下载 ${candidate.version}（${result.bytes} 字节，'
              '${result.checksumVerified ? "SHA-256 校验通过" : "远端未提供摘要"}）'
          : '下载 ${candidate.version} 失败：${result.error}',
      requestId: 'upd-${DateTime.now().microsecondsSinceEpoch}',
    ));
    return result;
  }

  /// 起安装器；返回 false 时上层要如实提示（安卓多半是没开「安装未知应用」）。
  Future<bool> installUpdate(String path) async {
    final ok = await updateService.install(path);
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'update.install',
      permission: null,
      result: ok ? AuditResult.success : AuditResult.failed,
      errorCode: ok ? null : 'update-install',
      channel: 'local',
      summary: ok ? '已交给系统安装器：$path' : '起安装器失败：$path',
      requestId: 'upd-${DateTime.now().microsecondsSinceEpoch}',
    ));
    return ok;
  }

  WakeOnLanService get wakeOnLan => _wakeOnLan ??= WakeOnLanService();

  /// 对端网卡 MAC：从对端上报的硬件快照里挑一块真网卡。
  ///
  /// 快照里有 `WAN Miniport`、`Bluetooth Device (PAN)`、`Wi-Fi Direct Virtual
  /// Adapter` 这类虚拟适配器，它们的 MAC 是系统编出来的，发魔术包叫不醒机器；
  /// 所以先认 `ethernet` / `wifi` 且明确「不是未连接」的，再退一步认任意可解析的。
  MacAddress? peerMacAddress(String deviceId) {
    final adapters = _sessionOf(deviceId)?.device.hardware?.networks ??
        const <NetworkAdapterSpec>[];
    for (final adapter in adapters) {
      final kind = adapter.kind.toLowerCase();
      if (kind != 'ethernet' && kind != 'wifi') continue;
      if (adapter.connected == false) continue;
      final mac = MacAddress.tryParse(adapter.macAddress);
      if (mac != null) return mac;
    }
    for (final adapter in adapters) {
      final name = adapter.name.toLowerCase();
      if (name.contains('wan miniport') ||
          name.contains('virtual') ||
          name.contains('bluetooth')) {
        continue;
      }
      final mac = MacAddress.tryParse(adapter.macAddress);
      if (mac != null) return mac;
    }
    return null;
  }

  /// 该往哪几个地址扔魔术包：全局广播 + 对端上次直连地址推出来的 /24 定向广播。
  List<String> wakeAddressesFor(String deviceId) {
    final raw = _sessionOf(deviceId)?.device.address;
    String? host;
    if (raw != null && raw.isNotEmpty) {
      final colon = raw.lastIndexOf(':');
      host = colon > 0 ? raw.substring(0, colon) : raw;
    }
    final directed = directedBroadcastFrom(host);
    return <String>[
      '255.255.255.255',
      if (directed != null) directed,
    ];
  }

  /// 唤醒对端（通常是关机的 Windows 电脑）。返回结果，不抛异常。
  Future<WakeResult> wakePeer(String deviceId) async {
    final mac = peerMacAddress(deviceId);
    if (mac == null) {
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: deviceId,
        action: 'power.wake',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'wol-no-mac',
        channel: 'lan',
        summary: '唤醒失败：还没有对端的网卡 MAC（等它上报一次硬件快照）',
        requestId: 'wol-${DateTime.now().microsecondsSinceEpoch}',
      ));
      return const WakeResult.failed('no-mac');
    }
    final result = await wakeOnLan.wake(
      mac: mac,
      addresses: wakeAddressesFor(deviceId),
    );
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: deviceId,
      action: 'power.wake',
      permission: null,
      result: result.ok ? AuditResult.success : AuditResult.failed,
      errorCode: result.ok ? null : 'wol-send',
      channel: 'lan',
      summary: result.ok
          ? '已发送 ${result.sent} 次魔术包（${mac.canonical} → ${result.addresses.join(", ")}）'
          : '唤醒包发送失败：${result.error}',
      requestId: 'wol-${DateTime.now().microsecondsSinceEpoch}',
    ));
    return result;
  }

  /// 测试入口：按「本机执行命令」的真实链路跑一次（不经过通道与权限层），
  /// 用来验证被控端的 systemWake 等 Dart 侧实现。
  @visibleForTesting
  Future<CommandReceipt> executeLocalForTest(
    DeviceCommand command,
    Map<String, dynamic> args,
  ) =>
      _executeLocal(command, args);

  /// 执行「代发唤醒」：参数 `{ mac, addresses? }`。
  ///
  /// 地址不给就用本机全局广播；给了（比如请求方知道目标在哪个 /24）就照它发。
  Future<CommandReceipt> _executeWakeOnLan(Map<String, dynamic> args) async {
    final mac = MacAddress.tryParse(asStringOrNull(args['mac']));
    if (mac == null) {
      return CommandReceipt.failed('wol-bad-mac', '缺少或非法的网卡 MAC');
    }
    final raw = args['addresses'];
    final addresses = <String>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is String && item.isNotEmpty) addresses.add(item);
      }
    }
    if (addresses.isEmpty) addresses.add('255.255.255.255');
    final result = await wakeOnLan.wake(mac: mac, addresses: addresses);
    if (!result.ok) {
      return CommandReceipt.failed('wol-send', '唤醒包没发出去：${result.error}');
    }
    return CommandReceipt.ok('代发 ${result.sent} 次魔术包', <String, dynamic>{
      'sent': result.sent,
      'addresses': result.addresses,
    });
  }

  /// 可代发唤醒的节点：在线、有局域网直连地址、且不是目标自己。
  ///
  /// 优先电脑（常开概率高、网卡真开 WoL 的概率也高），其次手机。
  List<PeerSession> wakeGatewaysFor(String targetDeviceId) {
    final candidates = <PeerSession>[];
    for (final peer in _peers) {
      if (peer.device.deviceId == targetDeviceId) continue;
      if (!peer.online) continue;
      final address = peer.device.address;
      if (address == null || address.isEmpty) continue;
      candidates.add(peer);
    }
    candidates.sort((a, b) {
      final aDesktop = a.device.info.type == DeviceType.windows ? 0 : 1;
      final bDesktop = b.device.info.type == DeviceType.windows ? 0 : 1;
      return aDesktop.compareTo(bDesktop);
    });
    return candidates;
  }

  /// 请另一个在线节点在它的局域网里代发魔术包（跨网段唤醒的唯一正路）。
  Future<WakeResult> wakePeerVia(
    String gatewayDeviceId,
    String targetDeviceId,
  ) async {
    final mac = peerMacAddress(targetDeviceId);
    if (mac == null) {
      return const WakeResult.failed('no-mac');
    }
    final channel = _channel;
    if (channel == null) {
      return const WakeResult.failed('no-channel');
    }
    try {
      final receipt = await channel.sendCommand(
        DeviceCommand.systemWake,
        <String, dynamic>{
          'mac': mac.canonical,
          'addresses': wakeAddressesFor(targetDeviceId),
        },
        gatewayDeviceId,
      );
      final ok = receipt.success;
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: targetDeviceId,
        action: 'power.wake',
        permission: null,
        result: ok ? AuditResult.success : AuditResult.failed,
        errorCode: ok ? null : (receipt.errorCode ?? 'wol-gateway'),
        channel: _channelLabelOf(gatewayDeviceId),
        summary: ok
            ? '已请 ${displayNameOf(gatewayDeviceId) ?? gatewayDeviceId} 代发魔术包（${mac.canonical}）'
            : '代发失败：${receipt.message ?? receipt.errorCode ?? "未知"}',
        requestId: 'wol-${DateTime.now().microsecondsSinceEpoch}',
      ));
      return ok
          ? WakeResult(
              ok: true,
              sent: (receipt.data?['sent'] as int?) ?? 0,
              addresses: const <String>[],
            )
          : WakeResult.failed(receipt.errorCode ?? 'wol-gateway');
    } catch (error) {
      return WakeResult.failed('send: $error');
    }
  }

  /// 按开关启停原生剪贴板监听；启动时调一次，设置变更时再调。
  void bootstrapClipboardSync() {
    unawaited(_applyClipboardWatch(_settings.clipboardSync));
  }

  Future<void> _applyClipboardWatch(bool enabled) async {
    final bridge = _platformBridge;
    if (bridge == null) return;
    try {
      await bridge.invokeMethod<bool>('clipboardWatch', {'enabled': enabled});
    } on MissingPluginException {
      return;
    } catch (_) {
      return;
    }
  }

  /// 把本机剪贴板文本发送给指定对端；返回是否已构造条目并推送。
  /// 剪贴板同步开关关闭、本机剪贴板无文本时不推送。
  Future<bool> shareLocalClipboard(String peerId) async {
    if (!_settings.clipboardSync) return false;
    final text = await readLocalClipboardText();
    if (text == null) return false;
    final preview = text.length > 60 ? '${text.substring(0, 60)}…' : text;
    final entry = ClipboardEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      deviceId: localDeviceId,
      kind: ClipboardKind.text,
      text: text,
      preview: preview,
    );
    await sendClipboard(peerId, entry);
    return true;
  }

  /// 把本机通知推送给指定对端（只读流转）。
  Future<void> sendNotification(
      String peerId, DeviceNotification notification) async {
    if (!_settings.notifySync) return;
    final outgoing = notification.copyWith(deviceId: localDeviceId);
    await _sendOutbound(
      peerId,
      MeshMessageKind.notification,
      outgoing.toJson(),
      'notification.push',
    );
  }

  /// 把本机媒体状态推送给指定对端。
  Future<void> sendMedia(String peerId, MediaState state) async {
    await _sendOutbound(
      peerId,
      MeshMessageKind.media,
      state.toJson(),
      'media.push',
    );
  }

  /// 把本机显示器清单推送给指定对端。
  Future<void> sendDisplays(String peerId, List<DisplayInfo> displays) async {
    final payload = {'displays': displays.map((d) => d.toJson()).toList()};
    await _sendOutbound(
      peerId,
      MeshMessageKind.displays,
      payload,
      'displays.push',
    );
  }

  /// 把本机系统摘要推送给指定对端。
  Future<void> sendSummary(String peerId, SystemSummary summary) async {
    await _sendOutbound(
      peerId,
      MeshMessageKind.summary,
      summary.toJson(),
      'summary.push',
    );
  }

  /// 替换本机自定义快捷动作。
  void setQuickActions(List<QuickAction> actions) {
    _quickActions
      ..clear()
      ..addAll(actions);
    _notify();
    _persistQuickActions();
  }

  /// 追加一条自定义快捷动作，返回入库后的动作（含稳定 ID）。
  QuickAction addQuickAction(QuickAction action) {
    final stored =
        action.id.isEmpty ? action.copyWith(id: _newActionId()) : action;
    _quickActions.add(stored);
    _notify();
    _persistQuickActions();
    return stored;
  }

  /// 按 ID 移除一条自定义快捷动作。
  void removeQuickAction(String id) {
    if (id.isEmpty) return;
    _quickActions.removeWhere((a) => a.id == id);
    _notify();
    _persistQuickActions();
  }

  /// 启动时从本地存储恢复快捷动作；读取失败保持空态。
  void _bootstrapQuickActions() {
    final store = _settingsStore;
    if (store == null) return;
    store.loadQuickActions().then((actions) {
      if (_disposed || _quickActions.isNotEmpty) return;
      _quickActions
        ..clear()
        ..addAll(actions);
      _notify();
    });
  }

  /// 变更后静默写回本地存储；无注入存储时仅保留内存态。
  void _persistQuickActions() {
    final store = _settingsStore;
    if (store == null) return;
    store.saveQuickActions(List.unmodifiable(_quickActions));
  }

  /// 生成一条不依赖外部 uuid 包的短动作 ID。
  String _newActionId() {
    final rng = Random.secure();
    final hex = List.generate(
        6, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return 'qa-${DateTime.now().microsecondsSinceEpoch}-$hex';
  }

  /// 记录到某对端的最新往返延迟（毫秒）；未知为 null。
  void setLatency(String peerId, int latencyMs) {
    _stateStore.setLatency(peerId, latencyMs);
    _notify();
  }

  void replaceProcesses(String peerId, List<ProcessEntry> processes) {
    _telemetry.replaceProcesses(peerId, processes);
    _notify();
  }

  void replaceBluetooth(String peerId, List<BluetoothDevice> devices) {
    _telemetry.replaceBluetooth(peerId, devices);
    _notify();
  }

  void addAlert(AlertEvent event) {
    _alertsStore.add(event);
    _notify();
  }

  void addAudit(AuditEntry entry) {
    _auditLog.add(entry);
    _notify();
  }

  /// 安装全局错误处理器，把框架 / 平台未捕获异常落到本机审计面板。
  ///
  /// 仅安装一次；重复调用不覆盖已挂载的处理器。卸载由 [dispose] 负责。
  void installGlobalErrorReporting() {
    _restoreGlobalHandlers ??= installGlobalErrorHandlers(
      (message, stackTrace, source) =>
          recordUncaughtError(message, stackTrace: stackTrace, source: source),
    );
  }

  /// 记录一条未捕获错误审计：归入本机，区分框架 / 平台来源，供错误面板追溯。
  ///
  /// 实际落库经可插拔的错误上报通道（默认审计面板通道）；接入后端 / 文件
  /// 上报时在构造期注入对应通道即可，本方法不直接组装审计条目。
  void recordUncaughtError(
    String message, {
    String? stackTrace,
    String source = 'uncaught',
  }) {
    _errorReporter.report(
      ErrorReport(
        message: message,
        source: source,
        stackTrace: stackTrace,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// 本机默认告警规则：只对读数口径明确的占用 / 温度 / 电量键判断；
  /// 内存等单位口径不统一的指标不设规则，避免误报。读数缺失则不告警。
  List<_AlertRuleSpec> _defaultAlertRules() => [
        _AlertRuleSpec(
          level: AlertLevel.warning,
          rule: AlertRule(
            key: 'cpu.usage',
            comparator: AlertComparator.gte,
            threshold: 90,
            message: _dict.alertCpuUsageHigh,
          ),
        ),
        _AlertRuleSpec(
          level: AlertLevel.warning,
          rule: AlertRule(
            key: 'cpu.temperature',
            comparator: AlertComparator.gte,
            threshold: 85,
            message: _dict.alertCpuTempHigh,
          ),
        ),
        _AlertRuleSpec(
          level: AlertLevel.warning,
          rule: AlertRule(
            key: 'battery.temperature',
            comparator: AlertComparator.gte,
            threshold: 45,
            message: _dict.alertBatteryTempHigh,
          ),
        ),
        _AlertRuleSpec(
          level: AlertLevel.critical,
          rule: AlertRule(
            key: 'battery.temperature',
            comparator: AlertComparator.gte,
            threshold: 50,
            message: _dict.alertBatteryTempCritical,
          ),
        ),
        _AlertRuleSpec(
          level: AlertLevel.warning,
          rule: AlertRule(
            key: 'battery.level',
            comparator: AlertComparator.lte,
            threshold: 15,
            message: _dict.alertBatteryLow,
            cooldownMs: 10 * 60 * 1000,
          ),
        ),
      ];

  /// 依据本机快照评估告警；同规则在冷却窗口内不重复入库。
  /// 同一指标越临界值时只保留最高级别，避免 warning / critical 重复提醒。
  void _evaluateAlerts(
      String deviceId, List<TelemetryMetric> metrics, int now) {
    if (metrics.isEmpty) return;
    final byKey = {for (final m in metrics) m.key: m};
    final hits = <String, _AlertRuleSpec>{};
    for (final spec in _defaultAlertRules()) {
      final metric = byKey[spec.rule.key];
      if (metric == null || !spec.rule.matches(metric.value)) continue;
      final prev = hits[spec.rule.key];
      if (prev == null || _levelRank(spec.level) > _levelRank(prev.level)) {
        hits[spec.rule.key] = spec;
      }
    }
    for (final spec in hits.values) {
      final metric = byKey[spec.rule.key]!;
      final cooldownKey = '$deviceId:${spec.rule.key}:${spec.rule.threshold}';
      final last = _alertsStore.lastAlertAt(cooldownKey) ?? 0;
      if (now - last < spec.rule.cooldownMs) continue;
      _alertsStore.markAlerted(cooldownKey, now);
      addAlert(AlertEvent(
        timestamp: now,
        deviceId: deviceId,
        key: spec.rule.key,
        level: spec.level,
        message: spec.rule.message,
        value: metric.value,
      ));
    }
  }

  static int _levelRank(AlertLevel level) => switch (level) {
        AlertLevel.critical => 2,
        AlertLevel.warning => 1,
        AlertLevel.info => 0,
      };

  /// 待确认配对邀请的最长等待时间；超时未响应则自动清理，避免长期挂起。
  static const Duration _pairingTtl = Duration(seconds: 60);

  /// 本机发出邀请终态（已接受 / 已拒绝）的回显保留时长。
  static const Duration _outgoingFinalTtl = Duration(minutes: 5);

  /// 清理超过 TTL 仍处于 pending 状态的配对邀请；发出表终态按更宽时限清理。
  void _pruneExpiredPairings(int now) {
    final expired = _pendingPairings
        .where((r) =>
            r.status == PairingStatus.pending &&
            now - r.createdAt > _pairingTtl.inMilliseconds)
        .map((r) => r.requestId)
        .toSet();
    if (expired.isNotEmpty) {
      _pendingPairings.removeWhere((r) => expired.contains(r.requestId));
    }
    _outgoingPairings.removeWhere((r) {
      final ttl = r.status == PairingStatus.pending
          ? _pairingTtl.inMilliseconds
          : _outgoingFinalTtl.inMilliseconds;
      return now - r.createdAt > ttl;
    });
    if (expired.isNotEmpty || _outgoingPairings.isNotEmpty) _notify();
  }

  void loadDir(String peerId, DirListing listing) {
    _fileStore.loadDir(peerId, listing);
    _notify();
  }

  void upsertTransfer(FileTransferTask task) {
    _fileStore.upsertTransfer(task);
    _scheduleHistorySave();
    _notify();
  }

  /// 历史首次读取完成的 future：测试等它，界面不等（历史晚到一帧不影响操作）。
  Future<void> get transferHistoryLoaded => _historyLoaded;

  /// 把上次的历史读回内存：只补「还没有同 id 任务」的条目，不覆盖本次会话的实时状态。
  Future<void> _restoreTransferHistory() async {
    final store = _transferHistory;
    if (store == null) return;
    final saved = await store.load();
    if (saved.isEmpty || _disposed) return;
    for (final task in saved) {
      final existing = _fileStore.transfers.any((t) => t.taskId == task.taskId);
      if (!existing) _fileStore.upsertTransfer(task);
    }
    _notify();
  }

  /// 攒 600ms 再写一次历史，避免每帧进度都触发磁盘写。
  void _scheduleHistorySave() {
    if (_transferHistory == null || _disposed) return;
    _historySaveTimer?.cancel();
    _historySaveTimer = Timer(const Duration(milliseconds: 600), () {
      _historySaveTimer = null;
      unawaited(_transferHistory.save(_fileStore.transfers));
    });
  }

  // ---------------------------------------------------------------------------
  // 跨设备文件传输：分片走信令通道（JSON + base64），断点续传由分片自带偏移
  // ---------------------------------------------------------------------------

  /// 收件目录：默认为系统临时目录下的 `devicemesh_inbox`；宿主应用可在启动时
  /// 改成用户可见目录（下载目录 / 文档目录）。
  String? _transferInboxPath;

  /// 入站传输会话：taskId → 落盘代理。
  final Map<String, InboundFileSink> _inboundFiles = {};

  /// 续传探测等待器：taskId → 等待对端回报「已收字节数 + 文件端口」。
  final Map<String, Completer<_ProbeReply>> _resumeWaiters = {};

  /// 收发完成确认等待器：TCP 直发后等对端回「收齐了」。
  final Map<String, Completer<int>> _completionWaiters = {};

  /// 等对端确认收齐的超时；超时即判失败（可重发，续传会接着走）。
  static const Duration fileAckTimeout = Duration(seconds: 6);

  /// 续传探测超时：对端没回就按「从头发」处理，不把传输卡住。
  static const Duration resumeProbeTimeout = Duration(milliseconds: 400);

  /// 设置收件目录；置空则回落系统临时目录。
  void configureTransferInbox(String? path) {
    _transferInboxPath = (path == null || path.trim().isEmpty) ? null : path;
  }

  /// 当前收件目录。
  Directory get transferInbox {
    final path =
        _transferInboxPath ?? '${Directory.systemTemp.path}/devicemesh_inbox';
    return Directory(path);
  }

  /// 信令通道下单片的载荷上限（base64 后约 11 KiB，避开单帧 16 KiB 上限）。
  static const int transferChunkBytes = 8 * 1024;

  /// 把本机文件发给对端。
  ///
  /// 返回初始化成功的任务；对端离线 / 通道不可用 / 源文件不存在返回 null，
  /// 不伪造任务卡。发送过程中每跨过 256 KiB 更新一次进度，避免每一片都触发
  /// 全量重建界面。
  /// [remoteName] 用来覆盖对端看到的文件名：发送目录时用它把目录结构拍平成
  /// `根目录_相对路径`，否则同名文件在接收端会互相覆盖。
  Future<FileTransferTask?> sendFileToPeer(
    String peerId,
    String localPath, {
    String? remoteName,
    String? remoteRelPath,
  }) async {
    final channel = _channel;
    if (channel == null) return null;
    final session = _sessionOf(peerId);
    if (session == null || !session.online) return null;
    final source = File(localPath);
    if (!await source.exists()) return null;
    final total = await source.length();
    final name = sanitizeIncomingName(remoteName ?? localPath);

    final taskId =
        'tx-${DateTime.now().microsecondsSinceEpoch}-${_randomSuffix()}';
    var task = FileTransferTask(
      taskId: taskId,
      name: name,
      remotePath: localPath,
      direction: TransferDirection.upload,
      status: TransferStatus.transferring,
      totalBytes: total,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );
    upsertTransfer(task);

    final relPath =
        (remoteRelPath == null || remoteRelPath.isEmpty) ? null : remoteRelPath;
    var probe =
        await _probeResumeOffset(peerId, taskId, name, total, relPath: relPath);
    if (probe.offset > 0 && probe.prefixCrc != null) {
      // 对端说有半截、还报了采样 CRC：拿源文件同前缀比一下。
      // 同名同长但不是同一个文件（换了版本、改过内容）就从头来，
      // 否则会拼出一个「前半旧、后半新」的坏文件——这比重新传一遍贵得多。
      final mine = await prefixCrc32(source, probe.offset);
      if (mine != probe.prefixCrc) {
        probe = await _probeResumeOffset(peerId, taskId, name, total,
            relPath: relPath, reset: true);
      }
    }
    final startOffset = probe.offset;
    if (startOffset >= total && total > 0) {
      // 对端其实已经收全了（只是没改名）：直接标记完成，不必再发一遍。
      task = task.copyWith(
        transferredBytes: total,
        status: TransferStatus.done,
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      );
      upsertTransfer(task);
      return task;
    }

    // 对端回了文件端口就直连过去：64 KiB 一片、不经 base64，吞吐比信令通道高一个量级。
    FileTcpLink? link;
    final hostPort = splitHostPort(_sessionOf(peerId)?.device.address);
    if (probe.tcpPort != null && hostPort != null) {
      try {
        link = await FileTcpLink.connect(
          host: hostPort.$1,
          port: probe.tcpPort!,
          timeout: const Duration(seconds: 3),
        );
      } catch (_) {
        link = null; // 连不上就回落信令分片，不把任务直接判死
      }
    }
    final tcp = link;
    if (tcp != null) _outboundLinks[taskId] = tcp;
    // 把实际选中的链路记到任务上：界面据此显示"直连 TCP / 信令分片"，不含糊。
    task = task.copyWith(
        carrier: tcp != null
            ? TransferCarrier.directTcp
            : TransferCarrier.signaling);
    upsertTransfer(task);

    RandomAccessFile? raf;
    try {
      raf = await source.open();
      final reader = raf;
      var lastReported = 0;
      final sender = FileChunkSender(
        taskId: taskId,
        totalSize: total,
        chunkBytes: tcp != null ? maxFileChunkBytes : transferChunkBytes,
        reader: (offset, length) async {
          await reader.setPosition(offset);
          return reader.read(length);
        },
        sink: (frame) async {
          if (tcp != null) {
            await tcp.sendFrame(frame);
            return;
          }
          await channel.sendTo(peerId, MeshMessageKind.fileChunk, {
            'taskId': taskId,
            'name': name,
            'totalBytes': total,
            if (relPath != null) 'relPath': relPath,
            'data': base64Encode(frame),
          });
        },
      );
      final sent = await sender.send(
          startOffset: startOffset,
          shouldCancel: () => _cancelRequested.contains(taskId),
          onProgress: (bytes) {
            if (bytes - lastReported < 256 * 1024 && bytes != total) return;
            lastReported = bytes;
            task = task.copyWith(transferredBytes: bytes);
            upsertTransfer(task);
          });
      if (tcp != null) {
        // 帧发完不等于对端收齐：等它回「done」再判完成，否则如实报未确认。
        await tcp.close();
        final acked =
            sent >= total ? await _awaitFileAck(taskId, total) : false;
        final peerFailed = _peerCancelReason[taskId] == 'writeFailed';
        task = task.copyWith(
          transferredBytes: sent,
          status: sent < total
              ? (peerFailed ? TransferStatus.failed : TransferStatus.canceled)
              : (acked ? TransferStatus.done : TransferStatus.failed),
          error: sent < total && peerFailed
              ? peerWriteFailureMessage(
                  _peerCancelReason[taskId], _peerCancelDetail[taskId])
              : (sent >= total && !acked ? '对端未确认收齐，可重发续传' : null),
          finishedAt: DateTime.now().millisecondsSinceEpoch,
        );
        upsertTransfer(task);
        return task;
      }
      final canceledEarly = sent < total;
      final peerFailed = _peerCancelReason[taskId] == 'writeFailed';
      task = task.copyWith(
        transferredBytes: sent,
        status: canceledEarly
            ? (peerFailed ? TransferStatus.failed : TransferStatus.canceled)
            : TransferStatus.done,
        error: canceledEarly && peerFailed ? '对端写入失败（磁盘满或权限不足），可重发续传' : null,
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      );
      upsertTransfer(task);
      return task;
    } catch (error) {
      // 取消时主动断链会让正在写的帧抛错：这属于「按用户意愿停下」，
      // 不是传输故障，别报成 failed。
      final canceled = _cancelRequested.contains(taskId);
      task = task.copyWith(
        status: canceled ? TransferStatus.canceled : TransferStatus.failed,
        error: canceled ? null : error.toString(),
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      );
      upsertTransfer(task);
      return task;
    } finally {
      _outboundLinks.remove(taskId);
      await raf?.close();
      // 取消请求是一次性的：这次停了就该清掉，别让下一次重发一开头又被取消。
      _cancelRequested.remove(taskId);
    }
  }

  /// 传输前探测：问对端「这个任务已收到多少字节」。
  ///
  /// 断点续传真正落地的地方——重发 / 断线后接着来，都靠这一步拿到真实偏移。
  /// 对端不回（旧版本、通道忙）就按 0 处理，超时不会把发送卡死。
  Future<_ProbeReply> _probeResumeOffset(
    String peerId,
    String taskId,
    String name,
    int total, {
    String? relPath,
    bool reset = false,
  }) async {
    final channel = _channel;
    if (channel == null) return const _ProbeReply(0, null);
    final completer = Completer<_ProbeReply>();
    _resumeWaiters[taskId] = completer;
    try {
      await channel.sendTo(peerId, MeshMessageKind.fileProbe, {
        'taskId': taskId,
        'name': name,
        'totalBytes': total,
        if (relPath != null) 'relPath': relPath,
        // reset：请对端把本地半截文件清掉，从头来（续传校验对不上时用）。
        if (reset) 'reset': true,
      });
    } catch (_) {
      _resumeWaiters.remove(taskId);
      return const _ProbeReply(0, null);
    }
    try {
      final reply = await completer.future.timeout(resumeProbeTimeout);
      final offset =
          reply.offset < 0 ? 0 : (reply.offset > total ? total : reply.offset);
      return _ProbeReply(offset, reply.tcpPort, reply.prefixCrc);
    } on TimeoutException {
      return const _ProbeReply(0, null);
    } finally {
      _resumeWaiters.remove(taskId);
    }
  }

  /// 探测应答：唤醒等待中的发送端。
  void handleFileProgress(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.fileCopy, MeshMessageKind.fileProgress)) {
      return;
    }
    final taskId = payload['taskId'];
    final received = payload['receivedBytes'];
    if (taskId is! String || received is! num) return;
    final value = received.toInt();
    final port =
        payload['tcpPort'] is num ? (payload['tcpPort'] as num).toInt() : null;
    if (payload['done'] == true) {
      final doneWaiter = _completionWaiters.remove(taskId);
      if (doneWaiter != null && !doneWaiter.isCompleted) {
        doneWaiter.complete(value < 0 ? 0 : value);
      }
    }
    final waiter = _resumeWaiters[taskId];
    if (waiter == null || waiter.isCompleted) return;
    final crc =
        payload['partCrc'] is num ? (payload['partCrc'] as num).toInt() : null;
    waiter.complete(_ProbeReply(value < 0 ? 0 : value, port, crc));
  }

  /// 对端要发文件前先问「我收到哪了」：按本机 `.part` 长度作答。
  Future<void> handleFileProbe(
      String from, Map<String, dynamic> payload) async {
    if (!_requireViewPermission(
        from, Permission.fileCopy, MeshMessageKind.fileProbe)) {
      return;
    }
    final channel = _channel;
    final taskId = payload['taskId'];
    if (channel == null || taskId is! String || taskId.isEmpty) return;
    final rawName =
        payload['name'] is String ? payload['name'] as String : 'received.bin';
    final relPath =
        payload['relPath'] is String ? payload['relPath'] as String : '';
    final total = payload['totalBytes'] is num
        ? (payload['totalBytes'] as num).toInt()
        : null;

    await transferInbox.create(recursive: true);
    final sink = InboundFileSink(
      taskId: taskId,
      name: rawName,
      directory: transferInbox,
      expectedTotalSize: total,
      relativePath: relPath,
    );
    if (payload['reset'] == true) {
      // 对端说「续传对不上」：把半截文件删掉，别再拿旧内容续。
      final part = File(sink.partPath);
      if (await part.exists()) await part.delete();
    }
    final resume = await sink.prepare(totalSize: total);
    if (total != null && total > 0 && resume >= total) {
      // 已经收全了，只是没改名：这次直接收尾，让对端别再发一遍。
      await File(sink.partPath).rename(sink.finalPath);
      upsertTransfer(FileTransferTask(
        taskId: taskId,
        name: sink.safeName,
        remotePath: sink.finalPath,
        direction: TransferDirection.download,
        status: TransferStatus.done,
        transferredBytes: total,
        totalBytes: total,
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      ));
    }
    // 受理这次声明：接下来只有「声明过这个 taskId」的 TCP 连接才被认。
    _fileClaims[taskId] = _InboundFileClaim(
      peerId: from,
      name: sink.safeName,
      relativePath: relPath,
      totalBytes: total,
      expiresAt: DateTime.now().add(_fileClaimTtl),
    );
    _purgeExpiredFileClaims();

    // 起文件监听并把真实端口回给对端；起不来就只回报偏移，对端走信令分片。
    int? tcpPort;
    try {
      final server = await _ensureFileServer();
      tcpPort = server.port;
    } catch (_) {
      tcpPort = null;
    }
    // 带上已收字节的采样 CRC：对端据此确认「这半截文件确实是这个文件」。
    var partCrc = 0;
    if (resume > 0) {
      try {
        partCrc = await prefixCrc32(File(sink.partPath), resume);
      } catch (_) {
        partCrc = 0;
      }
    }
    await channel.sendTo(from, MeshMessageKind.fileProgress, {
      'taskId': taskId,
      'receivedBytes': resume,
      if (tcpPort != null) 'tcpPort': tcpPort,
      if (resume > 0) 'partCrc': partCrc,
    });
  }

  /// 声明有效期：超过这个时间还没连过来就作废，别让旧 taskId 一直可写。
  static const Duration _fileClaimTtl = Duration(minutes: 10);

  void _purgeExpiredFileClaims() {
    final now = DateTime.now();
    _fileClaims.removeWhere((_, claim) => claim.expiresAt.isBefore(now));
  }

  /// 懒启动文件 TCP 监听；bind 结果缓存，重复调用复用同一 socket。
  Future<ServerSocket> _ensureFileServer() {
    final ready = _fileServerReady;
    if (ready != null) return ready;
    final binder = _fileServerBinder;
    final next = (binder != null
            ? binder(fileTcpPort)
            : ServerSocket.bind(
                InternetAddress.anyIPv4,
                fileTcpPort,
                shared: true,
              ))
        .then((server) {
      _fileServer = server;
      _fileServerSub = server.listen(_acceptInboundFileSocket);
      return server;
    });
    _fileServerReady = next;
    return next;
  }

  /// 受理入站文件连接：只认已声明过的 taskId，其余连接读完即关闭。
  void _acceptInboundFileSocket(Socket socket) {
    _purgeExpiredFileClaims();
    final link = FileTcpLink.fromSocket(socket);
    final taskIdRef = <String>[];
    // 分片必须严格串行落盘：异步回调并发执行会让写入偏移乱序，半路就被判失败。
    // 这里用一条 Future 链把每帧排队，帧序即落盘序，与信令通道那条路一致。
    var queue = Future<void>.value();
    late final StreamSubscription<Uint8List> sub;
    sub = link.frames.listen(
      (frame) {
        queue = queue.then((_) async {
          final chunk = decodeFileChunk(frame);
          if (chunk == null) return; // 脏帧跳过，不中断整条链路
          final claim = _fileClaims[chunk.taskId];
          if (claim == null) {
            // 没声明过：不落盘、不建任务卡，直接断链。
            await sub.cancel();
            await link.close();
            return;
          }
          if (taskIdRef.isEmpty) {
            taskIdRef.add(chunk.taskId);
            _fileLinks[chunk.taskId] = link;
          }
          await _ingestChunkFrame(claim.peerId, frame,
              name: claim.name,
              relativePath: claim.relativePath,
              total: claim.totalBytes,
              carrier: TransferCarrier.directTcp);
        }).catchError((Object _) {
          // 单帧出错不影响后续帧：错误已经在任务卡上体现。
        });
      },
      onError: (Object _) {},
      onDone: () {
        unawaited(queue.then((_) async {
          final id = taskIdRef.isEmpty ? null : taskIdRef.first;
          if (id != null) _fileClaims.remove(id);
          await link.close();
        }));
      },
    );
  }

  /// 等对端回「收齐了」。
  Future<bool> _awaitFileAck(String taskId, int total) async {
    final completer = Completer<int>();
    _completionWaiters[taskId] = completer;
    try {
      final acked = await completer.future.timeout(fileAckTimeout);
      return acked >= total;
    } on TimeoutException {
      return false;
    } finally {
      _completionWaiters.remove(taskId);
    }
  }

  String _randomSuffix() {
    final random = Random();
    return random.nextInt(1 << 32).toRadixString(16);
  }

  /// 入站分片：校验 fileCopy 权限后按偏移落盘，收齐改名。
  ///
  /// 与发送端对称：分片自带偏移/总长/CRC，因此断线重连后从 `.part` 长度续传
  /// 也能接上。文件名由 [sanitizeIncomingName] 逐段清洗，子目录也被限制在收件箱
  /// 内部（`..` / 绝对路径 / 盘符全部丢弃、限深 4 层），对端无法写到收件箱之外。
  Future<void> handleInboundFileChunk(
      String from, Map<String, dynamic> payload) async {
    if (!_requireViewPermission(
        from, Permission.fileCopy, MeshMessageKind.fileChunk)) {
      return;
    }
    final taskId = payload['taskId'];
    final data = payload['data'];
    if (taskId is! String ||
        taskId.isEmpty ||
        data is! String ||
        data.isEmpty) {
      return;
    }
    Uint8List frame;
    try {
      frame = base64Decode(data);
    } catch (_) {
      return;
    }
    final name =
        payload['name'] is String ? payload['name'] as String : 'received.bin';
    final total = payload['totalBytes'] is num
        ? (payload['totalBytes'] as num).toInt()
        : null;
    final relPath =
        payload['relPath'] is String ? payload['relPath'] as String : '';
    await _ingestChunkFrame(from, frame,
        name: name, relativePath: relPath, total: total);
  }

  /// 分片落盘的核心：信令 base64 与 TCP 直发两条路共用，避免两套校验逻辑走偏。
  Future<void> _ingestChunkFrame(String from, Uint8List frame,
      {required String name,
      String relativePath = '',
      int? total,
      TransferCarrier carrier = TransferCarrier.signaling}) async {
    final chunk = decodeFileChunk(frame);
    if (chunk == null) return;
    final taskId = chunk.taskId;
    // 本机已经叫停这条：对端可能还在路上的分片一律丢弃，别把取消变成假象。
    if (_canceledInbound.contains(taskId)) return;

    var sink = _inboundFiles[taskId];
    if (sink == null) {
      await transferInbox.create(recursive: true);
      final fresh = InboundFileSink(
        taskId: taskId,
        name: name,
        directory: transferInbox,
        expectedTotalSize: total,
        relativePath: relativePath,
      );
      // 目录里已有同名 `.part`：接上它的长度，别从头覆盖已收到的半截数据。
      final existingPart = await fresh.prepare(totalSize: total);
      if (existingPart > 0) fresh.resumeFrom(existingPart);
      sink = fresh;
      _inboundFiles[taskId] = sink;
      _inboundPeer[taskId] = from;
    }

    await transferInbox.create(recursive: true);
    var existing = false;
    for (final item in _fileStore.transfers) {
      if (item.taskId == taskId) {
        existing = true;
        break;
      }
    }
    if (!existing) {
      upsertTransfer(FileTransferTask(
        taskId: taskId,
        name: sink.safeName,
        remotePath: sink.finalPath,
        direction: TransferDirection.download,
        status: TransferStatus.transferring,
        carrier: carrier,
        totalBytes: total ?? 0,
        startedAt: DateTime.now().millisecondsSinceEpoch,
      ));
    }

    AssembledChunk result;
    try {
      result = await sink.accept(frame);
      // 写这块数据期间用户点了取消：这次落盘已经无效，别再把任务状态改回去。
      if (_canceledInbound.contains(taskId)) return;
    } on FormatException {
      return;
    } catch (error) {
      // 偏移不连续（StateError）、磁盘满 / 无权限（FileSystemException）都在这：
      // 本次传输作废，明确报失败而不是留个坏文件，也不让异常冒成未处理错误。
      _inboundFiles.remove(taskId);
      // 后续分片别再重建会话，否则会在坏状态上反复重试。
      _canceledInbound.add(taskId);
      try {
        await sink.abort();
      } catch (_) {
        // 句柄关不掉也不影响任务状态：.part 留着，重发时按它能续传。
      }
      // 归类一次：磁盘满让用户去清空间，没权限让用户换收件目录，
      // 都是能照着做的动作，比甩一句 FileSystemException 有用。
      final failure = classifyWriteFailure(error);
      upsertTransfer(FileTransferTask(
        taskId: taskId,
        name: sink.safeName,
        remotePath: sink.finalPath,
        direction: TransferDirection.download,
        status: TransferStatus.failed,
        error: writeFailureMessage(failure),
        totalBytes: total ?? 0,
        finishedAt: DateTime.now().millisecondsSinceEpoch,
      ));
      // 告诉发送端别白发了：它收到就在下一个分片边界停手，
      // `detail` 让它显示同一句原因。
      final channel = _channel;
      if (channel != null) {
        await channel.sendTo(from, MeshMessageKind.fileCancel, {
          'taskId': taskId,
          'reason': 'writeFailed',
          'detail': writeFailureCode(failure),
        });
      }
      return;
    }

    switch (result.outcome) {
      case ChunkOutcome.accepted:
        upsertTransfer(FileTransferTask(
          taskId: taskId,
          name: sink.safeName,
          remotePath: sink.finalPath,
          direction: TransferDirection.download,
          status: sink.isComplete
              ? TransferStatus.done
              : TransferStatus.transferring,
          carrier: carrier,
          transferredBytes: sink.receivedBytes,
          totalBytes: total ?? sink.receivedBytes,
          startedAt: DateTime.now().millisecondsSinceEpoch,
          finishedAt:
              sink.isComplete ? DateTime.now().millisecondsSinceEpoch : null,
        ));
        if (sink.isComplete) {
          _inboundFiles.remove(taskId);
          _fileClaims.remove(taskId);
          _inboundPeer.remove(taskId);
          // 收件箱是「暂存」，用户真正想放的地方可能是相册 / 下载目录：
          // 配了接收目录就顺手导出一份，路径记进任务备注（失败只留审计不报错）。
          unawaited(_exportToSafInbox(
            taskId: taskId,
            path: sink.finalPath,
            dirs: sink.safeDirs,
            name: sink.safeName,
          ));
          // 告诉发送端「真收齐了」：TCP 直发的任务靠这条回执才判完成。
          final channel = _channel;
          final received = total ?? sink.receivedBytes;
          if (channel != null) {
            await channel.sendTo(from, MeshMessageKind.fileProgress, {
              'taskId': taskId,
              'receivedBytes': received,
              'done': true,
            });
          }
        }
      case ChunkOutcome.outOfOrder:
        // 偏移对不上：把「我收到哪了」回给对方，它下次按这个偏移重发即可。
        final channel = _channel;
        if (channel != null) {
          await channel.sendTo(from, MeshMessageKind.fileProgress, {
            'taskId': taskId,
            'receivedBytes': sink.receivedBytes,
          });
        }
        break;
      case ChunkOutcome.incomplete:
      case ChunkOutcome.checksumMismatch:
      case ChunkOutcome.overflowsFile:
      case ChunkOutcome.wrongTask:
        // 分片不对：保留 `.part` 与会话，等对端按当前进度重发，不写坏文件。
        break;
      case ChunkOutcome.alreadyComplete:
        _inboundFiles.remove(taskId);
    }
  }

  /// 读当前接收目录（Android SAF）；平台不支持时返回 none。
  Future<SafIncomingDirInfo> incomingDirInfo() => _safIncomingDir.info();

  /// 拉起系统文件夹选择器选接收目录。
  Future<SafIncomingDirInfo> pickIncomingDir() async {
    final info = await _safIncomingDir.pick();
    _notify();
    return info;
  }

  /// 取消接收目录并释放持久化授权。
  Future<SafIncomingDirInfo> clearIncomingDir() async {
    final info = await _safIncomingDir.clear();
    _notify();
    return info;
  }

  /// 手动把一个已完成的下载任务导出到接收目录（返回展示路径，失败 null）。
  Future<String?> exportTransferToIncomingDir(String taskId) async {
    final task =
        _fileStore.transfers.where((t) => t.taskId == taskId).firstOrNull;
    if (task == null || task.remotePath.isEmpty) return null;
    final path = task.remotePath;
    final display = await _safIncomingDir.exportFile(
      path: path,
      relPath: _relativePathInInbox(path),
    );
    if (display != null) {
      addAudit(
        AuditEntry(
          timestamp: DateTime.now().millisecondsSinceEpoch,
          actorDeviceId: localDeviceId,
          targetDeviceId: _inboundPeer[taskId] ?? '',
          action: 'fileExportSaf',
          result: AuditResult.success,
          channel: 'local',
          summary: display,
        ),
      );
    }
    return display;
  }

  /// 收完自动导出：失败不打断传输，只在审计里留一条带原因的记录。
  Future<void> _exportToSafInbox({
    required String taskId,
    required String path,
    required List<String> dirs,
    required String name,
  }) async {
    final info = await _safIncomingDir.info();
    if (!info.usable) return;
    final relPath = dirs.isEmpty ? name : '${dirs.join('/')}/$name';
    final display =
        await _safIncomingDir.exportFile(path: path, relPath: relPath);
    final ok = display != null;
    addAudit(
      AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: taskId,
        action: 'fileExportSaf',
        result: ok ? AuditResult.success : AuditResult.failed,
        channel: 'local',
        summary: ok ? display : '导出到接收目录失败（授权失效或目录被删）',
      ),
    );
  }

  /// 从收件箱内的绝对路径反推相对路径（喂给 SAF 建同样的层级）。
  String _relativePathInInbox(String absolutePath) {
    final root = transferInbox.path;
    if (!absolutePath.startsWith(root))
      return absolutePath.split(Platform.pathSeparator).last;
    final rel = absolutePath.substring(root.length);
    return rel
        .replaceAll(Platform.pathSeparator, '/')
        .replaceAll(RegExp(r'^/+'), '');
  }

  // ---------------------------------------------------------------------------
  // 本机真实采集
  // ---------------------------------------------------------------------------

  /// 启动本机周期采集；间隔由 [interval] 指定。未注入采集器时不启动。
  void startLocalPolling({
    Duration interval = const Duration(seconds: 5),
    Duration collectTimeout = const Duration(seconds: 3),
  }) {
    final collector = _localCollector;
    if (collector == null) return;
    _collectTimeout = collectTimeout;
    _collectLocal();
    _localTimer?.cancel();
    _localTimer = Timer.periodic(interval, (_) => _collectLocal());
  }

  /// 给采集动作套超时兜底：超时回落 [fallback]，定时器纳入可取消清单，
  /// 退出 / dispose 时统一取消，不残留挂起定时器。
  Future<T> _collectWithTimeout<T>(
    Future<T> Function() action,
    T fallback,
  ) {
    final completer = Completer<T>();
    late final Timer timer;
    timer = Timer(_collectTimeout, () {
      if (!completer.isCompleted) completer.complete(fallback);
    });
    _pendingTimers.add(timer);

    void settle() {
      timer.cancel();
      _pendingTimers.remove(timer);
    }

    action().then((value) {
      if (!completer.isCompleted) completer.complete(value);
      settle();
    }, onError: (Object error, StackTrace stack) {
      settle();
      if (!completer.isCompleted) completer.completeError(error, stack);
    });

    return completer.future;
  }

  Future<void> _collectLocal() async {
    final collector = _localCollector;
    if (collector == null || _localBusy) return;
    _localBusy = true;
    // 单轮采集超时兜底：原生桥接若一轮不回包，不永久占用轮询锁，
    // 回落空态并释放 busy，下一轮自动重试，避免链路状态长期卡在建立中。
    try {
      final metricsFuture = _collectWithTimeout(
        collector.collect,
        <TelemetryMetric>[],
      );
      final processesFuture = _collectWithTimeout(
        collector.collectProcesses,
        <ProcessEntry>[],
      );
      final bluetoothFuture = _collectWithTimeout(
        collector.collectBluetooth,
        <BluetoothDevice>[],
      );
      final mediaFuture = _collectWithTimeout(
        collector.collectMediaState,
        null,
      );
      final summaryFuture = _collectWithTimeout(
        collector.collectSummary,
        const SystemSummary(),
      );
      final metrics = await metricsFuture;
      final processes = await processesFuture;
      final bluetooth = await bluetoothFuture;
      final media = await mediaFuture;
      final summary = await summaryFuture;
      final now = DateTime.now().millisecondsSinceEpoch;
      pushTelemetry(TelemetryPacket(
        deviceId: localDeviceId,
        timestamp: now,
        metrics: metrics,
      ));
      replaceProcesses(localDeviceId, processes);
      replaceBluetooth(localDeviceId, bluetooth);
      if (media != null) replaceMedia(localDeviceId, media);
      replaceSummary(localDeviceId, summary);
      _evaluateAlerts(localDeviceId, metrics, now);
      await _reportToPeers(metrics, processes, bluetooth, media, summary);
      _setLink(MeshLinkStatus.online, null);
    } catch (e) {
      // 单次采集失败不中断周期；记录错误态，下一轮自动重试。
      _setLink(MeshLinkStatus.error, _dict.localCollectFailed(e));
    } finally {
      _localBusy = false;
    }
  }

  /// 本机指标刚被系统直接改过（音量键 / 混音器 / 亮度键）时，把这一条
  /// 立刻同步给对端，不等下一轮周期采集。
  ///
  /// 走 `telemetryPatch` 差量而不是整表 `telemetry`：整表是替换语义，
  /// 只带一条会把对端看到的其它读数一起抹掉。
  Future<void> pushLocalMetricPatch(
    String key,
    double value, {
    String? unit,
  }) async {
    _telemetry.mergeMetric(localDeviceId, key, value, unit: unit);
    _notify();
    if (!_settings.telemetryShare) return;
    final payload = {
      'metrics': [
        TelemetryMetric(key: key, value: value, unit: unit).toJson(),
      ],
    };
    for (final peer in _peers) {
      if (!peer.online) continue;
      await _sendOutbound(
        peer.device.deviceId,
        MeshMessageKind.telemetryPatch,
        payload,
        'telemetry.patch',
      );
    }
  }

  /// 把本机遥测 / 进程 / 蓝牙快照上报给所有在线对端。
  ///
  /// 关闭"遥测共享"后不再上报本机读数；能力声明仍上报，便于对端展示可用入口。
  Future<void> _reportToPeers(
    List<TelemetryMetric> metrics,
    List<ProcessEntry> processes,
    List<BluetoothDevice> devices,
    MediaState? media,
    SystemSummary summary,
  ) async {
    if (_peers.isEmpty) return;
    final shareTelemetry = _settings.telemetryShare;
    final now = DateTime.now().millisecondsSinceEpoch;
    final telemetry = TelemetryPacket(
      deviceId: localDeviceId,
      timestamp: now,
      metrics: metrics,
    );
    final processPayload = {
      'processes': processes.map((p) => p.toJson()).toList(),
    };
    final bluetoothPayload = {
      'bluetooth': devices.map((b) => b.toJson()).toList(),
    };
    for (final peer in _peers) {
      // 仅向在线对端上报；离线会话投递无意义，避免向不可达目标积压消息。
      if (!peer.online) continue;
      final pid = peer.device.deviceId;
      if (shareTelemetry) {
        await _sendOutbound(pid, MeshMessageKind.telemetry, telemetry.toJson(),
            'telemetry.push');
        await _sendOutbound(
            pid, MeshMessageKind.processes, processPayload, 'processes.push');
        await _sendOutbound(
            pid, MeshMessageKind.bluetooth, bluetoothPayload, 'bluetooth.push');
        await sendSummary(pid, summary);
      }
      if (media != null) {
        await sendMedia(pid, media);
      }
      final capability = _localCapability;
      if (capability != null) {
        await _sendOutbound(pid, MeshMessageKind.capability,
            capability.toJson(), 'capability.push');
      }
      final hardware = _localHardware;
      if (hardware != null) {
        await _sendOutbound(
            pid, MeshMessageKind.hardware, hardware.toJson(), 'hardware.push');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // 中继设备发现与信令
  // ---------------------------------------------------------------------------

  /// 经中继注册本机并启动周期心跳 / 在线列表 / 收件箱轮询。
  /// 未注入中继客户端时直接返回，不产生假对端。
  ///
  /// 首连注册失败不阻塞周期循环：Timer 照常启动，后续每轮先补注册，
  /// 网络恢复后自愈为在线，避免永久停在连接失败态。
  Future<void> startRelayDiscovery({
    Duration interval = const Duration(seconds: 10),
  }) async {
    final relay = _relay;
    if (relay == null) return;
    _setLink(MeshLinkStatus.connecting, null);
    _relayTimer?.cancel();
    await _relayTick();
    _relayTimer = Timer.periodic(interval, (_) => _relayTick());
  }

  Future<void> _relayTick() async {
    final relay = _relay;
    if (relay == null || _relayBusy) return;
    _relayBusy = true;
    try {
      // 尚未成功注册时先补注册；服务端重启 / 会话过期后亦可在此自愈。
      if (!_relayRegistered) {
        await relay.register();
        _relayRegistered = true;
      }
      await relay.heartbeat();
      final peers = await relay.fetchPeers();
      final discoveredIds = peers.map((p) => p.deviceId).toSet();
      for (final peer in peers) {
        upsertPeer(PeerSession(
          device: peer,
          status: ConnectionStatus.relay,
          lastHeartbeatAt: DateTime.now().millisecondsSinceEpoch,
        ));
      }
      // 以中继列表为准：本轮未再出现的中继对端移除；局域网直连对端由
      // 发现服务按心跳新鲜度单独管理，此处不连带删除。
      for (final existing in [..._peers]) {
        if (existing.device.channel == ChannelMode.relay &&
            !discoveredIds.contains(existing.device.deviceId)) {
          removePeer(existing.device.deviceId);
        }
      }
      // 拉取并处理收件箱信令；P2P 建链在后续通道实现中落地。
      final messages = await relay.pollInbox();
      for (final message in messages) {
        _handleInboxMessage(message);
      }
      _pruneExpiredPairings(DateTime.now().millisecondsSinceEpoch);
      _relayFailures = 0;
      _channel?.setStatus(ConnectionStatus.relay);
      _setLink(MeshLinkStatus.online, null);
    } catch (e) {
      _relayFailures++;
      _channel?.setStatus(ConnectionStatus.disconnected);
      _setLink(
          MeshLinkStatus.offline, _dict.relayLinkException(_relayFailures, e));
    } finally {
      _relayBusy = false;
    }
  }

  // ---------------------------------------------------------------------------
  // 局域网自动发现（同网段广播宣告 + 监听，无需手动填 IP）
  // ---------------------------------------------------------------------------

  /// 启动局域网宣告与监听，周期刷新同网可达对端。未注入发现服务时直接返回。
  Future<void> startLanDiscovery({
    Duration interval = const Duration(seconds: 3),
  }) async {
    final lan = _lan;
    if (lan == null) return;

    // 本地网络 / 附近设备权限是 UDP 本地发包的前提；未授予时直接发起发现
    // 会被系统拦成 EPERM。先经原生桥校验，必要时拉起授权，未授予则给出
    // 可读提示并保留中继 / 手动直连兜底，不再裸露底层异常。
    final localNetworkOk = await _ensureLocalNetworkPermission();
    if (!localNetworkOk) {
      final note = _localNetworkPermissionNote ?? _dict.permissionNotGranted;
      _setLanStatus(note);
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: localDeviceId,
        action: 'lan.discovery',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'lan-permission',
        channel: 'lan',
        summary: note,
        requestId: 'lan-perm-${DateTime.now().microsecondsSinceEpoch}',
      ));
      return;
    }

    lan.onLog = _onLanDiscoveryLog;
    try {
      await lan.start();
      _setLanStatus(
        _dict.lanDiscoveryRunning(lan.port),
      );
      _lanTick();
      _lanTimer?.cancel();
      _lanTimer = Timer.periodic(interval, (_) => _lanTick());
    } catch (e) {
      _setLanStatus(_dict.lanDiscoveryStartFailed(e));
      // 局域网发现失败不覆盖中继链路状态；记录审计，后续重试。
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: localDeviceId,
        action: 'lan.discovery',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'lan-error',
        channel: 'lan',
        summary: _dict.lanDiscoveryStartFailed(e),
        requestId: 'lan-${DateTime.now().microsecondsSinceEpoch}',
      ));
    }
  }

  /// 本地网络 / 附近设备权限名；与原生 MainActivity 保持一致。
  static const List<String> _localNetworkPermissions = [
    'android.permission.NEARBY_WIFI_DEVICES',
    'android.permission.ACCESS_LOCAL_NETWORK',
  ];

  /// 从原生权限状态表判断本地网络是否已授予：报告了任一本地网络权限且
  /// 全部为 true 才算授予；未报告（旧系统 / 桌面）视为授予，不阻断发现。
  static bool localNetworkGrantedFromStatus(Map<Object?, Object?> status) {
    for (final key in _localNetworkPermissions) {
      final value = status[key];
      if (value == null) continue;
      if (value == false) return false;
    }
    return true;
  }

  /// 启动发现前校验本地网络权限；未授予时拉起一次系统授权。
  /// 桥接缺失（桌面 / 未注册）按已授予处理，不阻断非 Android 平台。
  Future<bool> _ensureLocalNetworkPermission() async {
    final bridge = _platformBridge;
    if (bridge == null) {
      _localNetworkPermissionGranted = true;
      _localNetworkPermissionNote = null;
      return true;
    }
    try {
      var status = await bridge
          .invokeMethod<Map<Object?, Object?>>('getPermissionStatus');
      status ??= <Object?, Object?>{};
      var granted = localNetworkGrantedFromStatus(status);
      if (!granted) {
        final resumed = await bridge
            .invokeMethod<Map<Object?, Object?>>('requestRuntimePermissions');
        if (resumed != null) granted = localNetworkGrantedFromStatus(resumed);
      }
      _localNetworkPermissionGranted = granted;
      _localNetworkPermissionNote =
          granted ? null : _dict.permissionNotGrantedDetail;
      return granted;
    } on MissingPluginException {
      _localNetworkPermissionGranted = true;
      _localNetworkPermissionNote = null;
      return true;
    } on PlatformException {
      _localNetworkPermissionGranted = true;
      _localNetworkPermissionNote = null;
      return true;
    }
  }

  void _setLanStatus(String status) {
    _lanStatus = status;
    _notify();
  }

  /// 发现链路日志出口：错误 / 异常入审计，常规运行状态仅更新可观测状态，避免审计刷屏。
  void _onLanDiscoveryLog(String message) {
    _setLanStatus(message);
    if (!isDiscoveryErrorLog(message)) return;
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'lan.discovery',
      permission: null,
      result: AuditResult.failed,
      errorCode: 'lan-log',
      channel: 'lan',
      summary: message,
      requestId: 'lan-${DateTime.now().microsecondsSinceEpoch}',
    ));
  }

  void _lanTick() {
    final lan = _lan;
    if (lan == null) return;
    final peers = lan.discoverPeers();
    final discoveredIds = peers.map((p) => p.deviceId).toSet();
    for (final peer in peers) {
      upsertPeer(PeerSession(
        device: peer,
        status: ConnectionStatus.connected,
        lastHeartbeatAt: DateTime.now().millisecondsSinceEpoch,
      ));
      maybeConnectDirect(peer);
    }
    // 超过 TTL 未再宣告的局域网对端移除。
    for (final existing in [..._peers]) {
      if (existing.device.channel == ChannelMode.lan &&
          !discoveredIds.contains(existing.device.deviceId)) {
        removePeer(existing.device.deviceId);
      }
    }
    _pruneExpiredPairings(DateTime.now().millisecondsSinceEpoch);
  }

  /// 处理一条来自对端的通道消息（中继 / 直连通用入口）。
  Future<void> handleInboxMessage(Map<String, dynamic> message) =>
      _handleInboxMessage(message);

  /// 处理收件箱消息：按 kind 分发到遥测 / 进程 / 蓝牙 / 命令回执 / 配对 / 能力。
  Future<void> _handleInboxMessage(Map<String, dynamic> message) async {
    final from = asStringOrNull(message['from']);
    final kind = asStringOrNull(message['kind']);
    if (from == null || kind == null) return;
    // 配对邀请 / 回执走专属身份鉴权，不在此按陌生身份预建会话，避免伪造回执
    // 把不可信设备纳入网格；其余帧到达时惰性补建 / 唤醒会话。
    if (kind != MeshMessageKind.pairing) _ensurePeerOnline(from);
    _maybeAutoStartE2ee(from, kind);
    final rawPayload = message['payload'];
    final payload =
        rawPayload is Map<String, dynamic> ? rawPayload : <String, dynamic>{};

    switch (kind) {
      case MeshMessageKind.telemetry:
        _handleTelemetry(from, payload);
      case MeshMessageKind.telemetryPatch:
        _handleTelemetryPatch(from, payload);
      case MeshMessageKind.processes:
        _handleProcesses(from, payload);
      case MeshMessageKind.bluetooth:
        _handleBluetooth(from, payload);
      case MeshMessageKind.command:
        await _handleIncomingCommand(from, payload);
      case MeshMessageKind.ack:
        _handleIncomingAck(payload);
      case MeshMessageKind.pairing:
        _handlePairing(from, payload);
      case MeshMessageKind.capability:
        _handleCapability(from, payload);
      case MeshMessageKind.clipboard:
        _handleClipboard(from, payload);
      case MeshMessageKind.notification:
        _handleNotification(from, payload);
      case MeshMessageKind.media:
        _handleMedia(from, payload);
      case MeshMessageKind.displays:
        _handleDisplays(from, payload);
      case MeshMessageKind.summary:
        _handleSummary(from, payload);
      case MeshMessageKind.hardware:
        _handleHardware(from, payload);
      case MeshMessageKind.fileList:
        _handleFileList(from, payload);
      case MeshMessageKind.fileTransfer:
        _handleFileTransfer(from, payload);
      case MeshMessageKind.fileChunk:
        unawaited(handleInboundFileChunk(from, payload));
      case MeshMessageKind.fileProbe:
        unawaited(handleFileProbe(from, payload));
      case MeshMessageKind.fileProgress:
        handleFileProgress(from, payload);
      case MeshMessageKind.fileCancel:
        _handleFileCancel(from, payload);
      case MeshMessageKind.e2eeOffer:
        unawaited(_handleE2eeOffer(from, payload));
      case MeshMessageKind.e2eeReply:
        unawaited(_handleE2eeReply(from, payload));
      case MeshMessageKind.e2eeConfirm:
        unawaited(_handleE2eeConfirm(from, payload));
      default:
        final unknownLabel = _channelLabelOf(from);
        addAudit(AuditEntry(
          timestamp: DateTime.now().millisecondsSinceEpoch,
          actorDeviceId: localDeviceId,
          targetDeviceId: from,
          action: 'signal:${kind == '' ? 'message' : kind}',
          permission: null,
          result: AuditResult.success,
          errorCode: null,
          channel: unknownLabel,
          summary: _dict.unknownSignalFrom(from),
          requestId: '$unknownLabel-${DateTime.now().microsecondsSinceEpoch}',
        ));
    }
  }

  void _handleTelemetry(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.telemetry)) {
      return;
    }
    TelemetryPacket packet;
    try {
      packet = TelemetryPacket.fromJson(payload);
    } catch (_) {
      return;
    }
    _channel?.emitTelemetry(packet);
    pushTelemetry(packet);
  }

  /// 单键遥测补丁：只合并收到的键，其余读数与历史缓冲保持不动。
  ///
  /// 用整表 `telemetry` 送单条会让接收端只剩这一项（整表是替换语义），
  /// 所以音量 / 亮度这类「本机被直接改了一下」必须走补丁。
  void _handleTelemetryPatch(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.telemetryPatch)) {
      return;
    }
    final raw = payload['metrics'];
    if (raw is! List) return;
    var merged = false;
    for (final e in raw.whereType<Map>()) {
      final key = asStringOrNull(e['key']);
      final value = e['value'];
      if (key == null || value is! num) continue;
      _telemetry.mergeMetric(
        from,
        key,
        value.toDouble(),
        unit: asStringOrNull(e['unit']),
      );
      merged = true;
    }
    if (merged) _notify();
  }

  void _handleProcesses(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.processes)) {
      return;
    }
    final raw = payload['processes'];
    if (raw is! List) return;
    final processes = <ProcessEntry>[];
    for (final e in raw.whereType<Map>()) {
      try {
        processes.add(ProcessEntry.fromJson(e.cast<String, dynamic>()));
      } catch (_) {
        // 脏条目跳过：避免单条坏数据导致整批进程列表被丢弃。
      }
    }
    replaceProcesses(from, processes);
  }

  void _handleBluetooth(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.bluetooth)) {
      return;
    }
    final raw = payload['bluetooth'];
    if (raw is! List) return;
    final devices = <BluetoothDevice>[];
    for (final e in raw.whereType<Map>()) {
      try {
        devices.add(BluetoothDevice.fromJson(e.cast<String, dynamic>()));
      } catch (_) {
        // 脏条目跳过：避免单条坏数据导致整批蓝牙列表被丢弃。
      }
    }
    replaceBluetooth(from, devices);
  }

  PeerSession? _sessionOf(String peerId) {
    for (final p in _peers) {
      if (p.device.deviceId == peerId) return p;
    }
    return null;
  }

  /// 生成对端连接诊断：汇总可见性、在线态、通道类型、控制通道与最近错误，
  /// 给出可操作的排查建议。不发起新的网络请求。
  ConnectionDiagnostics diagnosticsFor(String peerId) {
    final peer = _sessionOf(peerId);
    final seen = peer != null;
    final online = peer?.device.online ?? false;
    final channel = peer?.device.channel ?? ChannelMode.unknown;
    final hasChannel = _channel != null;

    AuditEntry? lastFailed = _auditLog.lastFailedFor(peerId);

    final issues = <DiagnosticIssue>[];
    if (!seen) {
      issues.add(DiagnosticIssue(
        code: 'peer-not-seen',
        message: _dict.diagPeerNotSeen,
        severity: DiagnosticSeverity.error,
      ));
    } else if (!online) {
      issues.add(DiagnosticIssue(
        code: 'peer-offline',
        message: _dict.diagPeerOffline,
        severity: DiagnosticSeverity.warn,
      ));
    } else {
      if (!hasChannel) {
        issues.add(DiagnosticIssue(
          code: 'no-control-channel',
          message: _dict.diagNoChannel,
          severity: DiagnosticSeverity.warn,
        ));
      }
      if (channel == ChannelMode.relay) {
        issues.add(DiagnosticIssue(
          code: 'via-relay',
          message: _dict.diagViaRelay,
          severity: DiagnosticSeverity.info,
        ));
      }
      final session = peer;
      final cap = session.capability;
      if (cap == null) {
        issues.add(DiagnosticIssue(
          code: 'capability-missing',
          message: _dict.diagCapabilityMissing,
          severity: DiagnosticSeverity.warn,
        ));
      } else if (cap.supportedCommands.isEmpty) {
        issues.add(DiagnosticIssue(
          code: 'peer-catalog-empty',
          message: _dict.diagPeerCatalogEmpty,
          severity: DiagnosticSeverity.warn,
        ));
      }
      final level = session.device.permissions.level;
      if (level == null || level == PermissionLevel.basic) {
        issues.add(DiagnosticIssue(
          code: 'permission-basic',
          message: _dict.diagPermissionBasic,
          severity: DiagnosticSeverity.warn,
        ));
      }
      if (hasChannel) {
        issues.add(DiagnosticIssue(
          code: 'healthy',
          message: _dict.diagHealthy,
          severity: DiagnosticSeverity.ok,
        ));
      }
    }

    return ConnectionDiagnostics(
      peerId: peerId,
      peerSeen: seen,
      peerOnline: online,
      channel: channel,
      hasControlChannel: hasChannel,
      lastError: lastFailed?.errorCode,
      issues: issues,
    );
  }

  /// 链路在线态翻转时，同步外设会话：离线断线进入重连，恢复后回到在线。
  /// 非在线 / 终态会话由控制器内部守卫忽略。翻转同时丢弃该会话采样窗口，
  /// 避免上一段会话的字节 / 帧数残留串入重连后的质量估算（D-03.2）。
  ///
  /// 关键：**恢复不是把状态改回 active 就算完**。对端侧车在断链时可能已经把
  /// 采集 / 渲染停了，本地只写 active 就是「卡片一片绿、实际没声音」的假绿。
  /// 所以对端重新上线后要先按原入参重发 `peripheralStart`，回执成功才 restore；
  /// 失败按退避再试，次数到上限才落 error 并如实报「已重试 N 次」。
  void _syncPeripheralLinkState(String peerId, bool wasOnline, bool isOnline) {
    if (wasOnline == isOnline) return;
    for (final entry in _peripheralControllers.entries) {
      if (!entry.key.startsWith('$peerId:')) continue;
      if (!wasOnline && isOnline) {
        _streamSamples.remove(entry.key);
        _latestVideoFrames.remove(entry.key);
        _lastVideoNotifyAt.remove(entry.key);
        // 立刻走一次真实重发：不用等用户点，也不用等下一次心跳。
        _recoveryFailures.remove(entry.key);
        unawaited(_attemptPeripheralRecovery(entry.key));
      } else if (wasOnline && !isOnline) {
        entry.value.reconnect();
        _streamSamples.remove(entry.key);
        _schedulePeripheralRecovery(entry.key);
      }
    }
  }

  /// 按退避策略排一次恢复重试；到上限则落 error 并停止自动恢复。
  void _schedulePeripheralRecovery(String key) {
    if (_recoveryTimers.containsKey(key)) return;
    if (!_peripheralControllers.containsKey(key)) return;
    if (!_peripheralLaunches.containsKey(key)) return;
    final failures = _recoveryFailures[key] ?? 0;
    final decision = planRecovery(_recoveryPolicy, failures);
    if (decision.giveUp) {
      _cancelRecovery(key);
      final controller = _peripheralControllers[key];
      controller?.fail(_dict.peripheralRecoveryGaveUp(failures));
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: key.split(':').first,
        action: 'peripheral.recover',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'recover-exhausted',
        channel: 'unknown',
        summary: _dict.peripheralRecoveryGaveUp(failures),
        requestId: 'recover-$key-${DateTime.now().microsecondsSinceEpoch}',
      ));
      _notify();
      return;
    }
    final delayMs = decision.delayMs ?? 0;
    _recoveryTimers[key] = Timer(Duration(milliseconds: delayMs), () {
      _recoveryTimers.remove(key);
      unawaited(_attemptPeripheralRecovery(key));
    });
  }

  /// 真重发一次 `peripheralStart`；成功才把会话拉回 active，失败继续退避。
  Future<bool> _attemptPeripheralRecovery(String key) async {
    final controller = _peripheralControllers[key];
    final launch = _peripheralLaunches[key];
    if (controller == null || launch == null) return false;
    final state = controller.state;
    if (state == PeripheralStreamState.stopped ||
        state == PeripheralStreamState.error) {
      // 用户已放弃或已判死：不再自动重发，避免把终态翻回去骗人。
      return false;
    }
    final targetId = controller.session.peerId ?? key.split(':').first;

    // 对端还没回来时不下发、也不消耗重试次数：链路断着发任何命令都必然失败，
    // 拿它当「重连失败」会把一场短暂断网直接升级成判死。
    if (_sessionOf(targetId)?.online != true) {
      _cancelRecovery(key);
      _recoveryTimers[key] = Timer(
        Duration(milliseconds: _recoveryPolicy.delayForAttempt(1)),
        () {
          _recoveryTimers.remove(key);
          unawaited(_attemptPeripheralRecovery(key));
        },
      );
      return false;
    }

    final receipt = await sendCommand(targetId, DeviceCommand.peripheralStart, {
      'peripheral': launch.role.name,
      'direction': launch.direction.name,
      'sessionId': launch.sessionId,
      if (launch.spec != null) 'spec': launch.spec!.toJson(),
      if (launch.videoSpec != null) 'videoSpec': launch.videoSpec!.toJson(),
    });

    if (receipt.success) {
      controller.restore();
      _recoveryFailures.remove(key);
      _cancelRecovery(key);
      _streamSamples.remove(key);
      final channel = _streamChannels[key];
      if (channel != null) _wireSinkBridge(key, channel);
      _notify();
      return true;
    }

    _recoveryFailures[key] = (_recoveryFailures[key] ?? 0) + 1;
    final failures = _recoveryFailures[key]!;
    if (_recoveryPolicy.shouldGiveUp(failures)) {
      controller.fail(_dict.peripheralRecoveryGaveUp(failures));
      _cancelRecovery(key);
      addAudit(AuditEntry(
        timestamp: DateTime.now().millisecondsSinceEpoch,
        actorDeviceId: localDeviceId,
        targetDeviceId: targetId,
        action: 'peripheral.recover',
        permission: null,
        result: AuditResult.failed,
        errorCode: 'recover-exhausted',
        channel: 'unknown',
        summary: _dict.peripheralRecoveryGaveUp(failures),
        requestId: 'recover-$key-${DateTime.now().microsecondsSinceEpoch}',
      ));
      _notify();
      return false;
    }
    _schedulePeripheralRecovery(key);
    _notify();
    return false;
  }

  /// 用户手动「立即重试」：清零本轮失败计数，立刻重发一次。
  Future<bool> retryPeripheralNow(
      {String? peerId, PeripheralRole? role}) async {
    final targetId = peerId ?? selectedPeerId;
    if (targetId == null) return false;
    String? key;
    if (role != null) {
      key = _peripheralKey(targetId, role);
    } else {
      for (final candidate in _peripheralControllers.keys) {
        if (candidate.startsWith('$targetId:')) {
          key = candidate;
          break;
        }
      }
    }
    if (key == null) return false;
    _cancelRecovery(key);
    _recoveryFailures.remove(key);
    final controller = _peripheralControllers[key];
    // 已判死的会话要被重试，得先回到重连态，否则 restore 不认（error 是终态）。
    controller?.reviveForRetry();
    return _attemptPeripheralRecovery(key);
  }

  /// 恢复相关的可读状态：无恢复在跑时返回 null。
  String? peripheralRecoveryLabelOf(String peerId, PeripheralRole role) {
    final key = _peripheralKey(peerId, role);
    final failures = _recoveryFailures[key];
    if (failures == null || failures <= 0) return null;
    final waitMs = _recoveryPolicy.delayForAttempt(failures + 1);
    return _dict.peripheralRecoveryRetrying(failures, waitMs ~/ 1000);
  }

  /// 取消某会话的恢复定时器与计数。
  void _cancelRecovery(String key) {
    _recoveryTimers.remove(key)?.cancel();
    _recoveryFailures.remove(key);
  }

  PermissionSet _permissionsOf(String peerId) =>
      _sessionOf(peerId)?.device.permissions ?? PermissionSet.defaults();

  /// 审计渠道标签：按对端会话所在通道标注；无会话 / 未知通道回落 unknown。
  String _channelLabelOf(String peerId) =>
      switch (_sessionOf(peerId)?.device.channel) {
        ChannelMode.lan => 'lan',
        ChannelMode.relay => 'relay',
        _ => 'unknown',
      };

  /// 按设备 ID 查展示名；未在册返回 null（由界面回落内部标识兜底）。
  String? displayNameOf(String deviceId) =>
      _sessionOf(deviceId)?.device.info.displayName;

  /// 校验查看类消息所需权限；不足则记 denied 审计并返回 false，消息不入库。
  bool _requireViewPermission(String from, Permission permission, String kind) {
    if (_permissionsOf(from).contains(permission)) return true;
    _recordDeniedInbox(from, permission.name, kind);
    return false;
  }

  void _handleClipboard(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.clipboardSync, MeshMessageKind.clipboard)) {
      return;
    }
    ClipboardEntry entry;
    try {
      entry = ClipboardEntry.fromJson(payload);
    } catch (_) {
      return;
    }
    addClipboard(entry.copyWith(deviceId: from));
    // 同步是双向的：对端复制的内容要真的进本机剪贴板，用户才"能直接粘"。
    // 写入前记下文本，避免自己的写入被监听当成"用户刚复制"再推回去。
    final text = entry.text;
    if (_settings.clipboardSync && text != null && text.trim().isNotEmpty) {
      _lastClipboardText = text;
      unawaited(writeLocalClipboard(text));
    }
  }

  void _handleNotification(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.readNotification, MeshMessageKind.notification)) {
      return;
    }
    DeviceNotification notification;
    try {
      notification = DeviceNotification.fromJson(payload);
    } catch (_) {
      return;
    }
    addNotification(notification.copyWith(deviceId: from));
    _popLocalNotification(from, notification);
  }

  void _handleMedia(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.media)) {
      return;
    }
    MediaState state;
    try {
      state = MediaState.fromJson(payload);
    } catch (_) {
      return;
    }
    replaceMedia(from, state);
  }

  void _handleDisplays(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.displays)) {
      return;
    }
    final raw = payload['displays'];
    if (raw is! List) return;
    final displays = <DisplayInfo>[];
    for (final e in raw.whereType<Map>()) {
      try {
        displays.add(DisplayInfo.fromJson(e.cast<String, dynamic>()));
      } catch (_) {
        // 脏条目跳过：避免单条坏数据导致整批显示器列表被丢弃。
      }
    }
    replaceDisplays(from, displays);
  }

  void _handleSummary(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.summary)) {
      return;
    }
    SystemSummary summary;
    try {
      summary = SystemSummary.fromJson(payload);
    } catch (_) {
      return;
    }
    replaceSummary(from, summary);
  }

  /// 对端静态硬件快照：校验查看权限后回填到对端设备视图，其余会话状态保留。
  void _handleHardware(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.viewTelemetry, MeshMessageKind.hardware)) {
      return;
    }
    HardwareInfo hardware;
    try {
      hardware = HardwareInfo.fromJson(payload);
    } catch (_) {
      return;
    }
    // 解码后无任何可读字段（脏帧 / 空帧）视为无效，不覆盖既有快照。
    if (hardware.isEmpty) return;
    final index = _peers.indexWhere((p) => p.device.deviceId == from);
    if (index < 0) return;
    final old = _peers[index];
    _peers[index] = PeerSession(
      device: old.device.copyWith(hardware: hardware),
      capability: old.capability,
      status: old.status,
      peripheral: old.peripheral,
      lastHeartbeatAt: old.lastHeartbeatAt,
    );
    _notify();
  }

  /// 对端目录浏览清单：校验 fileRead 权限后回填本地目录清单。
  /// 目录遍历 / 原生文件选择仍由侧车承接，本方法只做解析与入库。
  void _handleFileList(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.fileRead, MeshMessageKind.fileList)) {
      return;
    }
    DirListing listing;
    try {
      listing = DirListing.fromJson(payload);
    } catch (_) {
      return;
    }
    loadDir(from, listing);
  }

  /// 跨设备文件传输任务状态：校验 fileCopy 权限后增量更新任务队列。
  /// 分片收发 / 断点续传仍由侧车承接，本方法只做解析与入库。
  void _handleFileTransfer(String from, Map<String, dynamic> payload) {
    if (!_requireViewPermission(
        from, Permission.fileCopy, MeshMessageKind.fileTransfer)) {
      return;
    }
    FileTransferTask task;
    try {
      task = FileTransferTask.fromJson(payload);
    } catch (_) {
      return;
    }
    // 空任务 ID 无法被后续增量更新 / 追踪，属脏数据，丢弃不入队。
    if (task.taskId.isEmpty) return;
    upsertTransfer(task);
  }

  /// 记录一条收件箱越权审计（业务消息不入库）。
  void _recordDeniedInbox(String from, String permission, String kind) {
    final channelLabel = _channelLabelOf(from);
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: from,
      targetDeviceId: localDeviceId,
      action: kind,
      permission: permission,
      result: AuditResult.denied,
      errorCode: CommandError.denied,
      channel: channelLabel,
      summary: _dict.permissionRejected(permission, kind),
      requestId: '$channelLabel-${DateTime.now().microsecondsSinceEpoch}',
    ));
  }

  void _handleIncomingAck(Map<String, dynamic> payload) {
    final parsed = parseAckPayload(payload);
    if (parsed == null) return;
    final (requestId, receipt) = parsed;
    _channel?.handleAck(requestId, receipt);
  }

  Future<void> _handleIncomingCommand(
    String from,
    Map<String, dynamic> payload,
  ) async {
    final parsed = parseCommandPayload(payload);
    if (parsed == null) return;
    final (:command, :args, :requestId) = parsed;

    // 权限校验 / 参数校验 / 执行 / 审计统一走 CommandDispatcher，避免双份口径。
    final dispatcher = CommandDispatcher(
      permissions: _permissionsOf(from),
      executor: _localExecutor ?? _executeLocal,
      localDeviceId: localDeviceId,
      peerDeviceId: from,
      channelLabel: _channelLabelOf(from),
      onAudit: addAudit,
    );
    final receipt = await dispatcher.dispatch(command, args, requestId);
    // 仅在权限 / 参数 / 执行通过后登记入站外设会话（待接纳）；
    // 未授权、参数非法或不支持的请求不进入待接纳表。
    if (receipt.success) {
      _registerInboundPeripheral(from, command, args);
    }
    _replyAck(from, requestId, receipt);
  }

  /// 本机执行命令：经原生桥接调系统 API；未落地的命令回执 unsupported。
  Future<CommandReceipt> _executeLocal(
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    // 外设会话启停是会话信令：由仓库会话层登记待接纳 / 停止，原生侧车
    // 无需执行；真实采集 / 回放仍由接纳后的 _nativeStartSource 承接。
    if (command == DeviceCommand.peripheralStart ||
        command == DeviceCommand.peripheralStop) {
      return CommandReceipt.ok();
    }
    // 网络唤醒（WoL 中继）：由本机在局域网里代发魔术包。这条命令不走原生，
    // 因为「同网段常开节点代发」正是它的意义——被唤醒的机器自己已经关机了。
    if (command == DeviceCommand.systemWake) {
      return _executeWakeOnLan(args);
    }
    final bridge = _platformBridge;
    if (bridge == null) {
      return CommandReceipt.failed(
        CommandError.unsupported,
        _dict.cmdChannelUnavailable,
      );
    }
    try {
      final result = await bridge.invokeMethod<Map<Object?, Object?>>(
        'executeCommand',
        {'command': command.name, 'args': args},
      );
      return _receiptFromNative(result);
    } on MissingPluginException {
      return CommandReceipt.failed(
        CommandError.unsupported,
        _dict.cmdChannelNotRegistered,
      );
    } on PlatformException catch (e) {
      return CommandReceipt.failed(
        CommandError.failed,
        e.message ?? _dict.cmdExecFailed,
      );
    }
  }

  CommandReceipt _receiptFromNative(Map<Object?, Object?>? result) {
    if (result == null) {
      return CommandReceipt.failed(
        CommandError.unsupported,
        _dict.cmdNativeUnimplemented,
      );
    }
    // 原生回执可能附带结构化数据（端点清单 / 换算后的规格），原样透传给
    // 调用方与 ack 载荷；没有 data 键就不带，避免把空表当「有数据」。
    final rawData = result['data'] ?? result['outputs'];
    return CommandReceipt(
      success: result['success'] == true,
      errorCode: asStringOrNull(result['errorCode']),
      message: asStringOrNull(result['message']),
      data: rawData is List
          ? {'outputs': rawData}
          : rawData is Map
              ? rawData.cast<String, dynamic>()
              : null,
    );
  }

  void _replyAck(String peerId, String requestId, CommandReceipt receipt) {
    unawaited(_sendOutbound(
      peerId,
      MeshMessageKind.ack,
      buildAckPayload(requestId, receipt),
      'cmd.ack',
      requireSession: false,
    ));
  }

  /// 回执 → 审计结果：成功记 success；权限拒绝记 denied；其余失败记 failed。
  AuditResult _auditResult(CommandReceipt receipt) {
    if (receipt.success) return AuditResult.success;
    if (receipt.errorCode == CommandError.denied) return AuditResult.denied;
    return AuditResult.failed;
  }

  void _handlePairing(String from, Map<String, dynamic> payload) {
    PairingRequest request;
    try {
      request = PairingRequest.fromJson(payload);
    } catch (_) {
      return;
    }
    switch (request.status) {
      case PairingStatus.pending:
        // 入站邀请身份以通道鉴权 from 为准校正：payload.peerId 不可信，
        // 避免回执发错对象或纳错对端。
        submitPairingInvite(request.copyWith(peerId: from));
      case PairingStatus.accepted:
        // 对端接受了本机邀请：以 basic 权限纳入网格。回执需来自本机记录的对端，
        // 身份不符则忽略，防止伪造回执纳入陌生设备。
        if (request.peerId != from) return;
        _adoptPeer(request);
        _pendingPairings.removeWhere((r) => r.requestId == request.requestId);
        _markOutgoing(request, PairingStatus.accepted);
        _notify();
      case PairingStatus.declined:
        // 对端拒绝：清理本机对应邀请记录。身份不符同样忽略。
        if (request.peerId != from) return;
        _pendingPairings.removeWhere((r) => r.requestId == request.requestId);
        _markOutgoing(request, PairingStatus.declined);
        _notify();
      default:
        break;
    }
  }

  /// 更新本机发出邀请的回执状态（按 requestId 匹配，回退 peerId）。
  void _markOutgoing(PairingRequest req, PairingStatus status) {
    final idx = _outgoingPairings.indexWhere(
        (r) => r.requestId == req.requestId || r.peerId == req.peerId);
    if (idx < 0) return;
    _outgoingPairings[idx] = _outgoingPairings[idx].copyWith(status: status);
  }

  /// 入站首帧到达时按对端身份惰性补建 / 唤醒会话。
  ///
  /// 直连（尤其手动直连、被连服务端）在发现与配对阶段尚未登记对端；若不在
  /// 此补建会话，后续能力 / 遥测因 `_sessionOf` 落空被丢弃。会话新建或由离线
  /// 唤醒时，立即回发本机能力声明，缩短能力握手空窗（不等 5 秒采集周期）。
  void _ensurePeerOnline(String peerId) {
    final existing = _sessionOf(peerId);
    final now = DateTime.now().millisecondsSinceEpoch;
    var needAnnounce = false;
    if (existing != null) {
      needAnnounce = !existing.online;
      if (needAnnounce) {
        upsertPeer(PeerSession(
          device: existing.device.copyWith(online: true),
          capability: existing.capability,
          status: ConnectionStatus.connected,
          lastHeartbeatAt: now,
        ));
      }
    } else {
      final device = PeerDevice(
        deviceId: peerId,
        info: DeviceInfo(
          deviceId: peerId,
          displayName: '',
          type: DeviceType.unknown,
          systemVersion: '',
        ),
        online: true,
        permissions: PermissionSet.defaults(),
        channel: ChannelMode.unknown,
      );
      upsertPeer(PeerSession(
        device: device,
        status: ConnectionStatus.connected,
        lastHeartbeatAt: now,
      ));
      needAnnounce = true;
    }
    if (needAnnounce) unawaited(_reportCapabilityTo(peerId));
  }

  /// 立即向指定在线对端回发本机能力声明。
  Future<void> _reportCapabilityTo(String peerId) async {
    final capability = _localCapability;
    if (capability == null) return;
    await _sendOutbound(peerId, MeshMessageKind.capability, capability.toJson(),
        'capability.push');
  }

  void _handleCapability(String from, Map<String, dynamic> payload) {
    DeviceCapability capability;
    try {
      capability = DeviceCapability.fromJson(payload);
    } catch (_) {
      return;
    }
    final index = _peers.indexWhere((p) => p.device.deviceId == from);
    if (index < 0) return;
    final old = _peers[index];
    _peers[index] = PeerSession(
      device: old.device,
      capability: capability,
      status: old.status,
      peripheral: old.peripheral,
      lastHeartbeatAt: old.lastHeartbeatAt,
    );
    _notify();
  }

  void _setLink(MeshLinkStatus status, String? error) {
    _linkStatus = status;
    _linkError = error;
    _notify();
  }

  // ---------------------------------------------------------------------------
  // 投屏预览 → 远端指针（绝对定位模型）
  // ---------------------------------------------------------------------------

  /// 本机手势注入（无障碍）是否可用；非 Android / 未开启 / 通道缺失返回 false。
  Future<bool> gestureControlReady() async {
    try {
      final reply =
          await _platformBridge?.invokeMethod<Object?>('gestureControlReady');
      return reply == true;
    } catch (_) {
      return false;
    }
  }

  /// 跳到系统无障碍设置页（Android）。返回是否成功拉起设置页。
  Future<bool> openAccessibilitySettings() async {
    try {
      final reply = await _platformBridge
          ?.invokeMethod<Object?>('openAccessibilitySettings');
      return reply != false;
    } catch (_) {
      return false;
    }
  }

  /// 最近一次弹本机系统通知的时刻（ms）与去重键：同一台设备同一个应用在
  /// 5 秒内只弹一次，避免对端推送密集时把通知中心刷成瀑布。
  int _lastLocalNotifyAt = 0;
  String _lastLocalNotifyKey = '';

  /// 弹一条本机系统通知（Windows 托盘气泡 / Android 通知栏）。
  ///
  /// 为什么需要：跨设备通知原先只进应用内列表——用户不在应用里就等于没收到，
  /// "手机通知流转到电脑"的价值全在「能看见」。本机桥不可用（桌面 Linux / 测试）
  /// 时如实回 false，由调用方决定是否只保留列表。
  Future<bool> showLocalNotification({
    required String title,
    required String body,
  }) async {
    final bridge = _platformBridge;
    if (bridge == null) return false;
    if (title.trim().isEmpty && body.trim().isEmpty) return false;
    try {
      final shown =
          await bridge.invokeMethod<Object?>('showLocalNotification', {
        'title': title,
        'body': body,
      });
      return shown == true;
    } catch (_) {
      return false;
    }
  }

  /// 入站通知是否值得弹本机提示：去重 + 限流 + 开关 + 平台桥都过才弹。
  void _popLocalNotification(String from, DeviceNotification notification) {
    if (!_settings.notifySync) return;
    final key = '$from|${notification.appName}|${notification.title}';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (key == _lastLocalNotifyKey &&
        nowMs - _lastLocalNotifyAt < localNotificationMinIntervalMs) {
      return;
    }
    // 滑动窗口限流：一台对端被上百个应用狂推时，不该把本机通知中心刷成瀑布。
    // 被压制的条数不丢——下次真正弹的时候用一句「另有 N 条」补上。
    _localNotifyWindow
        .removeWhere((stampMs) => nowMs - stampMs >= localNotificationWindowMs);
    if (_localNotifyWindow.length >= localNotificationWindowMax) {
      _suppressedNotifyCount += 1;
      return;
    }
    _localNotifyWindow.add(nowMs);
    _lastLocalNotifyKey = key;
    _lastLocalNotifyAt = nowMs;
    // 标题带上应用名与来源设备，一眼看清是哪台手机上的哪个应用。
    final deviceLabel = _sessionOf(from)?.device.info.displayName ?? '';
    final appLabel = notification.appName.trim();
    final titleParts = [
      if (appLabel.isNotEmpty) appLabel,
      if (deviceLabel.isNotEmpty) deviceLabel,
    ];
    var body = notification.body.trim().isEmpty
        ? notification.title
        : '${notification.title}\n${notification.body}';
    if (_suppressedNotifyCount > 0) {
      body = '另有 $_suppressedNotifyCount 条通知\n$body';
      _suppressedNotifyCount = 0;
    }
    unawaited(showLocalNotification(
      title: titleParts.isEmpty ? 'DeviceMesh' : titleParts.join(' · '),
      body: body,
    ));
  }

  /// 同一条通知的最小弹窗间隔（毫秒）。
  static const int localNotificationMinIntervalMs = 5000;

  /// 本机弹窗的限流窗口（毫秒）与窗口内上限条数。
  ///
  /// 用可写字段而不是 `static const`：测试要把窗口缩到 1ms 才能验证「压制后放开」
  /// 这条路径，时间不能造假就得让窗口可调。
  int localNotificationWindowMs = 60000;
  int localNotificationWindowMax = 6;

  /// 最近窗口内已弹的时刻（毫秒）与因超限被压制的条数。
  final List<int> _localNotifyWindow = <int>[];
  int _suppressedNotifyCount = 0;

  /// 通知使用权是否已授予本机（Android 的「通知使用权」，系统设置里单独一档）。
  ///
  /// 没有这项授权时，`notifySync` 打开的只是「愿意同步」的意向：原生读不到别的
  /// 应用的通知（`getActiveNotifications` 永远空表），所以设置页必须把真实状态
  /// 告诉用户并给跳转入口，否则用户只会觉得"开关打开了却什么都没发生"。
  /// 桥不可用 / 非 Android 平台一律回 true（Windows 无需此权限）。
  Future<bool> notificationAccessEnabled() async {
    final bridge = _platformBridge;
    if (bridge == null) return true;
    try {
      final raw =
          await bridge.invokeMethod<Object?>('isNotificationAccessEnabled');
      if (raw is bool) return raw;
      if (raw is Map) return raw['enabled'] == true;
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 跳系统「通知使用权」设置页；返回是否成功拉起（非 Android 按成功）。
  Future<bool> openNotificationSettings() async {
    final bridge = _platformBridge;
    if (bridge == null) return true;
    try {
      final opened =
          await bridge.invokeMethod<Object?>('openNotificationSettings');
      return opened == null ? true : opened == true;
    } catch (_) {
      return false;
    }
  }

  /// 某对端会话快照（公开入口）：UI 需要按对端平台 / 硬件清单决定露哪些入口。
  /// 未配对或已断开时返回 null。
  PeerSession? sessionOf(String peerId) => _sessionOf(peerId);

  /// 对端上报的显示器清单；对端还没推过硬件快照时返回空表（不编造屏数）。
  List<MonitorSpec> peerMonitors(String peerId) =>
      _sessionOf(peerId)?.device.hardware?.monitors ?? const <MonitorSpec>[];

  /// 投屏采集抓第几块屏（0 起，按虚拟屏从左到右排）；-1 = 不限（抓第一块 / 整块虚拟屏）。
  int monitorIndexForCapture = -1;

  /// 投屏采集是否把系统鼠标指针合成进画面（默认开：否则手机上看不到鼠标）。
  bool includeCursorInCapture = true;

  /// 改投屏抓的屏幕序号；负数一律按 -1（自动）。下一次 startPeripheral 生效
  /// ——已在推流的会话要重开才换屏，这里不偷偷重启别人的画面。
  void setMonitorIndexForCapture(int index) {
    final normalized = index < 0 ? -1 : index;
    if (normalized == monitorIndexForCapture) return;
    monitorIndexForCapture = normalized;
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'capture.monitor',
      permission: null,
      result: AuditResult.success,
      errorCode: null,
      channel: 'local',
      summary: normalized < 0
          ? _dict.captureTargetAutoResumed
          : _dict.captureTargetMonitor(normalized),
      requestId: 'capmon-${DateTime.now().microsecondsSinceEpoch}',
    ));
    notifyListeners();
  }

  /// 摄像头采集用前置还是后置（`front` / `back`）。
  ///
  /// Android 侧车的 `startCameraCapture` 一直接受 `spec.facing`，但 Dart 侧从来没
  /// 传过——手机当电脑摄像头时永远只能用后置。这里补上参数与入口。
  /// Windows 侧忽略该参数（桌面摄像头按设备枚举，没有前后之分）。
  String cameraFacing = 'back';

  /// 本机枚举到的摄像头（Windows 设备名 / Android cameraId）。
  List<CameraDeviceInfo> _cameraDevices = const [];
  List<CameraDeviceInfo> get cameraDevices => List.unmodifiable(_cameraDevices);

  /// 上次枚举摄像头的结果说明（空列表时给界面看原因）。
  String cameraDeviceHint = '';

  /// 刷新摄像头清单：调原生 `listCameras`，失败时清空并留原因。
  ///
  /// 只枚举不启动采集，所以可以随时调（进设置页、下拉刷新）。
  Future<void> refreshCameraDevices() async {
    Object? reply;
    try {
      reply = await _platformBridge?.invokeMethod<Object?>('listCameras');
    } catch (_) {
      // 平台侧没实现（旧版安装包 / 其他平台）：如实置空，不伪造清单。
      _cameraDevices = const [];
      cameraDeviceHint = _dict.cameraDeviceUnavailable;
      _notify();
      return;
    }
    final devices = CameraDeviceInfo.parseList(reply);
    final detail = reply is Map ? (reply['detail']?.toString() ?? '') : '';
    final selected = _settings.cameraDevice;
    _cameraDevices = devices
        .map((item) => item.copyWith(
            active: selected.isNotEmpty ? item.id == selected : item.active))
        .toList();
    cameraDeviceHint = devices.isEmpty
        ? (detail.isEmpty ? _dict.cameraDeviceEmpty : detail)
        : detail;
    _notify();
  }

  /// 曝光 / 对焦控制回执（最近一次）；界面用它显示「已生效 / 下次生效 / 不支持」。
  String cameraControlHint = '';

  /// 把曝光 / 对焦设置下发给本机原生。
  ///
  /// 没在采集时原生会只记参数（回执带 `applied=false`），下次启动生效；
  /// 不支持手动控制的平台（Windows 本轮未接 IAMCameraControl）如实回
  /// unsupported，这里把原因原样透给界面，不显示成成功。
  Future<void> applyCameraControls() async {
    final settings = _settings;
    Object? reply;
    try {
      reply = await _platformBridge?.invokeMethod<Object?>(
        'setCameraControls',
        <String, dynamic>{
          'autoExposure': settings.cameraAutoExposure,
          'exposureNs': settings.cameraExposureMs * 1000000,
          'autoFocus': settings.cameraAutoFocus,
          'focusDistance': settings.cameraFocusDip,
        },
      );
    } catch (_) {
      cameraControlHint = _dict.cameraControlUnavailable;
      _notify();
      return;
    }
    if (reply is Map) {
      final message = reply['message']?.toString() ?? '';
      if (reply['success'] == false) {
        cameraControlHint =
            message.isEmpty ? _dict.cameraControlUnavailable : message;
      } else {
        cameraControlHint =
            message.isEmpty ? _dict.cameraControlApplied : message;
      }
    } else {
      cameraControlHint = _dict.cameraControlUnavailable;
    }
    _notify();
  }

  /// 改曝光模式（自动 / 手动）并立即下发。
  void setCameraAutoExposure(bool auto) {
    if (_settings.cameraAutoExposure == auto) return;
    updateSettings(_settings.copyWith(cameraAutoExposure: auto));
    unawaited(applyCameraControls());
  }

  /// 改手动曝光时间（毫秒，1–200）并立即下发。
  void setCameraExposureMs(int ms) {
    final clamped = ms.clamp(1, 200);
    if (_settings.cameraExposureMs == clamped) return;
    updateSettings(_settings.copyWith(cameraExposureMs: clamped));
    unawaited(applyCameraControls());
  }

  /// 改对焦模式（自动 / 手动）并立即下发。
  void setCameraAutoFocus(bool auto) {
    if (_settings.cameraAutoFocus == auto) return;
    updateSettings(_settings.copyWith(cameraAutoFocus: auto));
    unawaited(applyCameraControls());
  }

  /// 改手动焦距（屈光度 0–10，越大越近）并立即下发。
  void setCameraFocusDip(double dip) {
    final clamped = dip.clamp(0.0, 10.0);
    if (_settings.cameraFocusDip == clamped) return;
    updateSettings(_settings.copyWith(cameraFocusDip: clamped));
    unawaited(applyCameraControls());
  }

  /// 选定摄像头（空串 = 跟随默认）；持久化到设置，下一次采集启动生效。
  void setCameraDevice(String id) {
    final label = _cameraDevices
        .where((item) => item.id == id)
        .map((item) => item.label)
        .firstOrNull;
    if (_settings.cameraDevice == id) return;
    updateSettings(_settings.copyWith(cameraDevice: id));
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'capture.cameraDevice',
      permission: null,
      result: AuditResult.success,
      channel: 'local',
      summary: id.isEmpty ? '摄像头跟随默认设备' : '选定摄像头：${label ?? id}',
    ));
  }

  /// 改摄像头朝向（只认 `front` / `back`，其余按后置）；下一次采集启动生效。
  void setCameraFacing(String facing) {
    final normalized = facing == 'front' ? 'front' : 'back';
    if (normalized == cameraFacing) return;
    cameraFacing = normalized;
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'capture.facing',
      permission: null,
      result: AuditResult.success,
      errorCode: null,
      channel: 'local',
      summary: normalized == 'front'
          ? _dict.captureFacingFront
          : _dict.captureFacingBack,
      requestId: 'capfac-${DateTime.now().microsecondsSinceEpoch}',
    ));
    notifyListeners();
  }

  /// 改「把鼠标指针合成进画面」开关；只影响下一次采集启动。
  void setIncludeCursorInCapture(bool include) {
    if (include == includeCursorInCapture) return;
    includeCursorInCapture = include;
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'capture.cursor',
      permission: null,
      result: AuditResult.success,
      errorCode: null,
      channel: 'local',
      summary: include ? _dict.captureCursorOn : _dict.captureCursorOff,
      requestId: 'capcur-${DateTime.now().microsecondsSinceEpoch}',
    ));
    notifyListeners();
  }

  /// 上一次投屏指针移动的下发时刻，用于 30ms 节流（≈33Hz，屏幕上不会拖影）。
  int _lastPreviewPointerAt = 0;

  /// 预览指针移动节流窗口；触摸的 move 事件比屏幕刷新还密。
  static const int previewPointerMinIntervalMs = 30;

  /// 投屏预览里的触摸/鼠标移动 → 对端绝对指针位置。
  ///
  /// [x] / [y] 是预览画面的归一化坐标（0–1）；对端把虚拟屏按比例换算成像素，
  /// 多屏合一的桌面也能点对位置。通道不可用 / 无控制权限时静默丢弃——预览上的
  /// 每次滑动都弹一条失败提示只会把界面刷满。
  Future<void> movePointerOnPreview(
    String peerId,
    double x,
    double y, {
    int? nowMs,
  }) async {
    if (!commandAvailable(peerId, DeviceCommand.pointerMove)) return;
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (now - _lastPreviewPointerAt < previewPointerMinIntervalMs) return;
    _lastPreviewPointerAt = now;
    await sendCommand(peerId, DeviceCommand.pointerMove, {
      'x': x.clamp(0.0, 1.0),
      'y': y.clamp(0.0, 1.0),
    });
  }

  /// 预览单击 → 先把指针落到该点再点击，保证点到的是看到的位置。
  Future<void> tapPointerOnPreview(
    String peerId,
    double x,
    double y, {
    String button = 'left',
    bool doubleTap = false,
  }) async {
    if (!commandAvailable(peerId, DeviceCommand.pointerTap)) return;
    _lastPreviewPointerAt = 0;
    await sendCommand(peerId, DeviceCommand.pointerMove, {
      'x': x.clamp(0.0, 1.0),
      'y': y.clamp(0.0, 1.0),
    });
    await sendCommand(peerId, DeviceCommand.pointerTap, {
      'button': button,
      if (doubleTap) 'doubleTap': true,
    });
  }

  /// 预览拖拽：start / move / end 三段都带绝对坐标，对端按住拖着走。
  Future<void> dragPointerOnPreview(
    String peerId,
    String phase,
    double x,
    double y, {
    String button = 'left',
  }) async {
    if (!commandAvailable(peerId, DeviceCommand.pointerDrag)) return;
    // 只有 move 需要节流：start / end 一旦被节流吞掉，远端鼠标就会一直按着
    // 不放（松手事件丢了），比丢几帧移动严重得多。
    if (phase == 'move') {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastPreviewPointerAt < previewPointerMinIntervalMs) return;
      _lastPreviewPointerAt = now;
    } else {
      _lastPreviewPointerAt = 0;
    }
    await sendCommand(peerId, DeviceCommand.pointerDrag, {
      'button': button,
      'phase': phase,
      'x': x.clamp(0.0, 1.0),
      'y': y.clamp(0.0, 1.0),
    });
  }

  /// 预览上的滚轮 → 对端滚动（dy 为「格」，正数向下）。
  Future<void> scrollPointerOnPreview(String peerId, double dy) async {
    if (!commandAvailable(peerId, DeviceCommand.pointerScroll)) return;
    if (dy == 0) return;
    await sendCommand(peerId, DeviceCommand.pointerScroll, {'dx': 0, 'dy': dy});
  }

  // 命令下发（真实失败 / 超时 / 去重）
  // ---------------------------------------------------------------------------

  /// 下发命令：经通道执行，结果写入审计。
  ///
  /// - 未连接通道：返回失败回执，不再报假成功；
  /// - 执行超时（10 秒）：返回 `timeout` 错误码；
  /// - 同一对端 + 命令 + 参数的在途请求合并，避免重复提交；
  /// - 通道抛异常：捕获并记失败。
  /// 把命令回执里的读数合并进遥测缓存。
  ///
  /// 只有「设置类」命令会带这个数据，且以对端读回的值为准——它才是真实生效的。
  void _applyReceiptMetrics(
    String peerId,
    DeviceCommand command,
    CommandReceipt receipt,
  ) {
    if (!receipt.success) return;
    final data = receipt.data;
    if (data == null) return;
    final key = switch (command) {
      DeviceCommand.volumeSet => 'audio.volume',
      DeviceCommand.displayBrightnessSet => 'display.brightness',
      _ => null,
    };
    if (key == null) return;
    final raw = data[key == 'audio.volume' ? 'volume' : 'brightness'];
    if (raw is! num) return;
    // 两个键都是 0-100 百分比（与遥测同口径），不做额外换算。
    _telemetry.mergeMetric(peerId, key, raw.toDouble());
  }

  Future<CommandReceipt> sendCommand(
    String peerId,
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    final session = _sessionOf(peerId);
    if (session == null || !session.online) {
      // 对端不在会话或已离线：不投递，避免把命令发给不可达目标。
      return CommandReceipt.failed(
        CommandError.failed,
        _dict.commandUnreachable(command.name),
      );
    }
    final requestId = 'req-${DateTime.now().microsecondsSinceEpoch}';
    final dedupKey = '${peerId}|${command.name}|${jsonEncode(args)}';

    final existing = _inFlight[dedupKey];
    if (existing != null) {
      return existing;
    }

    Future<CommandReceipt> run() async {
      final channel = _channel;
      if (channel == null) {
        return CommandReceipt.failed(
          CommandError.failed,
          _dict.commandChannelNotConnected(command.name),
        );
      }
      try {
        return await channel
            .sendCommand(command, args, peerId)
            .timeout(const Duration(seconds: 10));
      } on TimeoutException {
        return CommandReceipt.failed(CommandError.timeout, _dict.cmdTimeout);
      } catch (e) {
        return CommandReceipt.failed(
            CommandError.failed, _dict.commandExecException(e));
      }
    }

    final stopwatch = Stopwatch()..start();
    final future = run().whenComplete(stopwatch.stop);
    _inFlight[dedupKey] = future;
    _inFlightByPeer.putIfAbsent(peerId, () => <String>{}).add(dedupKey);
    CommandReceipt receipt;
    try {
      receipt = await future;
    } finally {
      _inFlight.remove(dedupKey);
      _inFlightByPeer[peerId]?.remove(dedupKey);
      if (_inFlightByPeer[peerId]?.isEmpty ?? false) {
        _inFlightByPeer.remove(peerId);
      }
    }

    // 回执里带真实读数的（音量 / 亮度）立刻落进指标缓存：UI 不必等 5s 遥测。
    _applyReceiptMetrics(peerId, command, receipt);

    // 往返表现留痕：诊断日志能直接区分「回执没回来」与「回来了但值不对」。
    _commandTraces[peerId] = {
      'peerId': peerId,
      'command': command.name,
      'success': receipt.success,
      if (receipt.errorCode != null) 'errorCode': receipt.errorCode,
      'latencyMs': stopwatch.elapsedMilliseconds,
      if (receipt.data != null)
        'report': Map<String, dynamic>.of(receipt.data!),
      'requestId': requestId,
      'at': DateTime.now().millisecondsSinceEpoch,
    };

    // 记录最近回执，供 UI 呈现失败 / 超时 / 无响应；完成后刷新控制中状态。
    // 若等待期间对端已解绑，不回写孤儿回执。
    if (_sessionOf(peerId) != null) _lastReceipt[peerId] = receipt;
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: peerId,
      action: command.name,
      permission: commandPermission[command]?.name,
      result: _auditResult(receipt),
      errorCode: receipt.errorCode,
      channel: _channel == null ? 'unconnected' : _channelLabelOf(peerId),
      summary: receipt.message,
      requestId: requestId,
    ));
    _notify();
    return receipt;
  }

  /// 副屏触摸回传：把扩展屏上的指针 / 文本操作下发给对端被控方。
  /// 仅放行指针 / 文本输入命令；非输入类命令不允许经此通道下发，避免越权控制。
  Future<CommandReceipt> sendPointerInput(
    String peerId,
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    const allowed = <DeviceCommand>{
      DeviceCommand.pointerMove,
      DeviceCommand.pointerTap,
      DeviceCommand.pointerScroll,
      DeviceCommand.pointerDrag,
      DeviceCommand.keyText,
    };
    if (!allowed.contains(command)) {
      return CommandReceipt.failed(
        CommandError.invalidArg,
        _dict.cmdNonInputRejected,
      );
    }
    return sendCommand(peerId, command, args);
  }

  /// 触发本机卸载：经原生桥接调起系统卸载流程。
  ///
  /// 未注入原生桥接（如桌面侧车未落地）时返回 `unsupported` 失败回执，
  /// 不再展示占位流程；成功触发由原生侧系统弹窗承接。
  Future<CommandReceipt> uninstallSelf() async {
    final bridge = _platformBridge;
    if (bridge == null) {
      final receipt = CommandReceipt.failed(
        CommandError.unsupported,
        _dict.uninstallNotSupported,
      );
      _auditUninstall(receipt);
      return receipt;
    }
    try {
      await bridge.invokeMethod<bool>('uninstallApp');
      final receipt = CommandReceipt.ok(_dict.uninstallInvoked);
      _auditUninstall(receipt);
      return receipt;
    } on MissingPluginException {
      final receipt = CommandReceipt.failed(
          CommandError.unsupported, _dict.uninstallChannelUnavailable);
      _auditUninstall(receipt);
      return receipt;
    } on PlatformException catch (e) {
      final receipt = CommandReceipt.failed(
          CommandError.failed, e.message ?? _dict.uninstallTriggerFailed);
      _auditUninstall(receipt);
      return receipt;
    }
  }

  /// 记录本机卸载动作审计；成功记 success，其余失败按回执错误分类。
  void _auditUninstall(CommandReceipt receipt) {
    addAudit(AuditEntry(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      actorDeviceId: localDeviceId,
      targetDeviceId: localDeviceId,
      action: 'uninstall',
      permission: null,
      result: _auditResult(receipt),
      errorCode: receipt.errorCode,
      channel: 'local',
      summary: receipt.message,
      requestId: 'local-${DateTime.now().microsecondsSinceEpoch}',
    ));
  }

  /// 当前选中对端的首条外设会话快照；无会话为 null（兼容单会话视图）。
  PeripheralStreamSession? get peripheralSession {
    final pid = selectedPeerId;
    if (pid == null) return null;
    for (final entry in _peripheralControllers.entries) {
      if (entry.key.startsWith('$pid:')) return entry.value.session;
    }
    return null;
  }

  /// 全部外设串流会话快照（多角色并发）。
  List<PeripheralStreamSession> get peripheralSessions =>
      _peripheralControllers.values.map((c) => c.session).toList();

  /// 等待本机决策的入站外设会话（对端要征用本机摄像头 / 麦克风 / 喇叭…）。
  ///
  /// 概览页会把它们渲染成「允许 / 拒绝」，同时由授权弹窗主动询问用户。
  List<PeripheralStreamSession> get pendingInboundPeripherals =>
      _peripheralControllers.values
          .map((c) => c.session)
          .where(
              (s) => s.consent == PeripheralConsent.pending && s.peerId != null)
          .toList();

  /// 各对端可用的音频输出端点缓存（按需刷新，不主动轮询）。
  final Map<String, List<AudioOutputEndpoint>> _audioOutputs = {};

  /// 各对端当前选定的输出端点键；空串 / 缺省表示跟随系统默认输出。
  final Map<String, String> _selectedAudioOutput = {};

  /// 最近一次拉到的端点清单；未拉过返回空表。
  List<AudioOutputEndpoint> audioOutputsOf(String peerId) =>
      _audioOutputs[peerId] ?? const [];

  /// 对端当前选定的输出端点键；跟随默认时为 null。
  String? selectedAudioOutputOf(String peerId) {
    final key = _selectedAudioOutput[peerId];
    if (key == null || key.isEmpty) return null;
    return key;
  }

  /// 拉取对端音频输出端点清单（走 `audioOutputList` 命令，结果随 ack 回传）。
  Future<CommandReceipt> refreshAudioOutputs(String peerId) async {
    final receipt = await sendCommand(
      peerId,
      DeviceCommand.audioOutputList,
      const {},
    );
    if (receipt.success) {
      _audioOutputs[peerId] = parseAudioOutputEndpoints(receipt.data);
      _notify();
    }
    return receipt;
  }

  /// 指定对端声音从哪个端点输出；[deviceId] 传 null / 空串回系统默认。
  Future<CommandReceipt> setAudioOutput(String peerId, Object? deviceId) async {
    final receipt = await sendCommand(
      peerId,
      DeviceCommand.audioOutputSet,
      {'deviceId': deviceId ?? ''},
    );
    if (receipt.success) {
      _selectedAudioOutput[peerId] = deviceId?.toString() ?? '';
      _notify();
    }
    return receipt;
  }

  /// 对端可读名字；查不到时退化为设备 ID 前 8 位，不编造名字。
  String peerLabel(String peerId) {
    final index = _peers.indexWhere((p) => p.device.deviceId == peerId);
    if (index >= 0) {
      final name = _peers[index].device.info.displayName.trim();
      if (name.isNotEmpty) return name;
    }
    return peerId.length <= 8 ? peerId : peerId.substring(0, 8);
  }

  /// 查询指定对端 + 角色的会话；无会话为 null。
  PeripheralStreamSession? peripheralSessionOf(
          String peerId, PeripheralRole role) =>
      _peripheralControllers[_peripheralKey(peerId, role)]?.session;

  /// 挂载一条会话对应的二进制码流通道；重复挂载先关闭旧通道，避免泄漏。
  /// 采集 / 回放由原生侧车接入本通道，仓库不伪造媒体管线。
  void attachStreamChannel(
      String peerId, PeripheralRole role, StreamChannel channel) {
    final key = _peripheralKey(peerId, role);
    final old = _streamChannels[key];
    if (old != null) unawaited(old.close());
    _streamChannels[key] = channel;
    _wireSinkBridge(key, channel);
  }

  /// 角色 → 媒体信封类型：摄像头 / 副屏走视频信封，其余走音频信封。
  StreamFrameKind _streamKindFor(PeripheralRole role) =>
      role == PeripheralRole.camera || role == PeripheralRole.extendedScreen
          ? StreamFrameKind.video
          : StreamFrameKind.audio;

  /// 为已激活的外设会话建立独立 TCP 媒体通道并挂载到通道表。
  ///
  /// 与信令链路隔离：媒体码流经 [mediaTcpPort] 单独连接。谁主动连出复用信令
  /// 字典序判定（设备 ID 较小一方连出）；对端仅中继可达（无直连地址）时不建
  /// 媒体通道，静默跳过。真实采集 / 编码 / 回放由原生侧车承接，本方法只装配
  /// 通道，不伪造可运行码流。多角色并发复用同一监听套接字的多路分派随原生
  /// 采集落地阶段补齐。
  Future<void> _ensureMediaChannel(
      PeripheralStreamController controller) async {
    final peerId = controller.session.peerId;
    if (peerId == null) return;
    final key = _peripheralKey(peerId, controller.session.role);
    if (_streamChannels[key] != null) return;

    final hostPort = splitHostPort(_sessionOf(peerId)?.device.address);
    // 仅中继可达：没有直连地址，媒体 TCP 通道无从建立。
    if (hostPort == null) return;

    final kind = _streamKindFor(controller.session.role);
    final audioCodec = controller.session.spec?.encoding ?? AudioEncoding.pcm16;
    final videoCodec =
        controller.session.videoSpec?.encoding ?? VideoEncoding.h264;

    try {
      final channel = localDeviceId.compareTo(peerId) < 0
          ? await MediaTcpChannel.connect(
              host: hostPort.$1,
              port: mediaTcpPort,
              kind: kind,
              audioCodec: audioCodec,
              videoCodec: videoCodec,
            )
          : await _listenReusableMediaChannel(
              kind: kind,
              audioCodec: audioCodec,
              videoCodec: videoCodec,
            );
      await channel.open();
      attachStreamChannel(peerId, controller.session.role, channel);
    } catch (e) {
      // 媒体通道建链失败落 error 态，不向上抛未捕获异常；真机回执与诊断
      // 由后续原生阶段补齐。
      controller.fail(_dict.mediaChannelFailed(e));
    }
  }

  /// 服务端常驻媒体监听：媒体端口只 bind 一次，多角色会话复用同一监听套接字，
  /// 避免为每条会话重复绑定 37023 触发同端口重复 bind 冲突。
  Future<MediaTcpChannel> _listenReusableMediaChannel({
    required StreamFrameKind kind,
    required AudioEncoding audioCodec,
    required VideoEncoding videoCodec,
  }) async {
    final server = await _ensureMediaServer();
    final channel = MediaTcpChannel.fromServer(
      server,
      kind: kind,
      audioCodec: audioCodec,
      videoCodec: videoCodec,
    );
    _pendingServerChannels.add(channel);
    return channel;
  }

  /// 懒启动媒体监听套接字；bind 结果按就绪 Future 缓存，并发会话只 bind 一次。
  Future<ServerSocket> _ensureMediaServer() {
    final ready = _mediaServerReady;
    if (ready != null) return ready;
    final binder = _mediaServerBinder;
    final next = (binder != null
            ? binder(mediaTcpPort)
            : ServerSocket.bind(
                InternetAddress.anyIPv4,
                mediaTcpPort,
                shared: true,
              ))
        .then((server) {
      _mediaServer = server;
      _mediaServerSub = server.listen(_acceptInboundMediaSocket);
      return server;
    });
    _mediaServerReady = next;
    return next;
  }

  /// 统一 accept 分派：入站 socket 按等待顺序接入待接入通道；无匹配会话则关闭。
  void _acceptInboundMediaSocket(Socket socket) {
    if (_pendingServerChannels.isEmpty) {
      socket.close();
      return;
    }
    final channel = _pendingServerChannels.removeAt(0);
    channel.attachInboundSocket(socket);
  }

  /// 解绑会话对应的码流通道：取消媒体桥接订阅并关闭通道。
  Future<void> _detachStreamChannel(String key) async {
    final sub = _sinkBridgeSubs.remove(key);
    _audioGates.remove(key);
    _gateTuners.remove(key);
    _playbackAligners.remove(key);
    _videoGovernors.remove(key);
    _lastVideoTuneAt.remove(key);
    _h264DecodeFailures.remove(key);
    _h264KeyFrameRequests.remove(key);
    // 声道收尾要连带复位原生编解码器：AAC 编码器里攒着半帧、解码器里挂着
    // 上一次的采样率，留着会让下一段会话头几帧出杂音或干脆不出声。
    _resetAacCodecs(key);
    final channel = _streamChannels.remove(key);
    if (sub != null) await sub.cancel();
    if (channel != null) {
      _pendingServerChannels.remove(channel);
      await channel.close();
    }
  }

  /// 复位原生 AAC 编解码器并清掉这一路的重试记录。
  ///
  /// 原生侧是单实例（Windows Media Foundation / Android MediaCodec 各一份），
  /// 所以这里按「全局复位」处理；同时把串行链与失败去重标记一并清掉，
  /// 否则下一次会话的首个失败会被上一段的标记吃掉。
  void _resetAacCodecs(String key) {
    _aacSendChains.remove(key);
    _aacEncodeFailureReported.remove(key);
    _aacDecodeFailureReported.remove(key);
    final bridge = _platformBridge;
    if (bridge == null) return;
    unawaited(
      bridge.invokeMethod<void>('audioAacEncodeReset').catchError((_) => null),
    );
    unawaited(
      bridge.invokeMethod<void>('audioAacDecodeReset').catchError((_) => null),
    );
  }

  /// 取会话对应的码流通道；未挂载返回 null。
  StreamChannel? streamChannelOf(String peerId, PeripheralRole role) =>
      _streamChannels[_peripheralKey(peerId, role)];

  /// 测试可见：当前挂起的 sink 桥接订阅数，用于断言释放后无残留。
  int get debugSinkBridgeSubsCount => _sinkBridgeSubs.length;

  /// 记录一帧进入采样窗口（上行 / 下行共用），并回填会话质量采样。
  /// [seq] 为对端帧序号，可得时用于缺口丢包估算；未知传 null。
  void _recordStreamFrame(String key, int bytes, {int? seq}) {
    final sample = _streamSamples.putIfAbsent(key, () => _FrameSample());
    sample.record(bytes, DateTime.now().millisecondsSinceEpoch, seq: seq);
    _peripheralControllers[key]?.updateQuality(qualityOfKey(key));
  }

  /// 按链路实测结果决定是否让对端改画质。
  ///
  /// 只有本机是 **sink**（正在看对端推来的画面）才调；采集方自己调自己没意义。
  /// 采样本就是这份帧流算出来的：帧率掉到目标 60% 以下或持续缺帧 → 降档，
  /// 干净且贴着上限 → 升档；中间地带不动。每秒最多下发一次。
  void _tuneSinkVideoQuality(String key) {
    final controller = _peripheralControllers[key];
    final session = controller?.session;
    if (session == null) return;
    if (session.direction != PeripheralStreamDirection.sink) return;
    final sep = key.lastIndexOf(':');
    if (sep <= 0) return;
    final peerId = key.substring(0, sep);
    // 对端没声明这条命令就当没有，省一次必然 unsupported 的往返。
    final commands = _sessionOf(peerId)?.capability?.supportedCommands;
    if (commands == null || !commands.contains(DeviceCommand.videoQualitySet)) {
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastAt = _lastVideoTuneAt[key] ?? 0;
    if (nowMs - lastAt < videoQualityTuneMinIntervalMs) return;
    final stats = qualityOfKey(key);
    if (stats == null) return;
    final governor =
        _videoGovernors.putIfAbsent(key, videoQualityGovernorFactory);
    final plan = governor.observe(fps: stats.fps, dropRate: stats.packetLoss);
    if (plan == null) return;
    _lastVideoTuneAt[key] = nowMs;
    unawaited(
      sendCommand(peerId, DeviceCommand.videoQualitySet, {
        'quality': plan.jpegQuality,
        'maxFps': plan.maxFps,
      }).catchError((_) => CommandReceipt.failed(
            CommandError.failed,
            '画质下发失败',
          )),
    );
  }

  /// 某路视频会话当前生效的画质计划（诊断 / UI 展示用）；未调过为默认值。
  VideoQualityPlan videoQualityOf(String peerId, PeripheralRole role) =>
      _videoGovernors[_peripheralKey(peerId, role)]?.plan ??
      kDefaultVideoQuality;

  /// 取某会话最近一次链路质量采样；无采样或会话不存在为 null。
  StreamQualityStats? qualityOf(String peerId, PeripheralRole role) =>
      qualityOfKey(_peripheralKey(peerId, role));

  /// 某会话的链路健康：已连上但多久没来数据。
  ///
  /// 只做时间判定（见 [evaluateStreamHealth]），不猜原因；会话未激活返回 null。
  StreamHealth? streamHealthOf(String peerId, PeripheralRole role) {
    final key = _peripheralKey(peerId, role);
    final session = _peripheralControllers[key]?.session;
    if (session == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final lastAt = _streamSamples[key]?.lastFrameAtMs;
    final startedAt = session.startedAt;
    return evaluateStreamHealth(
      active: session.state == PeripheralStreamState.active,
      lastFrameAgeMs: lastAt == null ? null : now - lastAt,
      sinceActiveMs: startedAt == null ? 0 : now - startedAt,
    );
  }

  /// 按内部会话 key 取质量采样；供桥接与采样器内部复用。
  StreamQualityStats? qualityOfKey(String key) {
    final sample = _streamSamples[key];
    if (sample == null) return null;
    final bufferDepth =
        _peripheralControllers[key]?.session.spec?.targetBufferMs ?? 0;
    return sample.sample(
      DateTime.now().millisecondsSinceEpoch,
      bufferDepthMs: bufferDepth,
    );
  }

  Timer? _healthTicker;

  /// 外设会话期间的秒级心跳。
  ///
  /// 「多久没来数据」是随时间变化的状态，没有新帧就不会有 notify，
  /// 界面会一直停在最后一次刷新的样子。这里在存在 active 会话时每秒轻推一次，
  /// 会话全停就自行退出，不空转。
  void _ensureHealthTicker() {
    if (_healthTicker != null) return;
    _healthTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      final hasActive = _peripheralControllers.values
          .any((c) => c.session.state == PeripheralStreamState.active);
      if (!hasActive) {
        _healthTicker?.cancel();
        _healthTicker = null;
        return;
      }
      _notify();
    });
  }

  /// 角色 → 本机采集（source）原生启动 / 停止方法名；无原生采集角色返回 null。
  ///
  /// speaker 作为 source 时上行本机系统回放声（loopback）；microphone 作为
  /// source 时采集物理麦克风。两条轨道方向互斥，由会话方向决定是否拉起。
  (String, String)? _sourceNativeMethods(PeripheralRole role) => switch (role) {
        PeripheralRole.microphone => ('startMicCapture', 'stopMicCapture'),
        PeripheralRole.speaker => (
            'startSystemAudioCapture',
            'stopSystemAudioCapture'
          ),
        PeripheralRole.camera => ('startCameraCapture', 'stopCameraCapture'),
        PeripheralRole.extendedScreen => (
            'startScreenCapture',
            'stopScreenCapture'
          ),
        _ => null,
      };

  /// 角色 → 本机回放（sink）释放原生方法名；帧写入已在 `_wireSinkBridge` 处理。
  ///
  /// 视频 sink（camera / 副屏）的帧在 Dart 侧直接解码显示，原生没有渲染资源；
  /// 两侧车都已实现 `stopVideoRender` 作为对称的停止收尾（回「已停止」而不是
  /// unsupported），这里调用它是为了让停止轨道在两端语义一致。
  String? _sinkStopNativeMethod(PeripheralRole role) => switch (role) {
        PeripheralRole.speaker ||
        PeripheralRole.microphone =>
          'stopSpeakerPlayback',
        PeripheralRole.camera ||
        PeripheralRole.extendedScreen =>
          'stopVideoRender',
        _ => null,
      };

  /// 入站 H.264 帧 → 原生解码 → JPEG → 复用现有 `Image.memory` 渲染路径。
  ///
  /// 解码失败不清画面、不抛异常：保留上一张可显示的画面，连续失败到阈值才
  /// 停止尝试并落一条审计，让用户知道「对端推的是 H.264，本机解不了」而不是
  /// 看着卡死猜原因。
  Future<void> _ingestH264Frame(String key, Uint8List frame) async {
    if (_h264DecodeDisabled.contains(key)) return;
    final decoder = h264FrameDecoder ?? _decodeH264FrameNative;
    Uint8List? jpeg;
    try {
      jpeg = await decoder(frame);
    } catch (_) {
      jpeg = null;
    }
    if (jpeg == null || jpeg.isEmpty) {
      final failures = (_h264DecodeFailures[key] ?? 0) + 1;
      _h264DecodeFailures[key] = failures;
      // 解不出来常见原因是「参考帧丢了 / 解码器刚建好还没等到 IDR」，
      // 这时候最有效的一招是让对端立刻补一个关键帧，而不是放着干等。
      // 阈值前每 key 最多求一次，避免每帧都去骚扰对端。
      final attempts = _h264KeyFrameRequests[key] ?? 0;
      if (failures >= 2 && attempts < _h264KeyFrameRequestLimit) {
        _h264KeyFrameRequests[key] = attempts + 1;
        unawaited(_requestPeerKeyFrame(key));
      }
      if (failures >= _h264DecodeFailureLimit) {
        _h264DecodeDisabled.add(key);
        final sep = key.lastIndexOf(':');
        final peerId = sep > 0 ? key.substring(0, sep) : key;
        addAudit(AuditEntry(
          timestamp: DateTime.now().millisecondsSinceEpoch,
          actorDeviceId: peerId,
          targetDeviceId: localDeviceId,
          action: 'video:h264Decode',
          permission: null,
          result: AuditResult.failed,
          errorCode: 'decodeUnsupported',
          channel: _channelLabelOf(peerId),
          summary: _dict.videoDecodeUnsupported,
          requestId: 'h264-$peerId-${DateTime.now().microsecondsSinceEpoch}',
        ));
        _notify();
      }
      return;
    }
    _h264DecodeFailures.remove(key);
    _h264KeyFrameRequests.remove(key);
    _latestVideoFrames[key] = jpeg;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final lastAt = _lastVideoNotifyAt[key] ?? 0;
    if (nowMs - lastAt >= _videoNotifyMinIntervalMs) {
      _lastVideoNotifyAt[key] = nowMs;
      _notify();
    }
  }

  /// 让对端立刻编一个关键帧（走 `videoQualitySet` 的 `forceKeyFrame` 参数，
  /// 不新增协议命令：老版本收到多余参数会忽略，不会因为不识命令而整条拒收）。
  ///
  /// 失败一律静默：这只是补救手段，不该把一次解码失败升级成会话错误。
  Future<void> _requestPeerKeyFrame(String key) async {
    final sep = key.lastIndexOf(':');
    if (sep <= 0) return;
    final peerId = key.substring(0, sep);
    final commands = _sessionOf(peerId)?.capability?.supportedCommands;
    if (commands == null || !commands.contains(DeviceCommand.videoQualitySet)) {
      return;
    }
    try {
      await sendCommand(peerId, DeviceCommand.videoQualitySet, {
        'forceKeyFrame': true,
      });
    } catch (_) {
      // 对端不在 / 通道已断：这条补救没意义，让失败计数继续走自己的路。
    }
  }

  /// 默认解码实现：交平台侧车（Android MediaCodec / Windows Media Foundation）。
  /// 未实现该方法或原生报错时返回 null，由上层按失败计数处理。
  Future<Uint8List?> _decodeH264FrameNative(Uint8List frame) async {
    final bridge = _platformBridge;
    if (bridge == null) return null;
    try {
      final raw = await bridge.invokeMethod<Object?>('decodeH264Frame', frame);
      if (raw is Uint8List) return raw;
      if (raw is List) return Uint8List.fromList(raw.cast<int>());
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 测试可见：某会话是否已放弃 H.264 解码。
  bool h264DecodeDisabledFor(String peerId, PeripheralRole role) =>
      _h264DecodeDisabled.contains(_peripheralKey(peerId, role));

  /// 会话进入采集态后拉起原生采集循环；非 source 或无原生采集静默忽略。
  ///
  /// 原生回执明确报告失败时（例如 Android 系统声采集需要屏幕录制授权而用户
  /// 拒绝、系统版本过低、端点被占用、Windows 侧 WASAPI 初始化失败），把会话
  /// 落到 error 态并释放半启动的原生轨道，避免「界面显示在推流、实际一帧未出」
  /// 的假成功。桥接缺失或原生 NotImplemented 仍按既有静默口径处理。
  Future<void> _nativeStartSource(PeripheralStreamController controller) async {
    if (controller.session.direction != PeripheralStreamDirection.source) {
      return;
    }
    final methods = _sourceNativeMethods(controller.session.role);
    if (methods == null) return;
    final session = controller.session;
    final args = <String, dynamic>{'spec': session.spec?.toJson()};
    // 麦克风角色：Windows 侧车按 source=="mic" 走 eCapture 物理麦克风；
    // Android 固定 AudioSource.MIC，忽略该参数。speaker source 不传端点，
    // 原生缺省采 loopback 系统回放声；其余采集角色不传端点，由原生缺省。
    if (session.role == PeripheralRole.microphone) {
      args['source'] = 'mic';
    }
    // 副屏投屏（Windows 侧车）：抓第几块屏 + 是否把鼠标指针合成进画面。
    // Android 侧忽略这两个参数（只有一块屏，采集天然含触摸焦点）。
    if (session.role == PeripheralRole.extendedScreen) {
      args['monitorIndex'] = monitorIndexForCapture;
      args['includeCursor'] = includeCursorInCapture;
    }
    // 视频采集：把协商出的编码与码率交给原生。原生拿不到 H.264 编码器时
    // 自己回落 JPEG，并在每帧的 `codec` 标签上如实上报，Dart 侧跟着改标签。
    if (session.role == PeripheralRole.extendedScreen ||
        session.role == PeripheralRole.camera) {
      final videoSpec = session.videoSpec;
      args['codec'] = (videoSpec?.encoding ?? VideoEncoding.mjpeg).name;
      // 摄像头朝向：只有 Android 采集端认这个参数，桌面侧忽略。
      if (session.role == PeripheralRole.camera) {
        args['facing'] = cameraFacing;
        // 选定的摄像头：Android 认 `cameraId`，Windows 认 `deviceName`，
        // 另一端缺这个键就忽略（存在键但为空也不影响回落逻辑）。
        final selected = _settings.cameraDevice;
        if (selected.isNotEmpty) {
          args['cameraId'] = selected;
          args['deviceName'] = selected;
        }
      }
      if (videoSpec != null) {
        // 目标码率：按分辨率和帧率估算，1080p 长边压到设定值后大约 2 Mbps。
        final pixels = videoSpec.width * videoSpec.height;
        final bps = (pixels * (videoSpec.fps > 0 ? videoSpec.fps : 15) * 2)
            .clamp(300000, 12000000);
        args['bitrate'] = bps;
      }
    }
    Object? reply;
    try {
      reply = await _platformBridge?.invokeMethod<Object?>(methods.$1, args);
    } catch (_) {
      // 桥接缺失 / 原生未实现：不伪造成功，也不把未接通误判为失败。
      return;
    }
    // 回执期间会话可能已被停止或已失败：不再覆盖终态。
    if (!controller.isActive) return;
    final failure = _sourceStartFailure(reply);
    if (failure == null) return;
    _nativeStopPeripheral(controller);
    controller.fail(failure);
    _notify();
  }

  /// 解析原生采集启动回执：只在明确报告失败时返回可读原因，其余返回 null。
  ///
  /// 回执形态：`{success: bool, message: String?}`（双端侧车标准回执）、
  /// `bool`（旧口径布尔回执）、`null`（桥接未实现）。`success` 缺失或非布尔
  /// 时按成功处理，保持对旧原生的宽松兼容。
  static String? _sourceStartFailure(Object? reply) {
    if (reply is bool) return reply ? null : '原生采集启动被拒绝';
    if (reply is Map) {
      if (reply['success'] == false) {
        final message = reply['message'];
        if (message is String && message.trim().isNotEmpty) return message;
        return '原生采集启动失败';
      }
    }
    return null;
  }

  /// 停止会话对应的原生侧车：source 停采集，sink 释放回放轨道；缺失静默忽略。
  void _nativeStopPeripheral(PeripheralStreamController controller) {
    final source = _sourceNativeMethods(controller.session.role);
    if (controller.session.direction == PeripheralStreamDirection.source &&
        source != null) {
      _platformBridge?.invokeMethod<bool>(source.$2).catchError((_) => null);
      return;
    }
    final sinkStop = _sinkStopNativeMethod(controller.session.role);
    if (sinkStop != null) {
      _platformBridge?.invokeMethod<bool>(sinkStop).catchError((_) => null);
    }
  }

  /// sink 会话：订阅通道入站帧，按角色推给原生回放 / 渲染桥接。
  /// 原生未实现 / 桥接缺失时静默忽略，不伪造播放成功。
  void _wireSinkBridge(String key, StreamChannel channel) {
    _sinkBridgeSubs[key]?.cancel();
    // 重挂桥接即视为新一段码流：清掉旧闸门，期望序号随首帧重新对齐。
    _audioGates.remove(key);
    _gateTuners.remove(key);
    _playbackAligners.remove(key);
    _videoGovernors.remove(key);
    _lastVideoTuneAt.remove(key);
    // 新一段码流：解码失败计数与「已放弃」标记都归零，重新给一次机会。
    _h264DecodeFailures.remove(key);
    _h264KeyFrameRequests.remove(key);
    _h264DecodeDisabled.remove(key);
    final session = _peripheralControllers[key]?.session;
    if (session == null ||
        session.direction != PeripheralStreamDirection.sink) {
      return;
    }
    final (method, spec) = switch (session.role) {
      // 喇叭与麦克风的 sink 都是「把对端的声音放出来」：喇叭是系统声，
      // 麦克风是对方说话的实时回放（手机当无线麦时电脑这边就是听筒/音箱）。
      PeripheralRole.speaker => ('playAudioFrame', session.spec?.toJson()),
      PeripheralRole.microphone => ('playAudioFrame', session.spec?.toJson()),
      PeripheralRole.camera || PeripheralRole.extendedScreen => (
          'renderVideoFrame',
          session.videoSpec?.toJson()
        ),
      _ => (null, null),
    };
    if (method == null) return;
    final isVideo = session.role == PeripheralRole.camera ||
        session.role == PeripheralRole.extendedScreen;
    _sinkBridgeSubs[key] = channel.inboundPackets.listen((packet) {
      _recordStreamFrame(key, packet.payload.length, seq: packet.seq);
      if (!isVideo) {
        // 音频：先进重排闸门再按序交付（缺帧容忍窗口 240ms）。
        _deliverSinkAudio(key, method, session.spec, spec, packet);
        return;
      }
      // H.264 帧在 Dart 侧解不了，交给原生解码器转一张 JPEG 回来，再走同一条
      // `Image.memory` 渲染路径——渲染层零改动，也不用注册 Flutter Texture。
      final codec = packet.videoCodec ??
          session.videoSpec?.encoding ??
          VideoEncoding.mjpeg;
      if (codec == VideoEncoding.h264) {
        unawaited(_ingestH264Frame(key, packet.payload));
        _tuneSinkVideoQuality(key);
        return;
      }
      _h264DecodeFailures.remove(key);
      _h264KeyFrameRequests.remove(key);
      // 视频帧留在 Dart 侧渲染：MJPEG 是完整帧，`Image.memory` 直接解码即可，
      // 不需要原生渲染管线；原生 `renderVideoFrame` 留作将来硬件解码接入点。
      _latestVideoFrames[key] = packet.payload;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final lastAt = _lastVideoNotifyAt[key] ?? 0;
      if (nowMs - lastAt >= _videoNotifyMinIntervalMs) {
        _lastVideoNotifyAt[key] = nowMs;
        _notify();
      }
      _tuneSinkVideoQuality(key);
    });
  }

  /// 音频 sink 交付：先入重排闸门，按序号顺序推给原生回放。
  ///
  /// - 序号可得：进 [JitterBuffer]，乱序帧归位；缺口在 [audioGateWaitMs]
  ///   内等补齐，超时跳过，避免一帧丢失把后续声音永久卡住。
  /// - 序号未知（非信封通道）：原样直通，不做缓冲，宁可有延迟也不吞帧。
  void _deliverSinkAudio(
    String key,
    String method,
    AudioStreamSpec? streamSpec,
    Map<String, dynamic>? spec,
    StreamFramePacket packet,
  ) {
    final seq = packet.seq;
    if (seq == null) {
      if (_admitByPlaybackClock(key, packet)) {
        _playSinkAudioFrame(method, streamSpec, spec, packet.payload);
      }
      return;
    }
    final gate = _audioGates.putIfAbsent(
      key,
      () => JitterBuffer<StreamFramePacket>(
        maxFrames: audioGateMaxFrames,
        maxWaitMs: audioGateWaitMs,
        initialNextSeq: seq,
      ),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    gate.offer(seq, packet, now);
    final droppedBefore = gate.dropped;
    final reorderedBefore = gate.reordered;
    for (final ready in gate.poll(now)) {
      if (_admitByPlaybackClock(key, ready)) {
        _playSinkAudioFrame(method, streamSpec, spec, ready.payload);
      }
    }
    // 缺口超时：这一轮 poll 把缺失序号计进了 dropped。
    final gaveUp = gate.dropped > droppedBefore;
    final reordered = gate.reordered > reorderedBefore;
    final tuner = _gateTuners.putIfAbsent(key, audioGateTunerFactory);
    if (tuner.onEvent(gaveUp: gaveUp, reordered: reordered)) {
      gate.retune(tuner.waitMs);
    }
  }

  /// 每路音频的回放时钟对齐器：按采集时间戳判断该帧是否已经迟到到该丢。
  ///
  /// 光有重排闸门只能把乱序摆正，挡不住「链路拥塞导致帧整体越来越晚」——
  /// 那会让原生播放队列一点点堆积，最后听起来像隔了一层墙。这里用采集时间戳
  /// 建立偏移并丢弃真迟到帧，队列才不会失控。
  final Map<String, PlaybackClockAligner> _playbackAligners = {};

  /// 因迟到被丢掉的音频帧计数（按通路），诊断与遥测用。
  final Map<String, int> _lateAudioDrops = {};

  /// 对齐器工厂：测试可注入更严格的参数。
  @visibleForTesting
  PlaybackClockAligner Function() playbackAlignerFactory =
      PlaybackClockAligner.new;

  /// 某路音频当前估计的链路时延（毫秒）：采集时刻到本机交付时刻的差值。
  ///
  /// 没收到过带时间戳的帧时返回 null——不拿「0ms」冒充一个测出来的值。
  int? audioLinkLatencyMsOf(String peerId, PeripheralRole role) =>
      _playbackAligners[_peripheralKey(peerId, role)]?.offsetMs;

  /// 某路音频累计丢掉的迟到帧数（诊断 / 外设卡片展示用）。
  int lateAudioDropsOf(String peerId, PeripheralRole role) =>
      _lateAudioDrops[_peripheralKey(peerId, role)] ?? 0;

  /// 时钟判定：返回 false 表示这帧已经迟到太多，不该再进原生播放队列。
  bool _admitByPlaybackClock(String key, StreamFramePacket packet) {
    final aligner = _playbackAligners.putIfAbsent(key, playbackAlignerFactory);
    final verdict = aligner.judge(
      packet.timestampMs,
      DateTime.now().millisecondsSinceEpoch,
    );
    if (verdict == PlaybackClockVerdict.dropLate) {
      _lateAudioDrops[key] = (_lateAudioDrops[key] ?? 0) + 1;
      return false;
    }
    return true;
  }

  /// 每路音频的自适应等待调节器：弱网加长、强网收紧（见 ds_control 同名类）。
  final Map<String, AudioGateTuner> _gateTuners = {};

  /// 调节器工厂：测试可注入更小窗口的实例，生产用默认参数。
  @visibleForTesting
  AudioGateTuner Function() audioGateTunerFactory = AudioGateTuner.new;

  /// 当前某路音频会话的缺口等待时长（毫秒）；无会话时返回 null。
  ///
  /// 除单测外，诊断日志与真机排查也读它，所以是公开 API。
  int? audioGateWaitMsOf(String peerId, PeripheralRole role) =>
      _gateTuners[_peripheralKey(peerId, role)]?.waitMs;

  /// 音频重排闸门的缓冲上限与缺口等待上限：12 帧约 1.4 秒，超出直接丢旧帧。
  static const int audioGateMaxFrames = 12;
  static const int audioGateWaitMs = 240;

  /// 把单帧音频写进原生回放轨道；原生缺桥接时静默。
  void _playSinkAudioFrame(
    String method,
    AudioStreamSpec? streamSpec,
    Map<String, dynamic>? specJson,
    Uint8List payload,
  ) {
    // AAC 在 Dart 里解不了：交给原生解码器换回 PCM16，再走同一条回放路径。
    // 串行化保证解码顺序与到达顺序一致——并行解码会让声音忽前忽后。
    if (streamSpec?.encoding == AudioEncoding.aac) {
      _enqueueAacPlay(method, streamSpec!, payload);
      return;
    }
    final (pcm, nativeSpec) = decodeSinkAudio(streamSpec, specJson, payload);
    _platformBridge?.invokeMethod<Map<Object?, Object?>>(
      method,
      <String, dynamic>{'payload': pcm, 'spec': nativeSpec},
    ).catchError((_) => null);
  }

  /// 原生音频采集帧入口：送入本机作为采集方（source）的音频会话通道。
  /// 未挂载通道或无对应会话时静默丢弃，不伪造媒体管线。
  void handleNativeAudioFrame(Uint8List frame) {
    if (frame.isEmpty) return;
    for (final entry in _peripheralControllers.entries) {
      final session = entry.value.session;
      if (session.direction != PeripheralStreamDirection.source) continue;
      if (session.state == PeripheralStreamState.stopped ||
          session.state == PeripheralStreamState.error) {
        continue;
      }
      if (session.role != PeripheralRole.microphone &&
          session.role != PeripheralRole.speaker) {
        continue;
      }
      final channel = _streamChannels[entry.key];
      if (channel != null) {
        // AAC 必须走原生编码器（Dart 没有），且要串行——重排会让对端听到倒放。
        if (session.spec?.encoding == AudioEncoding.aac) {
          _enqueueAacSend(entry.key, session.spec!, channel, frame);
          continue;
        }
        // 协商结果是 ADPCM 就在 Dart 里压一遍再发：原生侧不用改，两端同构。
        final outbound = encodeAudioPayload(session.spec, frame);
        unawaited(channel.send(outbound).catchError((_) => null));
        _recordStreamFrame(entry.key, outbound.length);
      }
    }
  }

  /// 每路 AAC 上行的串行链：保证编码顺序 = 采集顺序（并发调用会把帧序打乱）。
  final Map<String, Future<void>> _aacSendChains = {};

  /// 每路 AAC 下行的串行链：解码顺序必须跟到达顺序一致。
  final Map<String, Future<void>> _aacPlayChains = {};

  /// AAC 上行失败只报一次审计，避免每帧刷屏把审计列表淹掉。
  final Set<String> _aacEncodeFailureReported = {};
  final Set<String> _aacDecodeFailureReported = {};

  /// AAC 目标码率：单声道 64k、立体声 128k；低采样率（语音档）减半。
  @visibleForTesting
  int aacBitrateFor(AudioStreamSpec spec) {
    final base = spec.channels >= 2 ? 128000 : 64000;
    return spec.sampleRate < 24000 ? base ~/ 2 : base;
  }

  /// 编码一帧并发出（AAC）。空结果表示「还没凑满一帧」，属于正常情况。
  void _enqueueAacSend(
    String key,
    AudioStreamSpec spec,
    StreamChannel channel,
    Uint8List frame,
  ) {
    final previous = _aacSendChains[key] ?? Future<void>.value();
    _aacSendChains[key] = previous.then((_) async {
      final bridge = _platformBridge;
      if (bridge == null) return;
      Uint8List? adts;
      try {
        adts = await bridge.invokeMethod<Uint8List>('audioAacEncode', {
          'payload': frame,
          'sampleRate': spec.sampleRate,
          'channels': spec.channels,
          'bitrate': aacBitrateFor(spec),
        });
      } catch (error) {
        _recordAacFailure(
            _aacEncodeFailureReported, key, 'audioAacEncode', error);
        return;
      }
      if (adts == null || adts.isEmpty) return;
      await channel.send(adts).catchError((_) => null);
      _recordStreamFrame(key, adts.length);
    });
  }

  /// 解一帧并回放（AAC）。解码器攒够数据前回空，这一帧不出声但不报错。
  void _enqueueAacPlay(String method, AudioStreamSpec spec, Uint8List payload) {
    final previous = _aacPlayChains[method] ?? Future<void>.value();
    _aacPlayChains[method] = previous.then((_) async {
      final bridge = _platformBridge;
      if (bridge == null) return;
      Map<Object?, Object?>? decoded;
      try {
        decoded =
            await bridge.invokeMethod<Map<Object?, Object?>>('audioAacDecode', {
          'payload': payload,
        });
      } catch (error) {
        _recordAacFailure(
            _aacDecodeFailureReported, method, 'audioAacDecode', error);
        return;
      }
      if (decoded == null) return;
      final pcm = decoded['pcm'];
      if (pcm is! Uint8List || pcm.isEmpty) return;
      final rate = _asInt(decoded['sampleRate']) ?? spec.sampleRate;
      final channels = _asInt(decoded['channels']) ?? spec.channels;
      // 回放规格必须写回 pcm16：解码器出来的就是裸 PCM，标成 aac 会让原生
      // 按压缩流去解释，结果只能是噪声。
      final nativeSpec = spec
          .copyWith(
            sampleRate: rate,
            channels: channels,
            bitDepth: 16,
            encoding: AudioEncoding.pcm16,
          )
          .toJson();
      await bridge.invokeMethod<Map<Object?, Object?>>(
        method,
        <String, dynamic>{'payload': pcm, 'spec': nativeSpec},
      ).catchError((_) => null);
    });
  }

  int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is double) return value.toInt();
    return null;
  }

  /// 记录一次 AAC 编解码失败：审计里只留第一条，后续只计数。
  void _recordAacFailure(
    Set<String> reported,
    String key,
    String action,
    Object error,
  ) {
    if (reported.add(key)) {
      addAudit(
        AuditEntry(
          timestamp: DateTime.now().millisecondsSinceEpoch,
          actorDeviceId: localDeviceId,
          targetDeviceId: key,
          action: action,
          result: AuditResult.failed,
          channel: 'media',
          summary: '$error',
        ),
      );
    }
  }

  /// 上行音频负载：按协商编码压缩；PCM16 或未知编码原样返回。
  ///
  /// 之所以放在 Dart：原生采集端只产 PCM16，且平台编码器（Opus/AAC）不可得；
  /// ADPCM 是纯算术，放这里既不改原生接口，也不受平台限制。
  Uint8List encodeAudioPayload(AudioStreamSpec? spec, Uint8List frame) {
    if (frame.isEmpty) return frame;
    if (spec?.encoding != AudioEncoding.imaAdpcm) return frame;
    return AdpcmFrameCodec.encode(frame);
  }

  /// 下行音频负载：按协商编码解回 PCM16 再交给原生回放。
  ///
  /// 返回解好的负载与「给原生的规格」——规格里编码要改回 pcm16，否则原生会
  /// 按 ADPCM 去解释一段已经是 PCM 的数据。解码失败时返回原始负载，宁可听一段
  /// 噪声也不让整条声道静音。
  (Uint8List, Map<String, dynamic>?) decodeSinkAudio(
    AudioStreamSpec? spec,
    Map<String, dynamic>? specJson,
    Uint8List payload,
  ) {
    if (payload.isEmpty) return (payload, specJson);
    if (spec?.encoding != AudioEncoding.imaAdpcm) return (payload, specJson);
    final pcm = AdpcmFrameCodec.decode(payload);
    if (pcm.isEmpty) return (payload, specJson);
    return (pcm, spec?.copyWith(encoding: AudioEncoding.pcm16).toJson());
  }

  /// 原生视频采集帧入口：送入本机作为采集方（source）的视频会话通道。
  /// 未挂载通道或无对应会话时静默丢弃，不伪造媒体管线。
  ///
  /// 同时把这一帧记成「本机正在推的画面」，让采集方卡片也能预览自己推出去的
  /// 内容——否则用户没法确认摄像头 / 投屏到底采到了什么，只能靠对端反馈。
  void handleNativeVideoFrame(
    Uint8List frame, {
    VideoEncoding codec = VideoEncoding.mjpeg,
    bool keyframe = true,
  }) {
    if (frame.isEmpty) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final entry in _peripheralControllers.entries) {
      final session = entry.value.session;
      if (session.direction != PeripheralStreamDirection.source) continue;
      if (session.state == PeripheralStreamState.stopped ||
          session.state == PeripheralStreamState.error) {
        continue;
      }
      if (session.role != PeripheralRole.camera &&
          session.role != PeripheralRole.extendedScreen) {
        continue;
      }
      final channel = _streamChannels[entry.key];
      if (channel != null) {
        // 出站标签必须与本帧真实编码一致：编码器运行中失灵时这一帧已是 JPEG，
        // 若还按会话约定的 h264 标注，对端整段画面就废了。
        if (channel is VideoCodecTunable) {
          (channel as VideoCodecTunable).setOutboundVideoCodec(codec);
        }
        unawaited(channel.send(frame).catchError((_) => null));
        _recordStreamFrame(entry.key, frame.length);
      }
      // 本机自预览：与原位帧共用同一份存储与过期阈值，重绘照样按 10fps 限流。
      // H.264 帧不能直接进 `Image.memory`（没有解码器），因此不覆盖预览槽，
      // 卡片继续显示上一张可解码的画面而不是花屏。
      if (codec == VideoEncoding.mjpeg) {
        _latestVideoFrames[entry.key] = frame;
      }
      final lastAt = _lastVideoNotifyAt[entry.key] ?? 0;
      if (nowMs - lastAt >= _videoNotifyMinIntervalMs) {
        _lastVideoNotifyAt[entry.key] = nowMs;
        _notify();
      }
    }
  }

  /// 视频会话的最新一帧（MJPEG 字节）：sink 是对端推来的画面，source 是本机
  /// 正在推的画面（自预览）。无帧或非视频会话返回 null。
  ///
  /// UI 用 `Image.memory` 直接显示；超过 [videoFrameStaleMs] 未更新的旧帧也返回
  /// null，避免会话卡死后画面停在最后一帧让人误以为还在推。
  Uint8List? latestVideoFrameOf(String peerId, PeripheralRole role) {
    final key = _peripheralKey(peerId, role);
    final frame = _latestVideoFrames[key];
    if (frame == null) return null;
    final at = _lastVideoNotifyAt[key] ?? 0;
    if (at > 0 &&
        DateTime.now().millisecondsSinceEpoch - at > videoFrameStaleMs) {
      return null;
    }
    return frame;
  }

  /// 视频帧重绘最小间隔（100ms ≈ 10fps）。
  static const int _videoNotifyMinIntervalMs = 100;

  /// 视频帧过期阈值：超过 3 秒没有新帧就当作画面已停。
  static const int videoFrameStaleMs = 3000;

  PeripheralStreamDirection _defaultInboundDirection(PeripheralRole role) =>
      defaultDirectionFor(role);

  /// 登记一条入站外设会话（对端调用本机外设）。会话先置待接纳；
  /// 重复登记同一会话不覆盖，停止信令则移除并落 stopped。
  void _registerInboundPeripheral(
      String from, DeviceCommand command, Map<String, dynamic> args) {
    if (command != DeviceCommand.peripheralStart &&
        command != DeviceCommand.peripheralStop) {
      return;
    }
    final role = decodeEnumOrNull(
      PeripheralRole.values,
      asStringOrNull(args['peripheral']),
    );
    if (role == null) return;
    final key = _peripheralKey(from, role);

    if (command == DeviceCommand.peripheralStop) {
      final removed = _peripheralControllers.remove(key);
      removed?.stop(_dict.peerStoppedStream);
      // 对端喊停也立刻清画面与采样窗口，别让最后一帧继续挂在卡片上。
      _streamSamples.remove(key);
      _latestVideoFrames.remove(key);
      _lastVideoNotifyAt.remove(key);
      _notify();
      return;
    }

    if (_peripheralControllers.containsKey(key)) return;

    final direction = decodeEnum(
      PeripheralStreamDirection.values,
      asStringOrNull(args['direction']),
      _defaultInboundDirection(role),
    );
    final remoteSpec = args['spec'] is Map
        ? AudioStreamSpec.fromJson(
            (args['spec'] as Map).cast<String, dynamic>())
        : null;
    final remoteVideoSpec = args['videoSpec'] is Map
        ? VideoStreamSpec.fromJson(
            (args['videoSpec'] as Map).cast<String, dynamic>())
        : null;

    // 本机声明规格与对端声明规格协商；任一端未声明时保留已声明一端，
    // 两端都缺省才回落默认安全规格。
    final localAudio = _localCapability?.preferredAudioSpec;
    final localVideo = _localCapability?.preferredVideoSpec;
    final peerInbound = _sessionOf(from)?.capability;
    final spec = remoteSpec == null
        ? null
        : negotiateAudioSpec(
            localAudio,
            remoteSpec,
            localCodecs: _localCapability?.supportedAudioEncodings.toSet(),
            remoteCodecs: peerInbound?.supportedAudioEncodings.toSet(),
          );
    final videoSpec = remoteVideoSpec == null
        ? null
        : _negotiateVideoFor(
            localSpec: localVideo,
            remoteSpec: remoteVideoSpec,
            direction: direction,
            localCapability: _localCapability,
            peerCapability: peerInbound,
          );

    final remoteSessionId = asStringOrNull(args['sessionId']);

    final controller = PeripheralStreamController(
      role: role,
      direction: direction,
      spec: spec,
      videoSpec: videoSpec,
      peerId: from,
      sessionId: remoteSessionId,
      inbound: true,
    );
    _peripheralControllers[key] = controller;
    _notify();
  }

  /// 同意一条入站外设会话（本地决策）；真实采集 / 播放由侧车激活。
  void acceptInboundPeripheral(String peerId, PeripheralRole role) {
    final key = _peripheralKey(peerId, role);
    final controller = _peripheralControllers[key];
    controller?.acceptInbound();
    if (controller != null) {
      unawaited(_nativeStartSource(controller));
      unawaited(_ensureMediaChannel(controller));
    }
    final channel = _streamChannels[key];
    if (channel != null) _wireSinkBridge(key, channel);
    _notify();
  }

  /// 拒绝一条入站外设会话，回停止信令并落 rejected 终态。
  Future<void> rejectInboundPeripheral(
    String peerId,
    PeripheralRole role, [
    String? reason,
  ]) async {
    final controller = _peripheralControllers[_peripheralKey(peerId, role)];
    if (controller != null) _nativeStopPeripheral(controller);
    controller?.rejectInbound(reason);
    if (controller != null) {
      await sendCommand(peerId, DeviceCommand.peripheralStop, {
        'peripheral': role.name,
        'sessionId': controller.session.sessionId,
      });
    }
    _notify();
  }

  /// 按方向协商视频编码。
  ///
  /// 收发是两件事：本机当 source 时看的是「本机能编 ∩ 对端能解」，当 sink 时
  /// 看的是「本机能解 ∩ 对端能编」。这样 Windows（只有 H.264 编码器）不会把
  /// H.264 推给只会渲染 JPEG 的对端，Android（只有解码器）也不会被要求编码。
  VideoStreamSpec? _negotiateVideoFor({
    required VideoStreamSpec? localSpec,
    required VideoStreamSpec? remoteSpec,
    required PeripheralStreamDirection direction,
    required DeviceCapability? localCapability,
    required DeviceCapability? peerCapability,
  }) {
    final localEncode = localCapability?.supportedVideoEncodings.toSet() ?? {};
    final localDecode = localCapability?.decodableVideoEncodings.toSet() ?? {};
    final peerEncode = peerCapability?.supportedVideoEncodings.toSet() ?? {};
    final peerDecode = peerCapability?.decodableVideoEncodings.toSet() ?? {};
    final isSource = direction == PeripheralStreamDirection.source;
    final mine = isSource ? localEncode : localDecode;
    final theirs = isSource ? peerDecode : peerEncode;
    // 任一端没声明编码集合：退回单条规格协商（旧行为）。两端都声明了才按
    // 方向取交集——旧版本只声明一份列表，语义上按「编解都能」处理。
    final hasBoth = mine.isNotEmpty && theirs.isNotEmpty;
    return negotiateVideoSpec(
      localSpec,
      remoteSpec,
      localCodecs: hasBoth ? mine : null,
      remoteCodecs: hasBoth ? theirs : null,
    );
  }

  /// 发起一条外设串流（扬声器 / 麦克风 / 摄像头 / 收音机 / 副屏）。
  ///
  /// 先与对端协商、下发 `peripheralStart`；回执成功才把会话置为 active，
  /// 失败落 error 态。真实采集、编码与播放由平台侧车承接，本方法只管理
  /// 会话状态与信令，不伪造可运行码流。
  Future<CommandReceipt> startPeripheral({
    required PeripheralRole role,
    required PeripheralStreamDirection direction,
    AudioStreamSpec? spec,
    VideoStreamSpec? videoSpec,
    String? peerId,
  }) async {
    final targetId = peerId ?? selectedPeerId;
    if (targetId == null) {
      return CommandReceipt.failed(CommandError.failed, _dict.peerNotSelected);
    }
    final session = _sessionOf(targetId);
    if (session == null || !session.online) {
      return CommandReceipt.failed(
          CommandError.failed, _dict.peerUnreachableSession);
    }

    final old = _peripheralControllers[_peripheralKey(targetId, role)];
    old?.stop(_dict.streamRestarting);

    // 本机请求规格与对端声明规格协商；对端未声明时保留本机请求规格。
    final peerSession = _sessionOf(targetId);
    final peerAudio = peerSession?.capability?.preferredAudioSpec;
    final peerVideo = peerSession?.capability?.preferredVideoSpec;
    final negotiatedAudio = spec == null
        ? null
        : negotiateAudioSpec(
            spec,
            peerAudio,
            localCodecs: _localCapability?.supportedAudioEncodings.toSet(),
            remoteCodecs:
                peerSession?.capability?.supportedAudioEncodings.toSet(),
          );
    final negotiatedVideo = videoSpec == null
        ? null
        : _negotiateVideoFor(
            localSpec: videoSpec,
            remoteSpec: peerVideo,
            direction: direction,
            localCapability: _localCapability,
            peerCapability: peerSession?.capability,
          );

    final controller = PeripheralStreamController(
      role: role,
      direction: direction,
      spec: negotiatedAudio,
      videoSpec: negotiatedVideo,
      peerId: targetId,
    );
    controller.negotiate();

    final launch = _PeripheralLaunch(
      role: role,
      direction: direction,
      spec: negotiatedAudio,
      videoSpec: negotiatedVideo,
      sessionId: controller.session.sessionId,
    );
    final receipt = await sendCommand(targetId, DeviceCommand.peripheralStart, {
      'peripheral': role.name,
      'direction': direction.name,
      // 会话 ID 随信令透传，便于后续同一媒体连接上多路会话按会话路由；
      // 当前单会话通道仍按 peerId:role 匹配，sessionId 先在两端对齐。
      'sessionId': controller.session.sessionId,
      if (negotiatedAudio != null) 'spec': negotiatedAudio.toJson(),
      if (negotiatedVideo != null) 'videoSpec': negotiatedVideo.toJson(),
    });

    if (receipt.success) {
      controller.activate();
      _ensureHealthTicker();
      unawaited(_nativeStartSource(controller));
      unawaited(_ensureMediaChannel(controller));
    } else {
      controller.fail(receipt.message ?? _dict.peripheralStartFailed);
    }
    // 失败同样保留 error 会话，便于 UI 呈现可读错误；停止时统一清空。
    final key = _peripheralKey(targetId, role);
    _peripheralControllers[key] = controller;
    // 记住这次是怎么起的：断链后只有按原物重发，对端才知道要恢复哪一路。
    _peripheralLaunches[key] = launch;
    _cancelRecovery(key);
    // 通道可能先于会话挂载：激活后若通道已在，重挂 sink 回放桥接，
    // 与入站同意路径对齐；source 方向由桥接内部按方向跳过。
    final channel = _streamChannels[key];
    if (channel != null) _wireSinkBridge(key, channel);
    _notify();
    return receipt;
  }

  /// 停止外设串流会话并下发 `peripheralStop`，释放本地状态。
  ///
  /// 指定 [peerId] + [role] 只停对应会话；仅传 [peerId] 停该对端全部会话；
  /// 都不传则停当前选中对端全部会话。
  Future<void> stopPeripheral({String? peerId, PeripheralRole? role}) async {
    final targetId = peerId ?? selectedPeerId;
    if (targetId == null) {
      _peripheralControllers.clear();
      _notify();
      return;
    }

    Iterable<MapEntry<String, PeripheralStreamController>> entries() =>
        _peripheralControllers.entries
            .where((e) => e.key.startsWith('$targetId:'));

    final toStop = role != null
        ? entries().where((e) => e.value.session.role == role).toList()
        : entries().toList();

    for (final entry in toStop) {
      final controller = _peripheralControllers.remove(entry.key)!;
      _nativeStopPeripheral(controller);
      controller.stop(_dict.userStoppedStream);
      await _detachStreamChannel(entry.key);
      // 清掉旧采样窗口，避免重连同角色时残留上一段会话的字节 / 帧数。
      _streamSamples.remove(entry.key);
      // 同时丢掉最后一帧：否则刚停掉的投屏 / 摄像头还会在卡片上挂到过期
      // （3 秒），看起来像「已经停了但画面还在动」。
      _latestVideoFrames.remove(entry.key);
      _lastVideoNotifyAt.remove(entry.key);
      // 用户主动停：恢复定时器与入参快照一并丢掉，别让它自己又爬起来。
      _cancelRecovery(entry.key);
      _peripheralLaunches.remove(entry.key);
      await sendCommand(targetId, DeviceCommand.peripheralStop, {
        'peripheral': controller.session.role.name,
        'sessionId': controller.session.sessionId,
      });
    }
    _notify();
  }

  /// 释放周期定时器与中继连接。
  void dispose() {
    _disposed = true;
    // 应用退出时收掉常驻前台服务，别留一条「还在后台连着」的通知。
    unawaited(_keepAlive.stop());
    _restoreGlobalHandlers?.call();
    _restoreGlobalHandlers = null;
    _historySaveTimer?.cancel();
    _historySaveTimer = null;
    _localTimer?.cancel();
    _relayTimer?.cancel();
    _lanTimer?.cancel();
    for (final timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
    for (final timer in _recoveryTimers.values) {
      timer.cancel();
    }
    _recoveryTimers.clear();
    _recoveryFailures.clear();
    _peripheralLaunches.clear();
    for (final link in _fileLinks.values) {
      unawaited(link.close());
    }
    _fileLinks.clear();
    for (final link in _outboundLinks.values) {
      link.abort();
    }
    _outboundLinks.clear();
    _fileClaims.clear();
    _fileServerSub?.cancel();
    _fileServerSub = null;
    _fileServer?.close();
    _fileServer = null;
    _fileServerReady = null;
    _completionWaiters.clear();
    _resumeWaiters.clear();
    _relay?.dispose();
    _lan?.dispose();
    _directLink?.dispose();
    _directLink = null;
    _directServer?.dispose();
    _directServer = null;
    _directServerChannel?.dispose();
    _directServerChannel = null;
    _channel?.dispose();
    _channel = null;
    _inFlight.clear();
    _inFlightByPeer.clear();
    _lastReceipt.clear();
    _commandTraces.clear();
    _healthTicker?.cancel();
    _healthTicker = null;
    _alertsStore.clearCooldown();
    for (final entry in _peripheralControllers.entries) {
      _nativeStopPeripheral(entry.value);
    }
    _peripheralControllers.clear();
    for (final key in _streamChannels.keys.toList()) {
      unawaited(_detachStreamChannel(key));
    }
    _streamChannels.clear();
    // 与通道表解耦的兜底：显式取消并清空所有 sink 桥接订阅，避免键不在
    // 通道表的残留订阅持有回调。
    for (final sub in _sinkBridgeSubs.values) {
      unawaited(sub.cancel());
    }
    _sinkBridgeSubs.clear();
    _audioGates.clear();
    _playbackAligners.clear();
    _gateTuners.clear();
    _pendingServerChannels.clear();
    unawaited(_mediaServerSub?.cancel());
    unawaited(_mediaServer?.close());
    _mediaServer = null;
    _mediaServerSub = null;
    _mediaServerReady = null;
    _streamSamples.clear();
    _relayRegistered = false;
    _relayFailures = 0;
    super.dispose();
  }
}

/// 告警规则与其级别（规则模型本身不含级别，在此配套）。
class _AlertRuleSpec {
  final AlertRule rule;
  final AlertLevel level;

  const _AlertRuleSpec({required this.rule, required this.level});
}

/// 会话帧采样器：在时间窗口内估算帧率、码率、抖动，并按帧序号缺口估算丢包。
///
/// 纯本地统计，不依赖定时器；采样结果回填到会话质量模型，供 UI 状态条展示。
class _FrameSample {
  static const int _windowMs = 5000;
  static const int _maxFrames = 120;

  /// 单帧序号缺口的封顶值，避免脏序号 / 序号回绕把丢包率刷爆。
  static const int _maxGap = 60;

  final List<int> _at = [];

  /// 最后一帧的到达时刻（Unix 毫秒）；从未收到帧为 null。
  ///
  /// 注意：[_prune] 会裁掉窗口外的历史，但这里要看的是「多久没来帧」，
  /// 所以单独留一份，不随时间窗消失。
  int? _lastFrameAtMs;

  int? get lastFrameAtMs => _lastFrameAtMs;
  final List<int> _frameBytes = [];
  int? _lastSeq;
  int _arrived = 0;
  int _lost = 0;

  void record(int bytes, int now, {int? seq}) {
    _lastFrameAtMs = now;
    _at.add(now);
    _frameBytes.add(bytes);
    if (seq != null) {
      if (_lastSeq == null) {
        _lastSeq = seq;
      } else if (seq > _lastSeq!) {
        final gap = (seq - _lastSeq! - 1).clamp(0, _maxGap);
        if (gap > 0) _lost += gap;
        _lastSeq = seq;
      }
      // seq <= _lastSeq：乱序 / 重复，不计丢包，也不回退基线序号。
      _arrived++;
    }
    while (_at.length > _maxFrames) {
      _at.removeAt(0);
      _frameBytes.removeAt(0);
    }
    _prune(now);
  }

  void _prune(int now) {
    while (_at.isNotEmpty && now - _at.first > _windowMs) {
      _at.removeAt(0);
      _frameBytes.removeAt(0);
    }
  }

  StreamQualityStats? sample(int now, {int bufferDepthMs = 0}) {
    _prune(now);
    if (_at.isEmpty) return null;
    final seconds = _windowMs / 1000;
    final totalBytes = _frameBytes.fold<int>(0, (sum, b) => sum + b);

    double jitterMs = 0;
    if (_at.length >= 2) {
      final gaps = <double>[
        for (var i = 1; i < _at.length; i++) (_at[i] - _at[i - 1]).toDouble(),
      ];
      final avg = gaps.reduce((a, b) => a + b) / gaps.length;
      final variance =
          gaps.map((g) => (g - avg) * (g - avg)).reduce((a, b) => a + b) /
              gaps.length;
      jitterMs = sqrt(variance);
    }

    final total = _arrived + _lost;
    final packetLoss = total > 0 ? (_lost / total).clamp(0, 1).toDouble() : 0.0;

    return StreamQualityStats(
      fps: _at.length / seconds,
      bytesPerSec: (totalBytes / seconds).round(),
      jitterMs: jitterMs,
      packetLoss: packetLoss,
      bufferDepthMs: bufferDepthMs,
      updatedAt: now,
    );
  }
}

/// 续传探测应答：对端已收字节数 + 它的文件 TCP 端口（未起监听时为 null）。
class _ProbeReply {
  const _ProbeReply(this.offset, this.tcpPort, [this.prefixCrc]);

  final int offset;
  final int? tcpPort;

  /// 对端已收字节的采样 CRC32；旧版本对端不回，退化成只按长度续传。
  final int? prefixCrc;
}

/// 已受理的入站文件声明：TCP 连接不带身份，靠它把连接认回到具体对端。
class _InboundFileClaim {
  const _InboundFileClaim({
    required this.peerId,
    required this.name,
    this.relativePath = '',
    required this.totalBytes,
    required this.expiresAt,
  });

  final String peerId;
  final String name;

  /// 发送端声明的相对目录（`photos/2024/b.jpg`）；空表示平铺进收件箱。
  final String relativePath;
  final int? totalBytes;
  final DateTime expiresAt;
}

/// 一条外设会话的启动入参快照：断链恢复时按它原样重发，不重新协商、不改规格。
class _PeripheralLaunch {
  const _PeripheralLaunch({
    required this.role,
    required this.direction,
    required this.sessionId,
    this.spec,
    this.videoSpec,
  });

  final PeripheralRole role;
  final PeripheralStreamDirection direction;
  final String sessionId;
  final AudioStreamSpec? spec;
  final VideoStreamSpec? videoSpec;
}
