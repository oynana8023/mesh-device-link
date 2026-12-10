import 'package:material_ui/material_ui.dart';
import 'app_theme.dart';

/// 液态玻璃 / 毛玻璃面板：半透明白底、微光描边、分层柔和阴影。
///
/// [accent] 为可选光晕色，在面板边缘透出淡淡的同色光。
class GlassPanel extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accent;
  final double borderRadius;
  final VoidCallback? onTap;
  final bool pressedFeedback;

  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accent,
    this.borderRadius = 20,
    this.onTap,
    this.pressedFeedback = true,
  });

  @override
  State<GlassPanel> createState() => _GlassPanelState();
}

class _GlassPanelState extends State<GlassPanel> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final radius = BorderRadius.circular(widget.borderRadius);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glassTop = dark ? DSTheme.glassStrongDark : DSTheme.glassStrong;
    final glassBottom = dark ? DSTheme.glassDark : DSTheme.glass;
    final glassBorder = dark ? DSTheme.glassBorderDark : DSTheme.glassBorder;

    return AnimatedScale(
      scale: widget.pressedFeedback && _pressed ? 0.985 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [glassTop, glassBottom],
          ),
          border: Border.all(color: glassBorder, width: 1),
          boxShadow: [
            ...DSTheme.softShadow,
            if (accent != null)
              BoxShadow(
                color: accent.withValues(alpha: 0.18),
                blurRadius: 22,
                offset: const Offset(0, 8),
                spreadRadius: -6,
              ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: radius,
            onTap: widget.onTap,
            onHighlightChanged: widget.pressedFeedback
                ? (v) => setState(() => _pressed = v)
                : null,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}
