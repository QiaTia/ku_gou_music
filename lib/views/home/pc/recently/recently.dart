import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/models/search/search_album_info.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
import 'package:ku_gou_music/views/home/pc/recently/recently.controller.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/search/search.dart'
    show showSearchAlbumDialog;

/// 最近播放页面：统一头部 + 分段胶囊 Tab + 单列表/网格 + 编辑态底部操作条
class RecentlyPage extends StatefulWidget {
  const RecentlyPage({super.key});

  @override
  State<RecentlyPage> createState() => _RecentlyPageState();
}

class _RecentlyPageState extends State<RecentlyPage> {
  late final RecentlyController _controller;
  late final bool _ownsController;
  Worker? _routeWorker;

  @override
  void initState() {
    super.initState();
    _ownsController = !Get.isRegistered<RecentlyController>();
    _controller = _ownsController
        ? Get.put(RecentlyController())
        : Get.find<RecentlyController>();
    if (!_ownsController) _controller.loadHistory();

    // 壳层切回「最近播放」Tab 时自动同步刚产生的播放记录
    if (Get.isRegistered<LocalRouterController>()) {
      final router = Get.find<LocalRouterController>();
      _routeWorker = ever<String>(router.currentRouteRx, (route) {
        if (route == '/recently') _controller.loadHistory();
      });
    }
  }

  @override
  void dispose() {
    _routeWorker?.dispose();
    if (_ownsController && Get.isRegistered<RecentlyController>()) {
      Get.delete<RecentlyController>();
    }
    super.dispose();
  }

  double _sidePadding(BuildContext context) =>
      DiscoverLayout.isCompact(context) ? 14 : 24;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _RecentlyHeader(controller: _controller),
            Expanded(
              child: Obx(() {
                final tab = _controller.currentTab.value;
                final bottomEditSpace = _controller.isEditing.value
                    ? (DiscoverLayout.isCompact(context) ? 16.0 : 8.0)
                    : 0.0;
                final side = _sidePadding(context);
                return Padding(
                  padding: EdgeInsets.fromLTRB(side, 12, side, bottomEditSpace),
                  child: switch (tab) {
                    0 => _SongHistoryView(controller: _controller),
                    1 => _PlaylistHistoryView(controller: _controller),
                    _ => _AlbumHistoryView(controller: _controller),
                  },
                );
              }),
            ),
            _BottomEditBar(controller: _controller),
          ],
        ),
      ),
    );
  }
}

class _RecentlyHeader extends StatelessWidget {
  final RecentlyController controller;

  const _RecentlyHeader({required this.controller});

  Future<void> _confirmClear(BuildContext context) async {
    if (controller.countForTab(controller.currentTab.value) == 0) return;
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text('清空记录'.tr),
        content: Text('确定要清空当前列表的全部播放记录吗？此操作不可恢复。'.tr),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('取消'.tr),
          ),
          TextButton(
            onPressed: () => Get.back(result: true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text('清空'.tr),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.clearCurrentTab();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = DiscoverLayout.isCompact(context);
    final sidePadding = isCompact ? 14.0 : 24.0;
    final onSurface = theme.colorScheme.onSurface;

    return Obx(() {
      // 同步读取响应式变量，保证外层 Obx 完成订阅
      final activeTab = controller.currentTab.value;
      final editing = controller.isEditing.value;
      controller.selectedIds.length;
      final count = controller.countForTab(activeTab);

      final tabs = <(String, IconData)>[
        ('歌曲'.tr, Icons.music_note_rounded),
        ('歌单'.tr, Icons.queue_music_rounded),
        ('专辑'.tr, Icons.album_rounded),
      ];

      return Container(
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(color: onSurface.withValues(alpha: 0.06)),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          sidePadding,
          isCompact ? 12 : 16,
          sidePadding,
          12,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 56,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final showSearchField =
                      !editing && constraints.maxWidth >= 840;
                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '最近播放'.tr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                              editing
                                  ? '@count 项已选'.trParams({
                                      'count':
                                          '${controller.selectedIds.length}',
                                    })
                                  : '留住每一次循环，随时回到喜欢的旋律'.tr,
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
                      if (editing) ...[
                        _HeaderEditButton(
                          onPressed: count == 0
                              ? null
                              : () {
                                  if (controller.isAllSelected) {
                                    controller.deselectAll();
                                  } else {
                                    controller.selectAll();
                                  }
                                },
                          label: controller.isAllSelected ? '取消全选'.tr : '全选'.tr,
                        ),
                        _HeaderEditButton(
                          key: const ValueKey('recentlyHeaderDeleteButton'),
                          icon: Icons.delete_outline_rounded,
                          color: Colors.red,
                          onPressed: controller.selectedIds.isEmpty
                              ? null
                              : () => confirmDeleteRecentlySelected(
                                  context,
                                  controller,
                                ),
                          label: '删除'.tr,
                        ),
                        _HeaderEditButton(
                          onPressed: controller.exitEditMode,
                          label: '完成'.tr,
                        ),
                      ] else ...[
                        if (showSearchField) ...[
                          TitleSearchField(
                            hintText: '搜索歌曲'.tr,
                            width: constraints.maxWidth < 1000 ? 180 : 230,
                          ),
                          const SizedBox(width: 4),
                        ],
                        DiscoverHeaderActionButton(
                          icon: Icons.refresh_rounded,
                          tooltip: '刷新'.tr,
                          onTap: controller.loadHistory,
                        ),
                        if (count > 0)
                          DiscoverHeaderActionButton(
                            buttonKey: const ValueKey(
                              'recentlyClearCurrentButton',
                            ),
                            icon: Icons.delete_sweep_outlined,
                            tooltip: '清空记录'.tr,
                            onTap: () => _confirmClear(context),
                          ),
                        DiscoverHeaderActionButton(
                          icon: Icons.edit_outlined,
                          tooltip: '编辑'.tr,
                          onTap: controller.enterEditMode,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            SizedBox(height: isCompact ? 8 : 10),
            DiscoverSegmentedTabs(
              tabs: tabs,
              activeIndex: activeTab,
              onSelect: controller.switchTab,
              height: isCompact ? 42 : 46,
              itemKeyPrefix: 'recentlyTab_',
            ),
          ],
        ),
      );
    });
  }
}

/// 歌曲 Tab：日期分组面板 + 单一纵向 CustomScrollView
class _SongHistoryView extends StatelessWidget {
  final RecentlyController controller;

