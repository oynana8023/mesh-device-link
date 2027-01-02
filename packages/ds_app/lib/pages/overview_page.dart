import 'package:material_ui/material_ui.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import '../l10n/app_localizations.dart';
import '../mesh_repository.dart';
import 'hardware_spec_card.dart';
import 'page_common.dart';
import 'shared_widgets.dart';
import 'quick_action_dialog.dart';
import '../touchpad_screen.dart';
import '../widgets/audio_output_picker.dart';
import '../widgets/capture_target_picker.dart';

MetricData _toMetricData(TelemetryMetric m) => MetricData(
      label: m.label ?? m.key,
      value: formatValue(m.value),
      unit: m.unit,
      icon: metricIcon(m.key),
      accent: metricAccent(m.key),
      ratio: m.unit == '%' ? m.value / 100 : null,
    );

/// 概览页：跟随当前选中设备（本机 / 对端）展示关键指标、趋势、进程、蓝牙、外设分区与快捷动作。
class OverviewPage extends StatefulWidget {
  final MeshRepository repository;

  const OverviewPage({required this.repository});

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  /// 各角色用户在出站发起前选定的串流方向；缺省回落 [defaultDirectionFor]。
  final Map<PeripheralRole, PeripheralStreamDirection> _pickedDirection = {};

  PeripheralStreamDirection _dirFor(PeripheralRole role) =>
      _pickedDirection[role] ?? defaultDirectionFor(role);

  /// 仅双向角色（speaker）提供 source/sink 分段；其余角色方向固定。
  List<PeripheralStreamDirection>? _directionOptions(PeripheralRole role) =>
      role == PeripheralRole.speaker
          ? const [
              PeripheralStreamDirection.sink,
              PeripheralStreamDirection.source,
            ]
          : null;

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final strings = AppLocalizations.of(context).strings;
    final info = context.responsive(repository.platform);
    final peer = repository.selectedPeer;
    final peerId = peer?.device.deviceId;
    final diag = peerId != null ? repository.diagnosticsFor(peerId) : null;
    DiagnosticIssue? controlHint;
    if (diag != null) {
      for (final issue in diag.issues) {
        if (issue.severity != DiagnosticSeverity.ok) {
          controlHint = issue;
          break;
        }
      }
    }
    // 概览跟随当前选中设备：选中本机看本机，选中对端看对端；未选中时回落本机。
    final activeId = peerId ?? repository.localDeviceId;
    final metrics = repository.metricsOf(activeId).map(_toMetricData).toList();
    final processes = repository
        .processesOf(activeId)
        .map((p) => ProcessData(
              name: p.name,
              pid: p.pid,
              cpuPercent: p.cpuPercent,
              memoryMb: p.memoryMb,
              foreground: p.foreground,
              packageName: p.packageName,
            ))
        .toList();
    final bluetooth = repository
        .bluetoothOf(activeId)
        .map((b) => BluetoothData(
              name: b.name,
              kind: strings.bluetoothKindLabel(b.kind),
              connected: b.connected,
              batteryPercent: b.batteryPercent,
              address: b.address,
            ))
        .toList();
    final displays = repository.displaysOf(activeId);
    final summary = repository.summaryOf(activeId);
    final media = repository.mediaOf(activeId);
    bool canRun(DeviceCommand command) =>
        repository.commandAvailable(peerId, command);
    final busy = peerId != null && repository.hasInFlight(peerId);
    final activeName = peerId == null
        ? repository.localDisplayName
        : peer?.device.info.displayName ?? strings.fallbackName;

    final sideBySide = info.twoColumnContent;
    // 双栏时主列收窄，网格最多两列，避免卡片被挤扁。
    final mainColumns =
        sideBySide && info.metricColumns > 2 ? 2 : info.metricColumns;

