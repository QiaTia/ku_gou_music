import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/discover_new_album_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/discover_new_song_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/discover_playlist_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';

/// 发现页：统一头部 + 四个保活内容板块（发现歌单 / 音乐榜单 / 新碟上架 / 新歌速递）
class RankingPage extends StatefulWidget {
  const RankingPage({super.key});

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  late final DiscoverController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DiscoverController>()
        ? Get.find<DiscoverController>()
        : Get.put(DiscoverController(), permanent: true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _DiscoverHeader(),
            Expanded(
              child: Padding(
                padding: DiscoverLayout.contentPadding(context),
                child: Stack(
                  children: [
                    const _DiscoverTabViews(),
                    Positioned(
                      right: 4,
                      bottom: DiscoverLayout.bottomInset(context) - 12,
                      child: const _BackToTopButton(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoverHeader extends StatelessWidget {
  const _DiscoverHeader();

  static String _subtitleFor(DiscoverTab tab) {
    switch (tab) {
      case DiscoverTab.playlist:
        return '按风格与场景，淘到对味的歌单'.tr;
      case DiscoverTab.ranking:
        return '跟随热榜，听见当下的流行风向'.tr;
      case DiscoverTab.newAlbum:
        return '新鲜发行的专辑，从第一首听完整张'.tr;
      case DiscoverTab.newSong:
        return '刚刚上线的单曲，抢先听新歌'.tr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = Get.find<DiscoverController>();
    final isCompact = DiscoverLayout.isCompact(context);
    final onSurface = theme.colorScheme.onSurface;
    final sidePadding = isCompact ? 14.0 : 24.0;

    return Obx(() {
      // 必须在 Obx 同步作用域内读取，LayoutBuilder 回调属于布局阶段
      final activeTab = controller.activeTab.value;
      // 跟随当前板块列表滚动偏移 1:1 收起标题区，四个 Tab 缩小吸顶
      final scrollOffset = controller.scrollOffset.value;
      final collapseDistance = isCompact ? 72.0 : 90.0;
      final p = (scrollOffset / collapseDistance).clamp(0.0, 1.0);

      final topBlockHeight = 56.0;
      final gap = isCompact ? 8.0 : 10.0;
      final tabHeight = 46.0 - 8.0 * p;
      final topPad = (isCompact ? 12.0 : 16.0) - 9.0 * p;
      final bottomPad = (isCompact ? 10.0 : 12.0) - 6.0 * p;
      final headerHeight =
          topPad +
          topBlockHeight * (1 - p) +
          gap * (1 - p) +
          tabHeight +
          bottomPad +
          1.0; // 底部 1px 边框占位

      return LayoutBuilder(
        builder: (context, outerConstraints) {
          final maxInnerWidth = outerConstraints.maxWidth - sidePadding * 2;
          final showPinnedExtras = maxInnerWidth >= 820;
          final showInlineSearch = maxInnerWidth >= 760;
          final rowWidth = math.min(
            isCompact ? maxInnerWidth : 680.0,
            maxInnerWidth,
          );

          final topRow = SizedBox(
            height: topBlockHeight,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '发现'.tr,
                        style: TextStyle(
                          height: 1.2,
                          fontSize: isCompact ? 23 : 25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: onSurface.withValues(alpha: 0.92),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _subtitleFor(activeTab),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          color: onSurface.withValues(alpha: 0.52),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (showInlineSearch) ...[
                  TitleSearchField(
                    hintText: '搜索歌曲'.tr,
                    width: maxInnerWidth < 980 ? 180 : 230,
                  ),
                  const SizedBox(width: 4),
                ] else
                  _HeaderActionButton(
                    icon: Icons.search_rounded,
                    tooltip: '搜索歌曲'.tr,
                    onTap: () => Get.toNamed('/search'),
                  ),
                _HeaderActionButton(
                  key: const ValueKey('discoverRefreshButton'),
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新'.tr,
                  onTap: controller.refreshCurrentTab,
                ),
                _HeaderActionButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置'.tr,
                  onTap: () => Get.toNamed('/settings'),
                ),
              ],
            ),
          );

          return Container(
            key: const ValueKey('discoverStickyHeader'),
            height: headerHeight,
            clipBehavior: Clip.hardEdge,
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              border: Border(
                bottom: BorderSide(
                  color: onSurface.withValues(alpha: 0.06),
                  width: 1,
                ),
              ),
            ),
            padding: EdgeInsets.fromLTRB(
              sidePadding,
              topPad,
              sidePadding,
              bottomPad,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                width: math.max(0.0, rowWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: topBlockHeight * (1 - p),
                      child: ClipRect(
                        child: OverflowBox(
                          minWidth: rowWidth,
                          maxWidth: rowWidth,
                          minHeight: topBlockHeight,
                          maxHeight: topBlockHeight,
                          alignment: Alignment.topCenter,
                          child: Opacity(
                            opacity: ((1 - p) * 1.6).clamp(0.0, 1.0),
                            child: topRow,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: gap * (1 - p)),
                    SizedBox(
                      height: tabHeight,
                      child: Row(
                        children: [
                          if (showPinnedExtras)
                            SizedBox(
                              width: 52 * p,
                              child: ClipRect(
                                child: OverflowBox(
                                  minWidth: 48,
                                  maxWidth: 48,
                                  minHeight: 32,
                                  maxHeight: 32,
                                  alignment: Alignment.centerLeft,
                                  child: Opacity(
                                    opacity: p,
                                    child: Icon(
                                      Icons.explore_rounded,
                                      size: 22,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: _DiscoverTabBar(
                              height: tabHeight,
                              activeTab: activeTab,
                              onSelect: controller.switchTab,
                              compact: isCompact,
                            ),
                          ),
                          if (showPinnedExtras)
                            SizedBox(
                              width: 104 * p,
                              child: ClipRect(
                                child: OverflowBox(
                                  minWidth: 104,
                                  maxWidth: 104,
                                  minHeight: 32,
                                  maxHeight: 32,
                                  alignment: Alignment.centerRight,
                                  child: Opacity(
                                    opacity: p,
                                    child: IgnorePointer(
                                      ignoring: p < 0.8,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _CompactHeaderIcon(
                                            icon: Icons.search_rounded,
                                            tooltip: '搜索歌曲'.tr,
                                            onTap: () => Get.toNamed('/search'),
                                          ),
                                          const SizedBox(width: 2),
                                          _CompactHeaderIcon(
                                            icon: Icons.refresh_rounded,
                                            tooltip: '刷新'.tr,
                                            onTap: controller.refreshCurrentTab,
                                          ),
                                          const SizedBox(width: 2),
                                          _CompactHeaderIcon(
                                            icon: Icons.settings_outlined,
                                            tooltip: '设置'.tr,
                                            onTap: () =>
                                                Get.toNamed('/settings'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

class _HeaderActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          minimumSize: const Size(38, 38),
          maximumSize: const Size(38, 38),
          backgroundColor: theme.colorScheme.onSurface.withValues(
            alpha: isDark ? 0.06 : 0.04,
          ),
        ),
        icon: Icon(
          icon,
          size: 19,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
        ),
      ),
    );
  }
}

class _CompactHeaderIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CompactHeaderIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(32, 32),
        maximumSize: const Size(32, 32),
        padding: EdgeInsets.zero,
      ),
      icon: Icon(icon, size: 18),
    );
  }
}

class _DiscoverTabBar extends StatelessWidget {
  final DiscoverTab activeTab;
  final ValueChanged<DiscoverTab> onSelect;
  final bool compact;
  final double height;

  const _DiscoverTabBar({
    required this.activeTab,
    required this.onSelect,
    required this.compact,
    this.height = 46,
  });

  static List<(DiscoverTab, String, IconData)> get _tabs => [
    (DiscoverTab.playlist, '发现歌单'.tr, Icons.queue_music_rounded),
    (DiscoverTab.ranking, '音乐榜单'.tr, Icons.leaderboard_rounded),
    (DiscoverTab.newAlbum, '新碟上架'.tr, Icons.album_rounded),
    (DiscoverTab.newSong, '新歌速递'.tr, Icons.fiber_new_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final activeIndex = _tabs.indexWhere((t) => t.$1 == activeTab).clamp(0, 3);

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(
          alpha: isDark ? 0.06 : 0.045,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.05),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = constraints.maxWidth / _tabs.length;
          // 使用扣除内边距/边框后的实际内层高度，保证圆角不被溢出裁切
          final itemHeight = constraints.maxHeight;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: activeIndex * itemWidth,
                top: 0,
                child: SizedBox(
                  width: itemWidth,
                  height: itemHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF2B2E36)
                            : theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.22 : 0.06,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (index, item) in _tabs.indexed)
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: ValueKey<String>('discoverTab_${item.$1.name}'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onSelect(item.$1),
                          child: SizedBox(
                            height: itemHeight,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!compact) ...[
                                  Icon(
                                    item.$3,
                                    size: 15,
                                    color: index == activeIndex
                                        ? primary
                                        : theme.colorScheme.onSurface
                                              .withValues(alpha: 0.52),
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                Flexible(
                                  child: Text(
                                    item.$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: compact ? 12.5 : 13,
                                      fontWeight: index == activeIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: index == activeIndex
                                          ? primary
                                          : theme.colorScheme.onSurface
                                                .withValues(alpha: 0.62),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 懒加载保活四个板块：切走再切回不会销毁页面、重置筛选或重新发起全量加载
class _DiscoverTabViews extends StatefulWidget {
  const _DiscoverTabViews();

  @override
  State<_DiscoverTabViews> createState() => _DiscoverTabViewsState();
}

class _DiscoverTabViewsState extends State<_DiscoverTabViews> {
  static const _order = [
    DiscoverTab.playlist,
    DiscoverTab.ranking,
    DiscoverTab.newAlbum,
    DiscoverTab.newSong,
  ];

  final Set<DiscoverTab> _visited = <DiscoverTab>{};
  final Map<DiscoverTab, Widget> _pages = const {
    DiscoverTab.playlist: DiscoverPlaylistContent(),
    DiscoverTab.ranking: RankingContent(),
    DiscoverTab.newAlbum: DiscoverNewAlbumContent(),
    DiscoverTab.newSong: DiscoverNewSongContent(),
  };

  @override
  void initState() {
    super.initState();
    _visited.add(Get.find<DiscoverController>().activeTab.value);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final activeTab = Get.find<DiscoverController>().activeTab.value;
      _visited.add(activeTab);
      return IndexedStack(
        index: _order.indexOf(activeTab),
        children: [
          for (final tab in _order)
            if (_visited.contains(tab))
              TickerMode(enabled: tab == activeTab, child: _pages[tab]!)
            else
              const SizedBox.shrink(),
        ],
      );
    });
  }
}

class _BackToTopButton extends StatelessWidget {
  const _BackToTopButton();

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<DiscoverController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final visible = controller.scrollOffset.value > 400;
      return AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(
          ignoring: !visible,
          child: Material(
            color: isDark ? const Color(0xFF2B2E36) : Colors.white,
            shape: const CircleBorder(),
            elevation: 3,
            shadowColor: Colors.black.withValues(alpha: 0.18),
            child: Tooltip(
              message: '回到顶部'.tr,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: controller.backToTop,
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