  const _SongHistoryView({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final songs = controller.songHistory.toList();
      controller.selectedIds.length;

      if (songs.isEmpty) {
        return _buildScrollableState(
          context,
          child: DiscoverStateView(
            icon: Icons.music_note_outlined,
            title: '暂无最近播放的歌曲'.tr,
            message: '去首页或发现页听几首歌，这里会留下你的足迹'.tr,
          ),
        );
      }

      final groups = groupSongHistoryByDay(songs);
      return RefreshIndicator(
        onRefresh: () async => controller.loadHistory(),
        child: CustomScrollView(
          key: const PageStorageKey<String>('recently_songs_scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Text(
                      '@count首'.trParams({'count': '${songs.length}'}),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.58),
                      ),
                    ),
                    const Spacer(),
                    _PlayAllButton(onTap: () => controller.playAllSongs()),
                  ],
                ),
              ),
            ),
            for (final group in groups)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _SongGroupPanel(group: group, controller: controller),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(height: DiscoverLayout.bottomInset(context)),
            ),
          ],
        ),
      );
    });
  }
}

Widget _buildScrollableState(BuildContext context, {required Widget child}) {
  return CustomScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    slivers: [
      SliverToBoxAdapter(child: SizedBox(height: 300, child: child)),
      SliverToBoxAdapter(
        child: SizedBox(height: DiscoverLayout.bottomInset(context)),
      ),
    ],
  );
}

class _PlayAllButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _PlayAllButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.play_arrow_rounded, size: 18),
      label: Text('播放全部'.tr, style: const TextStyle(fontSize: 12.5)),
    );
  }
}

class _SongGroupPanel extends StatelessWidget {
  final SongHistoryDayGroup group;
  final RecentlyController controller;