    final mainChildren = <Widget>[
      _LinkBanner(repository: repository),
      _DeviceSwitchBar(repository: repository),
      if (peer != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              ConnectionBadge(
                online: peer.online,
                channel: peer.device.channel,
                latencyMs: repository.latencyOf(peer.device.deviceId),
              ),
              const Spacer(),
              if (summary != null)
                _SummaryChip(text: formatUptime(summary.uptimeMs, strings)),
            ],
          ),
        ),
      SectionHeader(title: activeName),
      if (metrics.isEmpty)
        EmptyHint(text: _telemetryEmptyHint(peer, peerId, repository, strings))
      else
        // 高度交给内容：卡片里几行字就占几行高，不再用固定宽高比拉平。
        AdaptiveGrid(
          columns: mainColumns,
          spacing: 12,
          children: metrics
              .map((m) => MetricCard(
                    label: m.label,
                    value: m.value,
                    unit: m.unit,
                    icon: m.icon,
                    accent: m.accent,
                    ratio: m.ratio,
                    subtitle: m.subtitle,
                  ))
              .toList(),
        ),
      SectionHeader(title: strings.sectionHardware),
      HardwareSpecCard(
        hardware: activeId == repository.localDeviceId
            ? repository.localHardware
            : peer?.device.hardware,
        strings: strings,
      ),
      const SizedBox(height: 12),
      SectionHeader(title: strings.sectionTrend),
      _TrendSection(repository: repository, peerId: peerId),
      SectionHeader(title: strings.sectionMedia),
      MediaControlBar(
        state: media,
        busy: busy,
        onPrev: canRun(DeviceCommand.mediaPrevious)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPrevious)
            : null,
        onPlayPause: canRun(DeviceCommand.mediaPlayPause)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaPlayPause)
            : null,
        onNext: canRun(DeviceCommand.mediaNext)
            ? () =>
                _dispatch(context, repository, peerId, DeviceCommand.mediaNext)
            : null,
        onMute: canRun(DeviceCommand.mediaMuteToggle)
            ? () => _dispatch(
                context, repository, peerId, DeviceCommand.mediaMuteToggle)
            : null,
      ),
      SectionHeader(title: strings.sectionSystem),
      SystemControlPanel(
        canVolume: canRun(DeviceCommand.volumeSet),
        canBrightness: canRun(DeviceCommand.displayBrightnessSet),
        canFlashlight: canRun(DeviceCommand.flashlightToggle),
        canRing: canRun(DeviceCommand.ringPhone),
        canStop: canRun(DeviceCommand.mediaStop),
        canDisplayPower: canRun(DeviceCommand.displayPower),
        volume: repository.metricValueOf(activeId, 'audio.volume')?.round(),
        brightness:
            repository.metricValueOf(activeId, 'display.brightness')?.round(),
        onVolume: (v) => _dispatch(context, repository, peerId,
            DeviceCommand.volumeSet, {'volume': v}),
        onBrightness: (b) => _dispatch(context, repository, peerId,
            DeviceCommand.displayBrightnessSet, {'brightness': b}),
        onFlashlight: (on) => _dispatch(context, repository, peerId,
            DeviceCommand.flashlightToggle, {'on': on}),
        onRing: () =>
            _dispatch(context, repository, peerId, DeviceCommand.ringPhone),
        onStop: () =>
            _dispatch(context, repository, peerId, DeviceCommand.mediaStop),
        onDisplayPower: (on) => _dispatch(context, repository, peerId,
            DeviceCommand.displayPower, {'on': on}),
      ),
      if (controlHint != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            controlHint.message,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: DSTheme.textSecondary,
                ),
          ),
        ),
      ..._peripheralSection(
        context,
        repository,
        peerId,
        resolveDirection: _dirFor,
        directionOptions: _directionOptions,
        onPickDirection: (role, dir) =>
            setState(() => _pickedDirection[role] = dir),
      ),
      SectionHeader(
        title: strings.quickActionSection,
        trailing: IconButton(
          tooltip: strings.quickActionSectionTooltip,
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => QuickActionEditorDialog(repository: repository),
          ),
          icon: const Icon(Icons.tune, size: 20),
        ),
      ),
      GlassPanel(
        onTap: canRun(DeviceCommand.pointerMove)
            ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TouchpadScreen(repository: repository),
                  ),
                )
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderRadius: 16,
        child: Row(
          children: [
            const Icon(Icons.touch_app_outlined, color: DSTheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(strings.touchpadMode,
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            const Icon(Icons.chevron_right, color: DSTheme.textSecondary),
          ],
        ),
      ),
      const SizedBox(height: 12),
      QuickActionPanel(
        actions: repository.quickActions,
        // 命令类动作指向的白名单条目可能已经被删掉：这种按钮点了也不会有反应，
        // 干脆置灰并说明原因。
        isActionRunnable: (action) =>
            action.kind != QuickActionKind.runCommand ||
            repository.settings.commandWhitelist.any(
              (entry) => entry.id == (action.target ?? ''),
            ),
        unavailableHint: strings.quickActionCommandMissing,
        onShortcut: canRun(DeviceCommand.sendShortcut)
            ? (chord) => _dispatch(context, repository, peerId,
                DeviceCommand.sendShortcut, {'chord': chord.toJson()})
            : null,
        onQuickAction: canRun(DeviceCommand.runQuickAction)
            ? (action) => _dispatch(
                    context, repository, peerId, DeviceCommand.runQuickAction, {
                  'actionId': action.id,
                  'target': action.target,
                  // 侧车要靠 kind 决定走哪条路（组合键 / 启动应用 / 打开网址），
                  // 只发 target 的话原生无从判断。
                  'kind': action.kind.name,
                  'shortcut': action.shortcut?.toJson(),
                })
            : null,
      ),
    ];

    final sideChildren = <Widget>[
      SectionHeader(title: strings.sectionProcess),
      if (processes.isEmpty)
        EmptyHint(text: strings.emptyProcess)
      else
        ...processes.map((p) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ProcessTile(
                name: p.name,
                pid: p.pid,
                cpuPercent: p.cpuPercent,
                memoryMb: p.memoryMb,
                foreground: p.foreground,
                packageName: p.packageName,
              ),
            )),
      SectionHeader(title: strings.sectionBluetooth),
      if (bluetooth.isEmpty)
        EmptyHint(text: strings.emptyBluetooth)
      else
        ...bluetooth.map((b) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _BluetoothRow(device: b),
            )),
      SectionHeader(title: strings.sectionDisplay),
      if (displays.isEmpty)
        EmptyHint(text: strings.emptyDisplay)
      else
        ...displays.map((d) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DisplayTile(display: d),
            )),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: mainChildren,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  // 侧栏按窗口宽度取比例并夹住上下限：窄窗不挤主列，宽窗不浪费。
                  width: (info.width * 0.34).clamp(280.0, 380.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sideChildren,
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [...mainChildren, ...sideChildren],
            ),
    );
  }

  /// 下发命令并按回执呈现提示：失败 / 超时 / 无响应给出可见反馈，成功不打扰。
  static Future<void> _dispatch(
    BuildContext context,
    MeshRepository repository,
    String? peerId,
    DeviceCommand command, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (peerId == null) return;
    final receipt = await repository.sendCommand(peerId, command, args);
    if (!context.mounted) return;
    final strings = AppLocalizations.of(context).strings;
    final message = receiptToast(strings, receipt);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

/// 外设复用分区：喇叭 / 麦克风 / 摄像头 / 收音机 / 副屏扩展。
///
/// 采集、编码与播放尚未落地，卡片按能力声明与对端在线情况置可用 / 禁用；
/// 未接入角色的开关禁用，不展示假成功。
/// 音频 sink 会话的链路时延文案：只有真收到过带时间戳的帧才有值，否则返回 null。
String? _audioLatencyLabel(
  BuildContext context,
  MeshRepository repository,
  String? peerId,
  PeripheralRole role,
  PeripheralStreamSession? session,
  bool isVideo,
) {
  if (isVideo || peerId == null || session == null) return null;
  if (session.direction != PeripheralStreamDirection.sink) return null;
  final ms = repository.audioLinkLatencyMsOf(peerId, role);
  if (ms == null || ms < 0) return null;
  final drops = repository.lateAudioDropsOf(peerId, role);
  final strings = AppLocalizations.of(context).strings;
  return drops > 0
      ? strings.audioLatencyWithDropsLabel(ms, drops)
      : strings.audioLatencyLabel(ms);
}

/// 「看着通但没数据」的提醒文案：链路绿着却半天没声音 / 没画面。
///
/// 视频「等首帧」已有独立占位文案，这里只在音频等首帧时补一句，
/// 以及两边都适用的沉默告警（超过阈值仍无帧）。
String? _streamSilenceLabel(
  BuildContext context,
  MeshRepository repository,
  String? peerId,
  PeripheralRole role,
  PeripheralStreamSession? session,
  bool isVideo,
) {
  if (peerId == null || session == null) return null;
  if (session.direction != PeripheralStreamDirection.sink) return null;
  final health = repository.streamHealthOf(peerId, role);
  if (health == null) return null;
  final strings = AppLocalizations.of(context).strings;
  return switch (health.state) {
    StreamHealthState.silent =>
      strings.streamSilentHint((health.silentMs / 1000).ceil()),
    StreamHealthState.waitingFirstFrame =>
      isVideo ? null : strings.awaitingFirstAudio,
    StreamHealthState.flowing => null,
  };
}

List<Widget> _peripheralSection(
  BuildContext context,
  MeshRepository repository,
  String? peerId, {
  required PeripheralStreamDirection Function(PeripheralRole) resolveDirection,
  required List<PeripheralStreamDirection>? Function(PeripheralRole)
      directionOptions,
  required void Function(PeripheralRole, PeripheralStreamDirection)
      onPickDirection,
}) {
  final strings = AppLocalizations.of(context).strings;
  Widget cardFor(PeripheralRole role) {
    final declared =
        repository.localCapability?.peripheralRoles.contains(role) ?? false;
    final available = declared && peerId != null;
    // 区分禁用原因：未选对端 → 先选设备；已连但角色管线未接通 → 如实标注，
    // 避免误读为连接问题。
    final disabledHint = peerId == null
        ? strings.peripheralSelectHint
        : (declared ? null : strings.peripheralNotReady);
    final session =
        peerId == null ? null : repository.peripheralSessionOf(peerId, role);
    final active = session?.isActive ?? false;
    final pending = session?.isPending ?? false;
    final quality = peerId == null ? null : repository.qualityOf(peerId, role);
    final fallback =
        session?.spec?.isFallback ?? session?.videoSpec?.isFallback ?? false;
    // 视频 sink 会话：Dart 侧直接解码显示最新一帧（MJPEG），不依赖原生渲染。
    final isVideo =
        role == PeripheralRole.camera || role == PeripheralRole.extendedScreen;
    final frame = (isVideo && peerId != null)
        ? repository.latestVideoFrameOf(peerId, role)
        : null;
    // 预览比例取会话协商的视频规格：1080p 按 16:9、竖屏手机按 9:16，避免拉伸
    // 与上下黑边；规格缺失时组件内回落 16:10。
    final videoSpec = session?.videoSpec;
    final previewAspect =
        (videoSpec != null && videoSpec.width > 0 && videoSpec.height > 0)
            ? videoSpec.width / videoSpec.height
            : null;
    // 触摸回传只在「看对端屏幕 + 自己对端声明可注入指针」时开放：
    // 本机推屏给别人、或对端没声明 pointerMove 时不挂手势，避免点半天没反应。
    final canRemoteTouch = isVideo &&
        role == PeripheralRole.extendedScreen &&
        peerId != null &&
        frame != null &&
        session?.direction == PeripheralStreamDirection.sink &&
        repository.commandAvailable(peerId, DeviceCommand.pointerMove);
    return PeripheralCard(
      role: role,
      onPreviewTap: canRemoteTouch
          ? (unit) => repository.tapPointerOnPreview(peerId, unit.dx, unit.dy)
          : null,
      // 双击：远端要「双击打开 / 选中单词 / 双击全屏」时，两次单击不等价
      // （会变成两次独立点击），必须把双击意图原样传下去。
      onPreviewDoubleTap: canRemoteTouch
          ? (unit) => repository.tapPointerOnPreview(
                peerId,
                unit.dx,
                unit.dy,
                doubleTap: true,
              )
          : null,
      onPreviewDrag: canRemoteTouch
          ? (phase, unit) =>
              repository.dragPointerOnPreview(peerId, phase, unit.dx, unit.dy)
          : null,
      onPreviewScroll: canRemoteTouch
          ? (dy) => repository.scrollPointerOnPreview(peerId, dy)
          : null,
      available: available,
      active: active,
      pending: pending,
      state: session?.state,
      quality: quality,
      // 视频 sink 才显示画质档位：那是接收端自己算出来、正在生效的旋钮。
      tuningLabel: isVideo &&
              session?.direction == PeripheralStreamDirection.sink &&
              peerId != null
          ? repository.videoQualityOf(peerId, role).label
          : null,
      latencyLabel: _audioLatencyLabel(
        context,
        repository,
        peerId,
        role,
        session,
        isVideo,
      ),
      silenceLabel: _streamSilenceLabel(
        context,
        repository,
        peerId,
        role,
        session,
        isVideo,
      ),
      // 重连进度与手动重试：自动恢复会自己跑，但用户不该只能干等。
      recoveryLabel: session == null
          ? null
          : repository.peripheralRecoveryLabelOf(peerId ?? '', role),
      onRetry: session == null
          ? null
          : () => repository.retryPeripheralNow(peerId: peerId, role: role),
      // 编码行：只写会话真的协商成了什么，没有会话就不写。
      codecLabel: session == null
          ? null
          : (isVideo
              ? (session.videoSpec == null
                  ? null
                  : strings.videoEncodingLabel(session.videoSpec!.encoding))
              : (session.spec == null
                  ? null
                  : strings.audioEncodingLabel(session.spec!.encoding))),
      errorMessage: session?.errorMessage,
      previewAspect: previewAspect,
      // 视频会话已 active 但还没有首帧时给一行提示，别让用户对着空白猜。
      awaitingFirstFrame: isVideo &&
          frame == null &&
          session?.state == PeripheralStreamState.active,
      fallback: fallback,
      disabledHint: disabledHint,
      directionOptions: directionOptions(role),
      selectedDirection: resolveDirection(role),
      onDirectionChanged: (dir) => onPickDirection(role, dir),
      onAccept: pending
          ? () => repository.acceptInboundPeripheral(peerId!, role)
          : null,
      onReject: pending
          ? () => repository.rejectInboundPeripheral(peerId!, role)
          : null,
      preview: frame == null
          ? null
          : Image.memory(
              frame,
              gaplessPlayback: true,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
      onToggle: available
          ? (on) {
              if (on) {
                final isVideo = role == PeripheralRole.camera ||
                    role == PeripheralRole.extendedScreen;
                repository.startPeripheral(
                  role: role,
                  direction: resolveDirection(role),
                  spec: isVideo ? null : const AudioStreamSpec(),
                  videoSpec: isVideo ? const VideoStreamSpec() : null,
                  peerId: peerId,
                );
              } else {
                repository.stopPeripheral(peerId: peerId, role: role);
              }
            }
          : null,
    );
  }

  return [
    SectionHeader(title: strings.sectionPeripheral),
    // 副屏投到哪块屏 / 是否画鼠标指针：只有对端是电脑（Windows 侧车认
    // monitorIndex）时才露，手机端没有这个参数。
    if (peerId != null && captureTargetAvailable(repository, peerId))
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: CaptureTargetEntry(repository: repository, peerId: peerId),
      ),
    // 摄像头前后置：本机是手机（采集端）且有摄像头角色才露。
    if (peerId != null && cameraFacingAvailable(repository, peerId))
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: CameraFacingEntry(repository: repository),
      ),
    // 对端声音从哪个音响出来：只有对端声明了 audioOutputSet 才给这个入口。
    if (peerId != null && audioOutputAvailable(repository, peerId))
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AudioOutputEntry(repository: repository, peerId: peerId),
      ),
    for (final role in PeripheralRole.values)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: cardFor(role),
      ),
  ];
}

