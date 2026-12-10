import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';

/// 苹果风滑动开关：轨道随状态变色，Thumb 滑动并带按压回弹。
class DSToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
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

  @override
  Widget build(BuildContext context) {
    final track = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 52,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: widget.value
            ? widget.activeColor
            : DSTheme.textSecondary.withValues(alpha: 0.25),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => widget.onChanged(!widget.value),
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: Colors.white,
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