  const _SongGroupPanel({required this.group, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    return Container(
      decoration: BoxDecoration(
        color: DiscoverLayout.panelColor(context),
        borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
        border: Border.fromBorderSide(DiscoverLayout.panelBorder(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: Row(
              children: [
                Text(
                  group.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: onSurface.withValues(alpha: 0.8),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '@count首'.trParams({'count': '${group.items.length}'}),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: onSurface.withValues(alpha: 0.45),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < group.items.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 68,
                color: onSurface.withValues(alpha: 0.05),
              ),
            _SongHistoryRow(song: group.items[i], controller: controller),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _SongHistoryRow extends StatelessWidget {
  final SongPlayHistory song;
  final RecentlyController controller;

  const _SongHistoryRow({required this.song, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final durationText = formatHistoryDuration(song.timelen);
    final relativeTime = formatHistoryRelativeTime(song.playTime);

    return Obx(() {
      final editing = controller.isEditing.value;
      final selected = controller.selectedIds.contains(song.key);

      return Material(
        color: selected ? primary.withValues(alpha: 0.08) : Colors.transparent,
        child: InkWell(
          onTap: editing
              ? () => controller.toggleSelect(song.key)
              : () => controller.playSong(song),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (editing) ...[
                  Checkbox(
                    value: selected,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    onChanged: (_) => controller.toggleSelect(song.key),
                  ),
                  const SizedBox(width: 8),
                ],
                SizedBox(
                  width: 44,
                  height: 44,
                  child: DiscoverCoverImage(imageUrl: song.cover, radius: 8),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        song.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: onSurface.withValues(alpha: 0.9),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        song.author,
                        style: TextStyle(
                          fontSize: 12,
                          color: onSurface.withValues(alpha: 0.55),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (!editing) ...[
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (durationText.isNotEmpty)
                        Text(
                          durationText,
                          style: TextStyle(
                            fontSize: 12,
                            color: onSurface.withValues(alpha: 0.55),
                          ),
                        ),
                      if (relativeTime.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          relativeTime,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: onSurface.withValues(alpha: 0.4),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// 歌单 Tab：发现页同款媒体卡片网格
class _PlaylistHistoryView extends StatelessWidget {
  final RecentlyController controller;

  const _PlaylistHistoryView({required this.controller});

  @override
  Widget build(BuildContext context) {
    final bottomInset = DiscoverLayout.bottomInset(context);

    return Obx(() {
      final playlists = controller.playlistHistory.toList();
      controller.selectedIds.length;

      if (playlists.isEmpty) {
        return _buildScrollableState(
          context,
          child: DiscoverStateView(
            icon: Icons.queue_music_outlined,
            title: '暂无最近播放的歌单'.tr,
            message: '播放过的歌单会出现在这里，方便随时继续听'.tr,
          ),
        );
      }

      return RefreshIndicator(
        onRefresh: () async => controller.loadHistory(),
        child: CustomScrollView(
          key: const PageStorageKey<String>('recently_playlists_scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _GridSummaryBar(
                label: '@count 个歌单'.trParams({'count': '${playlists.length}'}),
              ),
            ),
            SliverGrid(
              gridDelegate: DiscoverLayout.gridDelegate(context),
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = playlists[index];
                final heroTag =
                    'recently_playlist_${item.id}_${item.key.hashCode}_$index';
                final nickname = item.nickname ?? '';
                final subtitle = nickname.isNotEmpty
                    ? 'by $nickname'
                    : (item.songCount != null && item.songCount! > 0
                          ? '@count首'.trParams({'count': '${item.songCount}'})
                          : formatHistoryRelativeTime(item.playTime));
                return _SelectableCardWrapper(
                  itemKey: item.key,
                  controller: controller,
                  child: DiscoverMediaCard(
                    imageUrl: item.cover,
                    title: item.name,
                    subtitle: subtitle,
                    badgeText: item.songCount != null && item.songCount! > 0
                        ? '${item.songCount}'
                        : null,
                    badgeIcon: Icons.music_note_rounded,
                    icon: Icons.queue_music_rounded,
                    heroTag: heroTag,
                    onTap: () {
                      if (controller.isEditing.value) {
                        controller.toggleSelect(item.key);
                      } else {
                        controller.openPlaylist(item, heroTag: heroTag);
                      }
                    },
                  ),
                );
              }, childCount: playlists.length),
            ),
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
          ],
        ),
      );
    });
  }
}

/// 专辑 Tab：打开专辑曲目弹窗（与发现页新碟一致），支持批量删除
class _AlbumHistoryView extends StatelessWidget {
  final RecentlyController controller;

  const _AlbumHistoryView({required this.controller});

  void _openAlbum(BuildContext context, AlbumPlayHistory album) {
    final albumId = int.tryParse(album.id) ?? 0;
    if (albumId <= 0) {
      // 无有效数字专辑 ID 时退回搜索页查找同名专辑，避免打开空弹窗
      Get.toNamed('/search', arguments: {'initialKeyword': album.name});
      return;
    }
    showSearchAlbumDialog(
      context,
      SearchAlbumInfo(
        albumId: albumId,
        albumName: album.name,
        singer: album.singerName ?? '',
        img: album.cover,
        songCount: album.songCount ?? 0,
        publishTime: album.publishTime ?? '',
        intro: album.intro ?? '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = DiscoverLayout.bottomInset(context);

    return Obx(() {
      final albums = controller.albumHistory.toList();
      controller.selectedIds.length;

      if (albums.isEmpty) {
        return _buildScrollableState(
          context,
          child: DiscoverStateView(
            icon: Icons.album_outlined,
            title: '暂无最近播放的专辑'.tr,
            message: '播放专辑后，整张专辑会记录在这里'.tr,
          ),
        );
      }

      return RefreshIndicator(
        onRefresh: () async => controller.loadHistory(),
        child: CustomScrollView(
          key: const PageStorageKey<String>('recently_albums_scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: _GridSummaryBar(
                label: '@count 张专辑'.trParams({'count': '${albums.length}'}),
              ),
            ),
            SliverGrid(
              gridDelegate: DiscoverLayout.gridDelegate(context),
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = albums[index];
                return _SelectableCardWrapper(
                  itemKey: item.key,
                  controller: controller,
                  child: DiscoverMediaCard(
                    imageUrl: item.cover,
                    title: item.name,
                    subtitle: (item.singerName?.isNotEmpty ?? false)
                        ? item.singerName!
                        : '未知歌手'.tr,
                    icon: Icons.album_rounded,
                    badgeIcon: null,
                    onTap: () {
                      if (controller.isEditing.value) {
                        controller.toggleSelect(item.key);
                      } else {
                        _openAlbum(context, item);
                      }
                    },
                  ),
                );
              }, childCount: albums.length),
            ),
            SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
          ],
        ),
      );
    });
  }
}

class _GridSummaryBar extends StatelessWidget {
  final String label;

  const _GridSummaryBar({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: Theme.of(
            context,
          ).colorScheme.onSurface.withValues(alpha: 0.58),
        ),
      ),
    );
  }
}

/// 编辑模式下为媒体卡片补充左上角选中标识与选中态底色
class _SelectableCardWrapper extends StatelessWidget {
  final String itemKey;
  final RecentlyController controller;
  final Widget child;

  const _SelectableCardWrapper({
    required this.itemKey,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final editing = controller.isEditing.value;
      final selected = controller.selectedIds.contains(itemKey);
      if (!editing) return child;

      return Container(
        decoration: BoxDecoration(
          color: selected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(DiscoverLayout.cardRadius + 2),
        ),
        child: Stack(
          children: [
            child,
            Positioned(
              left: 6,
              top: 6,
              child: IgnorePointer(
                child: Icon(
                  selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 22,
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white.withValues(alpha: 0.92),
                  shadows: const [Shadow(color: Colors.black38, blurRadius: 4)],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// 页头编辑态紧凑操作按钮（在 320px 窄屏也能与标题同行放下）
class _HeaderEditButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onPressed;

  const _HeaderEditButton({
    super.key,
    required this.label,
    this.icon,
    this.color,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      foregroundColor: color,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    if (icon != null) {
      return TextButton.icon(
        onPressed: onPressed,
        style: style,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 13)),
      );
    }
    return TextButton(
      onPressed: onPressed,
      style: style,
      child: Text(label, style: const TextStyle(fontSize: 13)),
    );
  }
}

/// 删除当前选中项的确认弹窗（页头删除按钮与底部操作条共用）
Future<void> confirmDeleteRecentlySelected(
  BuildContext context,
  RecentlyController controller,
) async {
  final count = controller.selectedIds.length;
  if (count == 0) {
    Get.snackbar('提示'.tr, '请先选择要删除的项目'.tr);
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => AlertDialog(
      title: Text('确认删除'.tr),
      content: Text('确定要删除选中的 @count 个项目吗？'.trParams({'count': '$count'})),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text('取消'.tr),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: Text('删除'.tr),
        ),
      ],
    ),
  );
  if (confirmed == true) await controller.deleteSelected();
}

/// 编辑模式底部操作条：位于布局流内不遮挡列表，避开移动端悬浮底栏与桌面播放条
class _BottomEditBar extends StatelessWidget {
  final RecentlyController controller;

  const _BottomEditBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = DiscoverLayout.isCompact(context);

    return Obx(() {
      if (!controller.isEditing.value) return const SizedBox.shrink();
      controller.selectedIds.length;
      final hasSelection = controller.selectedIds.isNotEmpty;

      return Padding(
        padding: EdgeInsets.fromLTRB(
          isCompact ? 12 : 24,
          0,
          isCompact ? 12 : 24,
          // 桌面壳层内容延伸到悬浮播放条下方，需让出播放条与安全间距避免遮挡删除按钮
          isCompact
              ? DiscoverLayout.mobileTabBarHeight + 8
              : DiscoverLayout.bottomInset(context),
        ),
        child: SafeArea(
          top: false,
          child: Material(
            color: DiscoverLayout.panelColor(context),
            elevation: 4,
            shadowColor: Colors.black.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
            clipBehavior: Clip.antiAlias,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
                border: Border.fromBorderSide(
                  DiscoverLayout.panelBorder(context),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '@count 项已选'.trParams({
                        'count': '${controller.selectedIds.length}',
                      }),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (controller.currentTab.value == 0)
                    IconButton(
                      tooltip: '下一首播放'.tr,
                      onPressed: hasSelection
                          ? controller.addSelectedToNextPlay
                          : null,
                      icon: const Icon(Icons.queue_play_next_rounded, size: 21),
                    ),
                  const SizedBox(width: 4),
                  FilledButton.tonalIcon(
                    onPressed: hasSelection
                        ? () =>
                              confirmDeleteRecentlySelected(context, controller)
                        : null,
                    style: FilledButton.styleFrom(
                      foregroundColor: Colors.red,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.delete_outline, size: 17),
                    label: Text(
                      '删除'.tr,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