/// 关键指标趋势曲线区块：仅展示已有样本的指标。
class _TrendSection extends StatelessWidget {
  final MeshRepository repository;
  final String? peerId;

  const _TrendSection({required this.repository, this.peerId});

  static const _watchKeys = [
    'cpu.usage',
    'cpu.temperature',
    'cpu.frequency',
    'gpu.usage',
    'gpu.temperature',
    'memory.used',
    'memory.available',
    'storage.used',
    'battery.level',
    'fan.speed',
    'network.up',
    'network.down',
    'display.brightness',
  ];

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    // 选中对端时展示对端趋势；未选中则回退到本机历史，避免本机采集
    // 的指标曲线在概览完全不可见。
    final pid = peerId ?? repository.localDeviceId;
    final series = _watchKeys
        .map((key) => repository.seriesOf(pid, key))
        .where((s) => s.points.isNotEmpty)
        .toList();
    if (series.isEmpty) {
      return EmptyHint(text: strings.emptyTrend);
    }
    return Column(
      children: [
        for (final s in series)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassPanel(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.label ?? s.key,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  TrendChart(
                    values: s.values,
                    color: metricAccent(s.key),
                    height: 64,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryChip extends StatelessWidget {
  final String text;

  const _SummaryChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: DSTheme.glassOf(context),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: Theme.of(context).textTheme.labelSmall),
    );
  }
}

/// 蓝牙设备行：名称 / 类型 / 连接态。
class _BluetoothRow extends StatelessWidget {
  final BluetoothData device;

  const _BluetoothRow({required this.device});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    final theme = Theme.of(context);
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.bluetooth,
              color:
                  device.connected ? DSTheme.primary : DSTheme.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(device.name, style: theme.textTheme.titleMedium),
                Text(device.kind ?? strings.kindOther,
                    style: theme.textTheme.labelSmall),
                if ((device.address ?? '').isNotEmpty)
                  Text(device.address!,
                      style: theme.textTheme.labelSmall
                          ?.copyWith(color: DSTheme.textSecondary)),
              ],
            ),
          ),
          Text(
              device.connected
                  ? strings.deviceConnected
                  : strings.deviceDisconnected,
              style: theme.textTheme.bodyMedium?.copyWith(
                color:
                    device.connected ? DSTheme.success : DSTheme.textSecondary,
              )),
        ],
      ),
    );
  }
}

