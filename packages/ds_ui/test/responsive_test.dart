import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart';

void main() {
  test('手机竖屏 compact：底部导航 / 两列 / 单栏', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.mobile,
      orientation: Orientation.portrait,
      band: WidthBand.compact,
      width: 400,
      height: 800,
    );
    expect(info.navigation, NavigationKind.bottomBar);
    expect(info.metricColumns, 2);
    expect(info.twoColumnContent, false);
    expect(info.tightHeight, false);
  });

  test('手机横屏 medium：紧凑 Rail / 三列 / 双栏 / 高度偏紧', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.mobile,
      orientation: Orientation.landscape,
      band: WidthBand.medium,
      width: 700,
      height: 360,
    );
    expect(info.navigation, NavigationKind.compactRail);
    expect(info.metricColumns, 3);
    expect(info.twoColumnContent, true);
    expect(info.tightHeight, true);
  });

  test('桌面宽窗 wide：桌面 Rail / 四列 / 双栏', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.desktop,
      orientation: Orientation.landscape,
      band: WidthBand.wide,
      width: 1300,
      height: 800,
    );
    expect(info.navigation, NavigationKind.desktopRail);
    expect(info.metricColumns, 4);
    expect(info.twoColumnContent, true);
    expect(info.tightHeight, false);
  });

  test('桌面窄窗 expanded：三列双栏', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.desktop,
      orientation: Orientation.landscape,
      band: WidthBand.expanded,
      width: 1000,
      height: 700,
    );
    expect(info.navigation, NavigationKind.desktopRail);
    expect(info.metricColumns, 3);
    expect(info.twoColumnContent, true);
  });

  test('medium 竖屏：两列、底部栏、单栏', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.mobile,
      orientation: Orientation.portrait,
      band: WidthBand.medium,
      width: 700,
      height: 900,
    );
    expect(info.metricColumns, 2);
    expect(info.navigation, NavigationKind.bottomBar);
    expect(info.twoColumnContent, false);
  });

  test('compact 横屏宽度过小回退底部栏；cardPadding 随紧高度切换', () {
    final info = ResponsiveInfo(
      platform: AppPlatformKind.mobile,
      orientation: Orientation.landscape,
      band: WidthBand.compact,
      width: 400,
      height: 360,
    );
    expect(info.navigation, NavigationKind.bottomBar);
    expect(info.metricColumns, 2);
    expect(info.tightHeight, true);
    expect(info.cardPadding, 12);

    final tall = ResponsiveInfo(
      platform: AppPlatformKind.mobile,
      orientation: Orientation.landscape,
      band: WidthBand.medium,
      width: 700,
      height: 600,
    );
    expect(tall.tightHeight, false);
    expect(tall.cardPadding, 16);
  });
}
