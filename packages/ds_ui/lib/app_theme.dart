import 'package:material_ui/material_ui.dart';

/// DeviceMesh 统一主题：小清新、苹果风、液态玻璃 / 毛玻璃质感。
///
/// 定位：自然清新配色，柔和分层阴影与 3D 光晕；不做黑客风、高饱和酷炫风。
class DSTheme {
  /// 品牌种子色（柔和天蓝）。
  static const Color seedColor = Color(0xFF5B8DEF);

  /// 背景渐变起止色（淡天蓝 → 薄荷白）。
  static const Color backgroundTop = Color(0xFFEAF3FB);
  static const Color backgroundBottom = Color(0xFFEAF7F1);

  /// 玻璃面板：半透明白，叠在背景渐变上形成毛玻璃。
  static const Color glass = Color(0xB7FFFFFF);
  static const Color glassStrong = Color(0xD9FFFFFF);
  static const Color glassBorder = Color(0x8CFFFFFF);

  static const Color textPrimary = Color(0xFF1F2A37);
  static const Color textSecondary = Color(0xFF6B7A8D);

  /// 点缀色（清新自然，低饱和）。
  static const Color primary = Color(0xFF5B8DEF);
  static const Color mint = Color(0xFF3FBF9B);
  static const Color peach = Color(0xFFF5A97F);
  static const Color lavender = Color(0xFF9B8EF0);
  static const Color success = Color(0xFF3FBF9B);
  static const Color warning = Color(0xFFEBB35A);
  static const Color danger = Color(0xFFE87B7B);

  // ---------------------------------------------------------------------------
  // 暗色主题配色（深靛蓝灰底 + 半透明深色玻璃）
  // ---------------------------------------------------------------------------

  /// 暗色背景渐变起止色（深靛蓝灰）。
  static const Color backgroundDarkTop = Color(0xFF161B26);
  static const Color backgroundDarkBottom = Color(0xFF12161F);

  /// 暗色玻璃面板：半透明深色叠在背景上。
  static const Color glassDark = Color(0xB81F2735);
  static const Color glassStrongDark = Color(0xD92A3345);
  static const Color glassBorderDark = Color(0x8C3A4659);

  static const Color textPrimaryDark = Color(0xFFE8EEF6);
  static const Color textSecondaryDark = Color(0xFF9AA7B8);

  /// 分层柔和阴影（暗影）。
  static List<BoxShadow> get softShadow => const [
        BoxShadow(
          color: Color(0x1A2C4A66),
          blurRadius: 24,
          offset: Offset(0, 10),
          spreadRadius: -8,
        ),
        BoxShadow(
          color: Color(0x142C4A66),
          blurRadius: 10,
          offset: Offset(0, 4),
          spreadRadius: -4,
        ),
      ];

  const DSTheme._();

  /// 按当前明暗主题返回常规玻璃色。
  static Color glassOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? glassDark : glass;

  /// 按当前明暗主题返回强玻璃色。
  static Color glassStrongOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? glassStrongDark
          : glassStrong;

  /// 按当前明暗主题返回玻璃描边色。
  static Color glassBorderOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? glassBorderDark
          : glassBorder;

  /// 浅色清新主题。
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: backgroundTop,
      cardColor: glass,
      dividerColor: const Color(0x141F2A37),
      splashFactory: InkSparkle.splashFactory,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: TextStyle(color: textPrimary, fontWeight: FontWeight.w500),
        bodyMedium: TextStyle(color: textSecondary),
        labelSmall: TextStyle(color: textSecondary),
      ),
      cardTheme: CardThemeData(
        color: glass,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: glassBorder, width: 1),
        ),
      ),
      iconTheme: const IconThemeData(color: textSecondary),
    );
  }

  /// 暗色主题：深底 + 深色半透明玻璃，文字与图标提亮。
  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: backgroundDarkTop,
      cardColor: glassDark,
      dividerColor: const Color(0x33FFFFFF),
      splashFactory: InkSparkle.splashFactory,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: textPrimaryDark,
          fontWeight: FontWeight.w600,
        ),
        titleMedium:
            TextStyle(color: textPrimaryDark, fontWeight: FontWeight.w500),
        bodyMedium: TextStyle(color: textSecondaryDark),
        labelSmall: TextStyle(color: textSecondaryDark),
      ),
      cardTheme: CardThemeData(
        color: glassDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: glassBorderDark, width: 1),
        ),
      ),
      iconTheme: const IconThemeData(color: textSecondaryDark),
    );
  }
}

/// 看板背景渐变（淡天蓝 → 薄荷白）。
class DSBackgroundGradient extends StatelessWidget {
  final Widget child;

  const DSBackgroundGradient({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = dark ? DSTheme.backgroundDarkTop : DSTheme.backgroundTop;
    final bottom =
        dark ? DSTheme.backgroundDarkBottom : DSTheme.backgroundBottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
      ),
      child: child,
    );
  }
}
