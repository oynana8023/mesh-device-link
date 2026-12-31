import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

/// 把预览区里的本地坐标换算成 0–1 的归一化点。
///
/// 远端不知道手机屏幕多大，只知道「点在画面的百分之几」，所以整条触控链路
/// 都只传归一化值，由被控端按自己的虚拟屏尺寸换算成像素。尺寸非法（宽或高
/// 为 0）时返回左上角，避免除零产生 NaN。
Offset unitPointIn(Offset local, Size size) {
  if (size.width <= 0 || size.height <= 0) return Offset.zero;
  return Offset(
    (local.dx / size.width).clamp(0.0, 1.0),
    (local.dy / size.height).clamp(0.0, 1.0),
  );
}

/// 滚轮位移换算成「格」：一次鼠标滚轮一格约 100 逻辑像素，手机端按 100 归一并
/// 限幅，避免一次惯性滚动在远端翻十几屏。
double scrollUnitsOf(double deltaDy) =>
    (-deltaDy / 100).clamp(-3.0, 3.0).toDouble();

/// 投屏 / 摄像头预览的触控层：把点按、拖拽、滚轮翻译成归一化坐标回调。
///
/// 只负责手势 → 坐标，不发命令也不判断权限——这层同时给桌面端和手机端复用，
/// 能不能真的控制对端由调用方按能力目录决定。
class PreviewTouchLayer extends StatefulWidget {
  /// 指针移动（拖拽中的每个点）。
  final ValueChanged<Offset>? onMove;

  /// 单击（左键）。
  final ValueChanged<Offset>? onTap;

  /// 双击（左键双击 / 打开）。
  final ValueChanged<Offset>? onDoubleTap;

  /// 拖拽分段：'start' / 'move' / 'end'，都带绝对归一化坐标。
  final void Function(String phase, Offset unit)? onDrag;

  /// 滚轮，单位「格」，正数向下。
  final ValueChanged<double>? onScroll;

  final Widget child;

  const PreviewTouchLayer({
    super.key,
    required this.child,
    this.onMove,
    this.onTap,
    this.onDoubleTap,
    this.onDrag,
    this.onScroll,
  });

  /// 是否真的能交互：全部回调都为空时直接不包手势层，
  /// 免得把看画面的场景变成吞手势的黑洞。
  bool get interactive =>
      onTap != null ||
      onDoubleTap != null ||
      onDrag != null ||
      onScroll != null;

  @override
  State<PreviewTouchLayer> createState() => _PreviewTouchLayerState();
}

class _PreviewTouchLayerState extends State<PreviewTouchLayer> {
  /// 拖拽最后落点：抬起时没有坐标增量，只能沿用最后一次 move 的位置。
  Offset _lastUnit = Offset.zero;

  @override
  Widget build(BuildContext context) {
    if (!widget.interactive) return widget.child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          onPointerSignal: (event) {
            final scroll = widget.onScroll;
            if (scroll == null || event is! PointerScrollEvent) return;
            final units = scrollUnitsOf(event.scrollDelta.dy);
            if (units == 0) return;
            scroll(units);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: widget.onTap == null
                ? null
                : (details) =>
                    widget.onTap!(unitPointIn(details.localPosition, size)),
            onDoubleTapDown: widget.onDoubleTap == null
                ? null
                : (details) =>
                    _lastUnit = unitPointIn(details.localPosition, size),
            onDoubleTap: widget.onDoubleTap == null
                ? null
                : () => widget.onDoubleTap!(_lastUnit),
            onPanStart: (details) {
              _lastUnit = unitPointIn(details.localPosition, size);
              widget.onDrag?.call('start', _lastUnit);
            },
            onPanUpdate: (details) {
              _lastUnit = unitPointIn(details.localPosition, size);
              widget.onDrag?.call('move', _lastUnit);
              widget.onMove?.call(_lastUnit);
            },
            onPanEnd: (_) => widget.onDrag?.call('end', _lastUnit),
            onPanCancel: () => widget.onDrag?.call('end', _lastUnit),
            child: widget.child,
          ),
        );
      },
    );
  }
}

/// 归一化点 → 远端像素点（供文案 / 调试展示，如「x 812, y 433」）。
({int x, int y}) pixelPointIn(Offset unit, Size remoteSize) => (
      x: math.max(0, (unit.dx * math.max(0, remoteSize.width - 1)).round()),
      y: math.max(0, (unit.dy * math.max(0, remoteSize.height - 1)).round()),
    );
