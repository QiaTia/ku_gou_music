import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

class Sidebar extends StatelessWidget {
  const Sidebar({super.key});

  static const double width = 200;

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

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.07),
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          // 品牌头部：渐变图标徽标 + 品牌名
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 16, 18),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        primary,
                        Color.lerp(primary, Colors.black, 0.22) ?? primary,
                      ],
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
                ),
                const SizedBox(width: 12),
                Text(
                  'Music',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 19,
                    letterSpacing: 0.3,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Obx(() {
              final currentRoute = routerController.currentRoute;
              return ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                children: [
                  for (final item in mainItems)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _SidebarNavTile(
                        data: item,
                        selected: item.route == currentRoute,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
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
                      ),
                    ),
                ],
              );
            }),
          ),
          // 底部快捷设置入口（预留底部播放栏高度，避免被遮挡）
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 92),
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
              ),
            ),
          ),
        ],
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

  const _SidebarNavTile({required this.data, required this.selected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;
    final fg = selected ? primary : onSurface.withValues(alpha: 0.72);

    return Material(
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
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                // 左侧激活指示条：宽度固定避免文字横向抖动
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: 3,
                  height: selected ? 16 : 0,
                  decoration: BoxDecoration(
                    color: primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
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
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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
  }
}
