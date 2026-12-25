import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

class Sidebar extends StatelessWidget {
  final bool collapsed;
  final VoidCallback? onToggleCollapse;

  const Sidebar({super.key, this.collapsed = false, this.onToggleCollapse});

  static const double width = 200;
  static const double collapsedWidth = 68;

  /// 窗口宽度小于该值时自动收起为图标栏。
  static const double autoCollapseBreakpoint = 1080;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final routerController = Get.find<LocalRouterController>();

    final bgColor = Color.alphaBlend(
      primary.withValues(alpha: isDark ? 0.05 : 0.03),
      theme.colorScheme.surface,
    );

    final mainItems = <_SidebarEntryData>[
      _SidebarEntryData(
        label: '首页',
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        route: '/home',
        onTap: () => routerController.navigateTo('/home'),
      ),
      _SidebarEntryData(
        label: '发现',
        icon: Icons.explore_outlined,
        activeIcon: Icons.explore_rounded,
        route: '/discover',
        onTap: () => routerController.navigateTo('/discover'),
      ),
      _SidebarEntryData(
        label: '最近播放',
        icon: Icons.history_outlined,
        activeIcon: Icons.history_rounded,
        route: '/recently',
        onTap: () => routerController.navigateTo('/recently'),
      ),
    ];

    final libraryItems = <_SidebarEntryData>[
      _SidebarEntryData(
        label: '我的',
        icon: Icons.library_music_outlined,
        activeIcon: Icons.library_music_rounded,
        route: '/my',
        onTap: () {
          if (userInstance.token.isEmpty) {
            Get.toNamed('/login');
          } else {
            routerController.navigateTo('/my');
          }
        },
      ),
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      width: collapsed ? collapsedWidth : width,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.07),
            width: 1,
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 按当前动画帧的实际宽度切换内部布局，避免宽度过渡期间 Row 溢出。
          final compact = constraints.maxWidth < 150;
          return Column(
            children: [
              if (compact)
                Padding(
                  padding: const EdgeInsets.only(top: 20, bottom: 12),
                  child: Column(
                    children: [
                      const _BrandBadge(),
                      if (onToggleCollapse != null) ...[
                        const SizedBox(height: 8),
                        IconButton(
                          key: const ValueKey('sidebarCollapseToggle'),
                          tooltip: '展开侧栏'.tr,
                          onPressed: onToggleCollapse,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.menu_rounded, size: 20),
                        ),
                      ],
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 8, 16),
                  child: Row(
                    children: [
                      const _BrandBadge(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Music',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            letterSpacing: 0.3,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                      if (onToggleCollapse != null)
                        IconButton(
                          key: const ValueKey('sidebarCollapseToggle'),
                          tooltip: '收起侧栏'.tr,
                          onPressed: onToggleCollapse,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.menu_open_rounded, size: 20),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: Obx(() {
                  final currentRoute = routerController.currentRoute;
                  return ListView(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 10 : 12,
                      vertical: 4,
                    ),
                    children: [
                      for (final item in mainItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: _SidebarNavTile(
                            data: item,
                            selected: item.route == currentRoute,
                            compact: compact,
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: compact ? 8 : 10,
                        ),
                        child: Divider(
                          height: 1,
                          thickness: 0.8,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.07,
                          ),
                        ),
                      ),
                      for (final item in libraryItems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: _SidebarNavTile(
                            data: item,
                            selected: item.route == currentRoute,
                            compact: compact,
                          ),
                        ),
                    ],
                  );
                }),
              ),
              // 底部快捷设置入口（预留底部播放栏高度，避免被遮挡）
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact ? 10 : 12,
                  0,
                  compact ? 10 : 12,
                  92,
                ),
                child: Obx(
                  () => _SidebarNavTile(
                    data: _SidebarEntryData(
                      label: '设置',
                      icon: Icons.settings_outlined,
                      activeIcon: Icons.settings_rounded,
                      route: '/settings',
                      onTap: () => routerController.navigateTo('/settings'),
                    ),
                    selected: routerController.currentRoute == '/settings',
                    compact: compact,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BrandBadge extends StatelessWidget {
  const _BrandBadge();

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, Color.lerp(primary, Colors.black, 0.22) ?? primary],
        ),
        borderRadius: BorderRadius.circular(11),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: const Icon(
        Icons.music_note_rounded,
        size: 21,
        color: Colors.white,
      ),
    );
  }
}

class _SidebarEntryData {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String route;
  final VoidCallback onTap;

  _SidebarEntryData({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.route,
    required this.onTap,
  });
}

class _SidebarNavTile extends StatelessWidget {
  final _SidebarEntryData data;
  final bool selected;
  final bool compact;

  const _SidebarNavTile({
    required this.data,
    required this.selected,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;
    final fg = selected ? primary : onSurface.withValues(alpha: 0.72);

    final tile = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: data.onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: onSurface.withValues(alpha: 0.05),
        splashColor: primary.withValues(alpha: 0.08),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: selected
                ? primary.withValues(alpha: isDark ? 0.18 : 0.11)
                : Colors.transparent,
          ),
          child: Container(
            height: 44,
            padding: compact
                ? EdgeInsets.zero
                : const EdgeInsets.symmetric(horizontal: 12),
            child: compact
                ? Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: _ActiveIndicator(selected: selected),
                        ),
                      ),
                      Center(
                        child: Icon(
                          selected ? data.activeIcon : data.icon,
                          size: 21,
                          color: fg,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      _ActiveIndicator(selected: selected),
                      const SizedBox(width: 10),
                      Icon(
                        selected ? data.activeIcon : data.icon,
                        size: 20,
                        color: fg,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          data.label.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: fg,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );

    return compact ? Tooltip(message: data.label.tr, child: tile) : tile;
  }
}

class _ActiveIndicator extends StatelessWidget {
  final bool selected;

  const _ActiveIndicator({required this.selected});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: 3,
      height: selected ? 16 : 0,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
