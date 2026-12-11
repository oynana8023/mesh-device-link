import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart';

import 'mesh_pages.dart';
import 'mesh_repository.dart';

/// 双端复用的主页骨架：按 **平台 × 方向 × 宽度** 选择导航形态与布局。
///
/// 规则见 docs/13-responsive-ui.md：
/// - 手机竖屏 → 底部导航栏；手机横屏 → 紧凑左侧 Rail；桌面 → 左侧 Rail。
/// - 页面网格列数、双栏与否由响应式上下文推导，不在页面内硬编码断点。
class MeshHomeScaffold extends StatefulWidget {
  final MeshRepository repository;
  final String appTitle;

  const MeshHomeScaffold({
    super.key,
    required this.repository,
    required this.appTitle,
  });

  @override
  State<MeshHomeScaffold> createState() => _MeshHomeScaffoldState();
}

class _MeshHomeScaffoldState extends State<MeshHomeScaffold> {
  int _index = 0;

  static const _destinations = [
    _NavItem(Icons.dashboard_outlined, Icons.dashboard, '概览'),
    _NavItem(Icons.devices_outlined, Icons.devices, '设备'),
    _NavItem(Icons.folder_outlined, Icons.folder, '文件'),
    _NavItem(Icons.notifications_outlined, Icons.notifications, '告警'),
    _NavItem(Icons.settings_outlined, Icons.settings, '设置'),
  ];

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final info = context.responsive(repo.platform);

    final body = Focus(
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: IndexedStack(
        index: _index,
        children: [
          OverviewPage(repository: repo),
          DevicesPage(repository: repo),
          FilesPage(repository: repo),
          AlertsPage(repository: repo),
          SettingsPage(repository: repo),
        ],
      ),
    );

    // 订阅仓库：对端上线 / 遥测 / 回执 / 告警等变更驱动骨架重建，避免界面停留在
    // 首次快照。仓库未注入监听者时，上层通知不会刷新任何视图（卡屏观感）。
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => _navigationBody(context, info, body),
    );
  }

  Widget _navigationBody(
      BuildContext context, ResponsiveInfo info, Widget body) {
    switch (info.navigation) {
      case NavigationKind.bottomBar:
        return Scaffold(
          appBar: _appBar(),
          body: DSBackgroundGradient(child: body),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (final d in _destinations)
                NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon),
                  label: d.label,
                ),
            ],
          ),
        );
      case NavigationKind.compactRail:
      case NavigationKind.desktopRail:
        final extended = info.navigation == NavigationKind.desktopRail &&
            info.band == WidthBand.wide;
        return Scaffold(
          appBar: _appBar(),
          body: DSBackgroundGradient(
            child: Row(
              children: [
                NavigationRail(
                  extended: extended,
                  minExtendedWidth: 168,
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  destinations: [
                    for (final d in _destinations)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selectedIcon),
                        label: Text(d.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          ),
        );
    }
  }

  /// 桌面端数字键 1–5 直接切换导航页；其余按键透传。
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final index = switch (event.logicalKey) {
      LogicalKeyboardKey.digit1 => 0,
      LogicalKeyboardKey.digit2 => 1,
      LogicalKeyboardKey.digit3 => 2,
      LogicalKeyboardKey.digit4 => 3,
      LogicalKeyboardKey.digit5 => 4,
      _ => -1,
    };
    if (index < 0 || index >= _destinations.length) {
      return KeyEventResult.ignored;
    }
    setState(() => _index = index);
    return KeyEventResult.handled;
  }

  AppBar _appBar() {
    return AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      title: Text(widget.appTitle),
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  const _NavItem(this.icon, this.selectedIcon, this.label);
}
