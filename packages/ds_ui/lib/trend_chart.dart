import 'package:material_ui/material_ui.dart';

import 'l10n/ui_localizations.dart';
import 'app_theme.dart';

/// 迷你趋势折线：把短时历史样本绘成柔和折线 + 底部淡渐变填充。
///
/// 样本不足两个点时显示空白占位，不凭空连线。
class TrendChart extends StatelessWidget {
  final List<double> values;
  final Color? color;
  final double height;

  /// 纵轴范围；不传则按样本自适应。
  final double? minValue;
  final double? maxValue;

  const TrendChart({
    super.key,
    required this.values,
    this.color,
    this.height = 64,
    this.minValue,
    this.maxValue,
  });

  @override
  Widget build(BuildContext context) {
    final strings = UiLocalizations.maybeOf(context)?.strings ??
        const UiStringsDictionary(UiLocale.zh);
    final lineColor = color ?? DSTheme.primary;
    if (values.length < 2) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(strings.insufficientData,
              style: Theme.of(context).textTheme.labelSmall),
        ),
      );
    }

    double lo = minValue ?? values.reduce((a, b) => a < b ? a : b);
    double hi = maxValue ?? values.reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1e-6) {
      hi = lo + 1;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _TrendPainter(
          values: values,
          lineColor: lineColor,
          lo: lo,
          hi: hi,
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  final double lo;
  final double hi;

  _TrendPainter({
    required this.values,
    required this.lineColor,
    required this.lo,
    required this.hi,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final count = values.length;
    double xAt(int i) => size.width * i / (count - 1);
    double yAt(double v) {
      final ratio = (v - lo) / (hi - lo);
      return size.height * (1 - ratio.clamp(0.0, 1.0));
    }

    final line = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final path = Path()..moveTo(xAt(0), yAt(values.first));
    for (var i = 1; i < count; i++) {
      path.lineTo(xAt(i), yAt(values[i]));
    }

    // 底部淡渐变填充。
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.22),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fill, fillPaint);
    canvas.drawPath(path, line);

    // 末端圆点。
    final last = Offset(xAt(count - 1), yAt(values.last));
    canvas.drawCircle(last, 3, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.lo != lo ||
      oldDelegate.hi != hi;
}
