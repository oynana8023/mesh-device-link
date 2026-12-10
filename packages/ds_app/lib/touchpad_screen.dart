import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:ds_control/ds_control.dart';
import 'package:ds_protocol/ds_protocol.dart';
import 'package:ds_ui/ds_ui.dart';

import 'mesh_repository.dart';

/// 手机横屏触摸板模式：左侧触控区，右侧媒体 / 快捷键控制列。
///
/// 手势识别后经仓库下发输入命令；指针注入、按键映射等原生细节
/// 待真机验收（docs/11、docs/12）。竖屏进入时给出横屏提示。
class TouchpadScreen extends StatefulWidget {
  final MeshRepository repository;

  const TouchpadScreen({super.key, required this.repository});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen> {
  /// 指针归一化位置（0–1），仅用于触控区内可视化。
  Offset _pointer = const Offset(0.5, 0.5);

  MeshRepository get _repo => widget.repository;
  String? get _peerId => _repo.selectedPeerId;

  /// 链路在线且对端可达时才允许触控下发；与控制列禁用态保持一致。
  bool get _canControl =>
      _repo.linkStatus == MeshLinkStatus.online &&
      _peerId != null &&
      (_repo.selectedPeer?.online ?? false);

  Future<void> _send(DeviceCommand command, Map<String, dynamic> args) async {
    final peerId = _peerId;
    if (peerId == null || !_canControl) return;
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
    final link = _repo.linkStatus;
    final canControl = link == MeshLinkStatus.online &&
        _peerId != null &&
        (peer?.online ?? false);
    final busy = _peerId != null && _repo.hasInFlight(_peerId!);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: const Text('触摸板模式'),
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
              ? Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _TouchpadArea(
                        pointer: _pointer,
                        enabled: canControl,
                        onTap: _tap,
                        onMove: _move,
                        onDrag: _drag,
                        onScroll: _scroll,
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 280,
                      child: _ControlColumn(
                        repository: _repo,
                        peerId: _peerId,
                        media: media,
                        canControl: canControl,
                        busy: busy,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: _PortraitHint(),
                    ),
                    Expanded(
                      child: _ControlColumn(
                        repository: _repo,
                        peerId: _peerId,
                        media: media,
                        canControl: canControl,
                        busy: busy,
                      ),
                    ),
                  ],
                ),
        ),
      ),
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
                    const Text(
                      '滑动控制指针 · 点按左键\n右键点按 · 滚轮滚动',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: DSTheme.textSecondary),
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

/// 右侧控制列：媒体条 + 快捷键 / 自定义动作。
///
/// 链路非在线时回调置空以禁用控件；对端有在途命令时媒体主按钮显示控制中进度。
class _ControlColumn extends StatelessWidget {
  final MeshRepository repository;
  final String? peerId;
  final MediaState? media;
  final bool canControl;
  final bool busy;

  const _ControlColumn({
    required this.repository,
    required this.peerId,
    required this.media,
    required this.canControl,
    required this.busy,
  });

  Future<void> _send(
    BuildContext context,
    DeviceCommand command,
    Map<String, dynamic> args,
  ) async {
    final pid = peerId;
    if (pid == null) return;
    final receipt = await repository.sendCommand(pid, command, args);
    if (!context.mounted) return;
    final message = receiptMessage(receipt);
    if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.only(right: 4, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MediaControlBar(
            state: media,
            busy: busy,
            onPrev: canControl
                ? () => _send(context, DeviceCommand.mediaPrevious, const {})
                : null,
            onPlayPause: canControl
                ? () => _send(context, DeviceCommand.mediaPlayPause, const {})
                : null,
            onNext: canControl
                ? () => _send(context, DeviceCommand.mediaNext, const {})
                : null,
            onMute: canControl
                ? () => _send(context, DeviceCommand.mediaMuteToggle, const {})
                : null,
          ),
          const SizedBox(height: 12),
          QuickActionPanel(
            actions: repository.quickActions,
            onShortcut: canControl
                ? (chord) => _send(context, DeviceCommand.sendShortcut,
                    {'chord': chord.toJson()})
                : null,
            onQuickAction: canControl
                ? (action) => _send(context, DeviceCommand.runQuickAction,
                    {'actionId': action.id, 'target': action.target})
                : null,
          ),
        ],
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
              '触摸板模式建议横屏使用，横屏下触控区与控制列左右铺开。',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
