import 'package:material_ui/material_ui.dart';

/// 内容自适应的等宽网格。
///
/// 与 `GridView.count` 的关键区别：**高度由内容决定**，不靠 `childAspectRatio`
/// 强行拉平。卡片里只有两行字时不会被撑成一个大空盒子，内容多时也不会溢出。
///
/// 列数策略：从 [columns] 起，按可用宽度逐列下调，直到每格不小于
/// [minItemWidth]；任何宽度下都至少保证一列。宽度未知（未完成布局）时退回
/// 纵向排列，避免首帧抛异常。
class AdaptiveGrid extends StatelessWidget {
  /// 期望列数（宽屏下的上限）。
  final int columns;

  /// 格间距（横纵相同）。
  final double spacing;

  /// 单格最小可读宽度，低于它就少放一列而不是把卡片挤扁。
  final double minItemWidth;

  final List<Widget> children;

  const AdaptiveGrid({
    super.key,
    required this.columns,
    required this.children,
    this.spacing = 12,
    this.minItemWidth = 148,
  });

  /// 某宽度下实际能放几列。纯函数，便于单测。
  static int columnsFor(
    double availableWidth, {
    required int columns,
    double spacing = 12,
    double minItemWidth = 148,
  }) {
    if (!availableWidth.isFinite || availableWidth <= 0) return 1;
    var cols = columns < 1 ? 1 : columns;
    while (cols > 1) {
      final item = (availableWidth - spacing * (cols - 1)) / cols;
      if (item >= minItemWidth) break;
      cols--;
    }
    return cols;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (!width.isFinite || width <= 0) {
          // 宽度未知：竖排、按内容自身宽度，不猜尺寸（也避免无界宽下 stretch 报错）。
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: spacing),
                children[i],
              ],
            ],
          );
        }
        final cols = columnsFor(
          width,
          columns: columns,
          spacing: spacing,
          minItemWidth: minItemWidth,
        );
        final itemWidth =
            cols == 1 ? width : (width - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}
