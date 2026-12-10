import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';

/// 苹果风滑动开关：轨道随状态变色，Thumb 滑动并带按压回弹。
///
/// [onChanged] 为 null 时进入禁用态：轨道灰化、不响应点击与键盘激活。
class DSToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color activeColor;
  final String? label;

  const DSToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor = DSTheme.mint,
    this.label,
  });

  @override
  State<DSToggle> createState() => _DSToggleState();
}

class _DSToggleState extends State<DSToggle> {
  bool _pressed = false;
  bool _focused = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onChanged == null;
    final trackColor = disabled
        ? DSTheme.textSecondary.withValues(alpha: 0.15)
        : widget.value
            ? widget.activeColor
            : DSTheme.textSecondary.withValues(alpha: 0.25);
    final track = FocusableActionDetector(
      focusNode: _focusNode,
      enabled: !disabled,
      actions: <Type, Action<Intent>>{
        ActivateAction: CallbackAction<Intent>(
          onInvoke: (_) {
            if (!disabled) widget.onChanged!(!widget.value);
            return null;
          },
        ),
      },
      child: GestureDetector(
        onTap: disabled ? null : () => widget.onChanged!(!widget.value),
        onTapDown: disabled ? null : (_) => setState(() => _pressed = true),
        onTapUp: disabled ? null : (_) => setState(() => _pressed = false),
        onTapCancel: disabled ? null : () => setState(() => _pressed = false),
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          label: widget.label,
          checked: widget.value,
          enabled: !disabled,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 52,
            height: 30,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: trackColor,
              border: _focused
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary, width: 2)
                  : null,
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment:
                  widget.value ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: disabled ? DSTheme.glassOf(context) : Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                transform: Matrix4.diagonal3Values(
                  _pressed ? 1.12 : 1,
                  _pressed ? 1.12 : 1,
                  1,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.label == null) return track;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Expanded(
          child: Text(widget.label!,
              style: Theme.of(context).textTheme.titleMedium),
        ),
        track,
      ],
    );
  }
}
