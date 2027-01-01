import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import 'l10n/app_localizations.dart';
import 'mesh_repository.dart';
import 'pages/page_common.dart';

/// 手机触摸板模式：横屏下触控区占满整屏，媒体条为顶部浮层，
/// 快捷键 / 自定义动作收进可展开的右侧抽屉浮层，默认收起不遮挡触控区；
/// 竖屏进入时给出横屏提示，控制项纵向铺开。
///
/// 手势识别后经仓库下发输入命令；指针注入、按键映射等原生细节
/// 待真机验收（docs/11、docs/12）。
class TouchpadScreen extends StatefulWidget {
  final MeshRepository repository;

  const TouchpadScreen({super.key, required this.repository});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen> {
  /// 指针归一化位置（0–1），仅用于触控区内可视化。
  Offset _pointer = const Offset(0.5, 0.5);

  /// 横屏右侧动作抽屉是否展开；默认收起，让触控区占满整屏。
  bool _actionsOpen = false;

  MeshRepository get _repo => widget.repository;
  String? get _peerId => _repo.selectedPeerId;

  /// 某命令对当前对端是否可下发（通道在线 + 权限覆盖 + 能力声明包含）。
  bool canRun(DeviceCommand command) =>
      _repo.commandAvailable(_peerId, command);

  Future<void> _send(DeviceCommand command, Map<String, dynamic> args) async {
    final peerId = _peerId;
    if (peerId == null || !canRun(command)) return;
    await _repo.sendCommand(peerId, command, args);
  }

  void _tap(String button) =>
      _send(DeviceCommand.pointerTap, {'button': button});

  void _move(double dx, double dy) {
    setState(() {
      final next = _pointer + Offset(dx / 300, dy / 300);
      _pointer = Offset(
        next.dx.clamp(0.0, 1.0),
        next.dy.clamp(0.0, 1.0),
      );
    });
    _send(DeviceCommand.pointerMove, {'dx': dx, 'dy': dy});
  }

  void _drag(String phase, double dx, double dy) {
    _send(DeviceCommand.pointerDrag, {
      'button': 'left',
      'phase': phase,
      'dx': dx,
      'dy': dy,
    });
  }

  void _scroll(double dx, double dy) =>
      _send(DeviceCommand.pointerScroll, {'dx': dx, 'dy': dy});

  @override
  Widget build(BuildContext context) {
    final info = context.responsive(_repo.platform);
    final peer = _repo.selectedPeer;
    final media = _peerId == null ? null : _repo.mediaOf(_peerId!);
    final canControl = canRun(DeviceCommand.pointerMove);
    final busy = _peerId != null && _repo.hasInFlight(_peerId!);
    final strings = AppLocalizations.of(context).strings;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Text(strings.touchpadMode),
        actions: [
          if (peer != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ConnectionBadge(
                online: peer.online,
                channel: peer.device.channel,
                latencyMs: _repo.latencyOf(peer.device.deviceId),
              ),
            ),
        ],
      ),
      body: DSBackgroundGradient(
        child: SafeArea(
          child: info.isLandscape
              ? _buildLandscape(media, busy, canControl)
              : _buildPortrait(media, busy),
        ),
      ),
    );
  }

  /// 横屏：触控区占满整屏，媒体条浮在顶部，动作抽屉默认收起。
  Widget _buildLandscape(MediaState? media, bool busy, bool canControl) {
    return Stack(
      children: [
        Positioned.fill(
          child: _TouchpadArea(
            pointer: _pointer,
            enabled: canControl,
            onTap: _tap,
            onMove: _move,
            onDrag: _drag,
            onScroll: _scroll,
          ),
        ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: _MediaBar(
            repository: _repo,
            peerId: _peerId,
            media: media,
            busy: busy,
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: _ActionsToggle(
            open: _actionsOpen,
            onTap: () => setState(() => _actionsOpen = !_actionsOpen),
          ),
        ),
        if (_actionsOpen)
          Positioned(
            right: 12,
            top: 76,
            width: 280,
            // 不再用 bottom 把面板拉满整屏：内容少时它就矮，内容多时被
            // maxHeight 卡住再滚动，屏幕上不会挂一个空心大板。
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height - 96,
              ),
              child: GlassPanel(
                borderRadius: 20,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: _QuickPanel(
                    repository: _repo,
                    peerId: _peerId,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 竖屏：横屏提示 + 控制项纵向铺开。
  Widget _buildPortrait(MediaState? media, bool busy) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: _PortraitHint(),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(right: 4, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _MediaBar(
                  repository: _repo,
                  peerId: _peerId,
                  media: media,
                  busy: busy,
                ),
                const SizedBox(height: 12),
                _QuickPanel(
                  repository: _repo,
                  peerId: _peerId,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 触控板占位区：左键点按 / 右键点按 / 移动 / 拖拽 / 滚轮手势预留。
class _TouchpadArea extends StatelessWidget {
  final Offset pointer;
  final bool enabled;
  final void Function(String button) onTap;
  final void Function(double dx, double dy) onMove;
  final void Function(String phase, double dx, double dy) onDrag;
  final void Function(double dx, double dy) onScroll;

  const _TouchpadArea({
    required this.pointer,
    this.enabled = true,
    required this.onTap,
    required this.onMove,
    required this.onDrag,
    required this.onScroll,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return IgnorePointer(
          ignoring: !enabled,
          child: Listener(
            onPointerSignal: (signal) {
              if (signal is PointerScrollEvent) {
                onScroll(signal.scrollDelta.dx, signal.scrollDelta.dy);
              }
            },
            child: GestureDetector(
              onTap: () => onTap('left'),
              onSecondaryTap: () => onTap('right'),
              onPanStart: (d) => onDrag('start', 0, 0),
              onPanUpdate: (d) {
                onMove(d.delta.dx, d.delta.dy);
                onDrag('move', d.delta.dx, d.delta.dy);
              },
              onPanEnd: (d) => onDrag('end', 0, 0),
              child: GlassPanel(
                borderRadius: 20,
                padding: EdgeInsets.zero,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      AppLocalizations.of(context).strings.touchpadAreaHint,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: DSTheme.textSecondary),
                    ),
                    Positioned(
                      left: pointer.dx * (constraints.maxWidth - 24),
                      top: pointer.dy * (constraints.maxHeight - 24),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: DSTheme.primary.withValues(alpha: 0.8),
                          shape: BoxShape.circle,
                          boxShadow: DSTheme.softShadow,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 媒体条：播放 / 暂停、上一首、下一首、静音。对端能力 / 权限未覆盖时置灰。
class _MediaBar extends StatelessWidget {
  final MeshRepository repository;
  final String? peerId;
  final MediaState? media;
  final bool busy;

  const _MediaBar({
    required this.repository,
    required this.peerId,
    required this.media,
    required this.busy,
  });

  bool canRun(DeviceCommand command) =>
      repository.commandAvailable(peerId, command);

  Future<void> _send(
    BuildContext context,
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    final pid = peerId;
    if (pid == null || !canRun(command)) return;
    final receipt = await repository.sendCommand(pid, command, args);
    if (!context.mounted) return;
    final strings = AppLocalizations.of(context).strings;
    final message = receiptToast(strings, receipt);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return MediaControlBar(
      state: media,
      busy: busy,
      onPrev: canRun(DeviceCommand.mediaPrevious)
          ? () => _send(context, DeviceCommand.mediaPrevious, const {})
          : null,
      onPlayPause: canRun(DeviceCommand.mediaPlayPause)
          ? () => _send(context, DeviceCommand.mediaPlayPause, const {})
          : null,
      onNext: canRun(DeviceCommand.mediaNext)
          ? () => _send(context, DeviceCommand.mediaNext, const {})
          : null,
      onMute: canRun(DeviceCommand.mediaMuteToggle)
          ? () => _send(context, DeviceCommand.mediaMuteToggle, const {})
          : null,
    );
  }
}

/// 快捷键 / 自定义动作面板：网格按钮，点击分别回传组合键或快捷动作。
class _QuickPanel extends StatelessWidget {
  final MeshRepository repository;
  final String? peerId;

  const _QuickPanel({
    required this.repository,
    required this.peerId,
  });

  bool canRun(DeviceCommand command) =>
      repository.commandAvailable(peerId, command);

  Future<void> _send(
    BuildContext context,
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    final pid = peerId;
    if (pid == null || !canRun(command)) return;
    final receipt = await repository.sendCommand(pid, command, args);
    if (!context.mounted) return;
    final strings = AppLocalizations.of(context).strings;
    final message = receiptToast(strings, receipt);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return QuickActionPanel(
      actions: repository.quickActions,
      onShortcut: canRun(DeviceCommand.sendShortcut)
          ? (chord) => _send(
              context, DeviceCommand.sendShortcut, {'chord': chord.toJson()})
          : null,
      onQuickAction: canRun(DeviceCommand.runQuickAction)
          ? (action) => _send(context, DeviceCommand.runQuickAction, {
                'actionId': action.id,
                'target': action.target,
                // 侧车要靠 kind 决定走哪条路（组合键 / 启动应用 / 打开网址），
                // 只发 target 的话原生无从判断。
                'kind': action.kind.name,
                'shortcut': action.shortcut?.toJson(),
              })
          : null,
    );
  }
}

/// 横屏右下角动作抽屉开关按钮。
class _ActionsToggle extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;

  const _ActionsToggle({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      onTap: onTap,
      pressedFeedback: true,
      borderRadius: 16,
      padding: const EdgeInsets.all(12),
      child: Icon(
        open ? Icons.close : Icons.grid_view_outlined,
        size: 22,
        color: DSTheme.primary,
      ),
    );
  }
}

class _PortraitHint extends StatelessWidget {
  const _PortraitHint();

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      accent: DSTheme.warning,
      child: Row(
        children: [
          const Icon(Icons.screen_rotation, color: DSTheme.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              AppLocalizations.of(context).strings.portraitHint,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
