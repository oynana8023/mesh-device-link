import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ds_ui/ds_ui.dart' hide AppStrings;

import 'l10n/app_localizations.dart';
import 'mesh_repository.dart';
import 'pages/files_page.dart';
import 'pages/alerts_page.dart';
import 'pages/devices_page.dart';
import 'pages/overview_page.dart';
import 'pages/settings_page.dart';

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

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final strings = AppLocalizations.of(context).strings;
    final info = context.responsive(repo.platform);

    final destinations = [
      _NavItem(Icons.dashboard_outlined, Icons.dashboard, strings.navOverview),
      _NavItem(Icons.devices_outlined, Icons.devices, strings.navDevices),
      _NavItem(Icons.folder_outlined, Icons.folder, strings.navFiles),
      _NavItem(
          Icons.notifications_outlined, Icons.notifications, strings.navAlerts),
      _NavItem(Icons.settings_outlined, Icons.settings, strings.navSettings),
    ];

    // 订阅仓库：对端上线 / 遥测 / 回执 / 告警等变更驱动骨架重建，避免界面停留在
    // 首次快照。仓库未注入监听者时，上层通知不会刷新任何视图（卡屏观感）。
    // 注意：IndexedStack 与其内各页面必须在本 builder 内重建。若在 builder 外层
    // 缓存 body，notify 后 ListenableBuilder 重建子树时传入的是旧 body 实例，
    // IndexedStack 子树不重新 build，页面会停在旧快照（需切页 setState 整棵
    // build 才刷新）——这是开关 / 链路状态"切页后才更新"的根因。
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) {
        final pendingCount = repo.pendingPairings.length;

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

        // 有待确认配对邀请时，在非设备页顶部给出提示条并可跳转；设备页导航项带角标，
        // 避免对端发来邀请却停留在概览页"没动静"。
        final hostedBody = Column(
          children: [
            if (pendingCount > 0 && _index != 1)
              _PendingPairingBanner(
                count: pendingCount,
                onTap: () => setState(() => _index = 1),
              ),
            Expanded(child: body),
          ],
        );

        return _navigationBody(context, info, hostedBody, destinations);
      },
    );
  }

  Widget _navigationBody(BuildContext context, ResponsiveInfo info, Widget body,
      List<_NavItem> destinations) {
    switch (info.navigation) {
      case NavigationKind.bottomBar:
        return Scaffold(
          appBar: _appBar(),
          body: DSBackgroundGradient(child: body),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (var i = 0; i < destinations.length; i++)
                NavigationDestination(
                  icon: _navIcon(i, destinations[i]),
                  selectedIcon: _navIcon(i, destinations[i], selected: true),
                  label: destinations[i].label,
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
                    for (var i = 0; i < destinations.length; i++)
                      NavigationRailDestination(
                        icon: _navIcon(i, destinations[i]),
                        selectedIcon:
                            _navIcon(i, destinations[i], selected: true),
                        label: Text(destinations[i].label),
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

  /// 导航项图标：设备页（index 1）有待确认邀请时叠加数量角标。
  Widget _navIcon(int index, _NavItem d, {bool selected = false}) {
    final badge = index == 1 ? widget.repository.pendingPairings.length : 0;
    final icon = Icon(selected ? d.selectedIcon : d.icon);
    if (badge <= 0) return icon;
    return Badge(label: Text('$badge'), child: icon);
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
    // 导航固定五项（与 build 内 destinations 一一对应）。
    if (index < 0 || index >= 5) {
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

/// 待确认配对邀请提示条：非设备页顶部展示，点击跳转设备页处理。
class _PendingPairingBanner extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _PendingPairingBanner({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppLocalizations.of(context).strings;
    return Material(
      color: DSTheme.warning.withValues(alpha: 0.12),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.person_add, size: 20, color: DSTheme.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  strings.pendingPairingBanner(count),
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: DSTheme.warning),
                ),
              ),
              const Icon(Icons.chevron_right, size: 20, color: DSTheme.warning),
            ],
          ),
        ),
      ),
    );
  }
}
