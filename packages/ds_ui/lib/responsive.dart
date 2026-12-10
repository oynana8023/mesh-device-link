import 'package:material_ui/material_ui.dart';

/// 应用平台种类：桌面与手机是两套骨架。
enum AppPlatformKind { desktop, mobile }

/// 宽度档位（逻辑像素，覆盖窗口随时收缩）。
enum WidthBand {
  /// `< 600`：手机竖屏
  compact,

  /// `600 – 839`：手机横屏 / 小平板
  medium,

  /// `840 – 1199`：平板 / 桌面窄窗
  expanded,

  /// `≥ 1200`：桌面宽窗
  wide,
}

/// 全局导航形态。
enum NavigationKind {
  /// 底部导航栏（手机竖屏）
  bottomBar,

  /// 紧凑左侧图标 Rail（手机横屏）
  compactRail,

  /// 桌面左侧 Rail（窄窗可折叠 / 宽窗展开）
  desktopRail,
}

/// 由平台、方向、宽度推导出的响应式布局参数。
///
/// 推导规则见 docs/13-responsive-ui.md 布局矩阵；页面只读取建议值，
/// 不在各组件内散落硬编码断点。
class ResponsiveInfo {
  final AppPlatformKind platform;
  final Orientation orientation;
  final WidthBand band;
  final double width;
  final double height;

  const ResponsiveInfo({
    required this.platform,
    required this.orientation,
    required this.band,
    required this.width,
    required this.height,
  });

  bool get isDesktop => platform == AppPlatformKind.desktop;
  bool get isMobile => platform == AppPlatformKind.mobile;
  bool get isLandscape => orientation == Orientation.landscape;
  bool get isPortrait => orientation == Orientation.portrait;

  /// 看板指标网格建议列数。
  int get metricColumns {
    if (band == WidthBand.wide) return 4;
    if (band == WidthBand.expanded) return 3;
    if (band == WidthBand.medium) return isLandscape ? 3 : 2;
    return 2;
  }

  /// 内容区是否双栏。
  bool get twoColumnContent => isLandscape && band != WidthBand.compact;

  /// 导航形态。
  NavigationKind get navigation {
    if (isDesktop) return NavigationKind.desktopRail;
    // 手机：竖屏底部栏；横屏紧凑 Rail；宽度过小回退底部栏。
    if (isLandscape && band != WidthBand.compact) {
      return NavigationKind.compactRail;
    }
    return NavigationKind.bottomBar;
  }

  /// 横屏可用高度是否偏紧，需要收紧行高与内边距。
  bool get tightHeight => isLandscape && height < 420;

  /// 卡片内边距随档位收缩。
  double get cardPadding => tightHeight ? 12 : 16;
}

/// 从上下文推导响应式信息的扩展。
extension ResponsiveContextX on BuildContext {
  /// 读取 `MediaQuery` 并结合注入的平台种类推导 [ResponsiveInfo]。
  ResponsiveInfo responsive(AppPlatformKind platform) {
    final query = MediaQuery.of(this);
    final width = query.size.width;
    final height = query.size.height;
    final band = width < 600
        ? WidthBand.compact
        : width < 840
            ? WidthBand.medium
            : width < 1200
                ? WidthBand.expanded
                : WidthBand.wide;
    return ResponsiveInfo(
      platform: platform,
      orientation: query.orientation,
      band: band,
      width: width,
      height: height,
    );
  }
}