/// 设备切换条：本机置顶，其后为已配对对端；点选切换概览查看对象。
class _DeviceSwitchBar extends StatelessWidget {
  final MeshRepository repository;

  const _DeviceSwitchBar({required this.repository});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selectedId = repository.selectedPeerId;
    final peers = repository.peers;

    Widget chip(
        {required String id, required String label, required bool local}) {
      final selected = local ? selectedId == null : selectedId == id;
      return Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 4),
        child: ChoiceChip(
          label: Text(label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall),
          selected: selected,
          onSelected: (_) => repository.selectPeer(local ? null : id),
          selectedColor: DSTheme.primary.withValues(alpha: 0.18),
          backgroundColor: DSTheme.glass,
          side: BorderSide(
            color: selected ? DSTheme.primary : DSTheme.glassBorder,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        children: [
          chip(
              id: repository.localDeviceId,
              label: repository.localDisplayName,
              local: true),
          ...peers.map((p) => chip(
                id: p.device.deviceId,
                label: p.device.info.displayName,
                local: false,
              )),
        ],
      ),
    );
  }
}

/// 链路状态横幅：呈现连接中 / 在线 / 离线 / 错误态，错误态提供重试入口。
class _LinkBanner extends StatelessWidget {
  final MeshRepository repository;

  const _LinkBanner({required this.repository});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context).strings;
    var status = repository.linkStatus;
    if (status == MeshLinkStatus.disconnected) return const SizedBox.shrink();

    // 选中本机时，横幅以本机采集读数为准，不套用对端直连 / 中继链路的
    // connecting / offline，避免本机面板被对端握手状态污染成"正在建立链路"。
    var localPendingText = false;
    final isLocal = repository.selectedPeerId == null;
    if (isLocal && status != MeshLinkStatus.error) {
      final hasLocal =
          repository.metricsOf(repository.localDeviceId).isNotEmpty;
      status = hasLocal ? MeshLinkStatus.online : MeshLinkStatus.connecting;
      localPendingText = !hasLocal;
    }

    final theme = Theme.of(context);
    final (Color color, IconData icon, String text) = switch (status) {
      MeshLinkStatus.connecting => (
          DSTheme.primary,
          Icons.cloud_sync_outlined,
          localPendingText
              ? strings.linkCollectingLocal
              : strings.linkEstablishing
        ),
      MeshLinkStatus.online => (
          DSTheme.success,
          Icons.cloud_done_outlined,
          strings.linkOnline
        ),
      MeshLinkStatus.offline => (
          DSTheme.peach,
          Icons.cloud_off_outlined,
          strings.linkOffline
        ),
      MeshLinkStatus.error => (
          DSTheme.danger,
          Icons.error_outline,
          repository.linkError ?? strings.linkFail
        ),
      MeshLinkStatus.disconnected => (
          DSTheme.textSecondary,
          Icons.cloud_outlined,
          strings.linkIdle
        ),
    };
    final isBusy = status == MeshLinkStatus.connecting;
    final isError = status == MeshLinkStatus.error;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassPanel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (isBusy)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, color: color, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isError)
              TextButton(
                onPressed: () => repository.startRelayDiscovery(),
                child: Text(strings.retry),
              ),
          ],
        ),
      ),
    );
  }
}

/// 遥测空态文案：区分"尚未收到对端帧"、"收到过但对端无读数"、离线 / 本机空态。
String _telemetryEmptyHint(PeerSession? peer, String? peerId,
    MeshRepository repo, AppStringsDictionary strings) {
  if (peer == null || peerId == null) return strings.emptyTelemetry;
  if (!peer.online) return strings.emptyTelemetry;
  return repo.hasTelemetrySeen(peerId)
      ? strings.telemetryPeerNoMetric
      : strings.telemetryNotReceived;
}
