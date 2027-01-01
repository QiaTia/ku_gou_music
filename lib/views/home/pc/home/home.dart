import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/song.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:ku_gou_music/views/home/pc/home/home.controller.dart';
import 'package:ku_gou_music/views/home/pc/home/home_recommend_cards.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';

class HomeTopPage extends StatefulWidget {
  const HomeTopPage({super.key});

  @override
  State<StatefulWidget> createState() => _HomePageState();
}

class _HomePageState extends State<HomeTopPage> {
  late final HomeTopController controller;
  final ScrollController _scrollController = ScrollController();
  bool _showBackToTop = false;
  bool _expandMobileSongs = false;

  static const int _mobileCollapsedSongCount = 10;

  @override
  void initState() {
    super.initState();
    controller = Get.put(HomeTopController());
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final show = _scrollController.offset > 360;
    if (show != _showBackToTop) {
      setState(() => _showBackToTop = show);
    }
  }

  void _backToTop() {
    if (!_scrollController.hasClients) return;
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _openDiscover(DiscoverTab tab) {
    final discover = Get.put(DiscoverController(), permanent: true);
    discover.switchTab(tab);
    if (Get.isRegistered<LocalRouterController>()) {
      final router = Get.find<LocalRouterController>();
      if (router.currentRoute != '/discover') {
        router.navigateTo('/discover');
      }
    }
  }

  void _openPlaylist(PlaylistModel? item) {
    if (item == null) {
      _openDiscover(DiscoverTab.playlist);
      return;
    }
    Get.toNamed(
      '/playlist/detail',
      arguments: {
        'id': item.globalCollectionId,
        'name': item.specialname,
        'pic': homePlaylistCover(item),
      },
    );
  }

  Future<void> _playSongAt(int index) async {
    final songs = controller.recommendSongList;
    if (songs.isEmpty || index < 0 || index >= songs.length) return;
    final music = Get.find<MusicController>();
    final ok = await music.addAndPlaySong(controller.songToItem(songs[index]));
    if (!ok) {
      Get.snackbar('无法播放'.tr, '无法播放该歌曲，请稍后重试'.tr);
    }
  }

  Future<void> _playAllSongs() async {
    final songs = controller.recommendSongList;
    if (songs.isEmpty) return;
    final music = Get.find<MusicController>();
    await music.loadPlaylistMusic(songs.map(controller.songToItem).toList());
    final ok = await music.playSong(0);
    if (!ok) {
      Get.snackbar('播放失败'.tr, '无法播放该歌曲，请稍后重试'.tr);
    }
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 6) return '晚上好'.tr;
    if (hour < 11) return '早上好'.tr;
    if (hour < 14) return '中午好'.tr;
    if (hour < 18) return '下午好'.tr;
    return '晚上好'.tr;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isPhoneLandscape = AppLayout.isPhoneLandscape(context);
    final isCompact = width < 640 || isPhoneLandscape;
    final bottomInset = AppLayout.useMobileShell(context)
        ? (isPhoneLandscape
              ? DiscoverLayout.bottomInset(context)
              : 108 + MediaQuery.paddingOf(context).bottom)
        : (width < 640
              ? 108 + MediaQuery.paddingOf(context).bottom
              : BottomControl.reservedBottomHeight(context) + 16);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // 手机横屏保持单行头部，避免双行头部挤占本就有限的垂直空间
            _buildHeader(context, isCompact),
            Expanded(
              child: RefreshIndicator(
                onRefresh: controller.refreshAll,
                child: SingleChildScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1320),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 14 : 24,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            HomeRecommendCards(
                              controller: controller,
                              onOpenRanking: () =>
                                  _openDiscover(DiscoverTab.ranking),
                              onOpenFeaturedPlaylist: () => _openPlaylist(
                                controller.recommendPlayList.isNotEmpty
                                    ? controller.recommendPlayList.first
                                    : null,
                              ),
                            ),
                            SizedBox(height: isCompact ? 22 : 30),
                            _buildSongSection(context, isCompact),
                            SizedBox(height: isCompact ? 22 : 30),
                            _buildPlaylistSection(context, isCompact),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== 顶部搜索与操作栏 ====================

  Widget _buildHeader(BuildContext context, bool isCompact) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    final refreshButton = IconButton(
      tooltip: '刷新'.tr,
      onPressed: controller.refreshAll,
      icon: Icon(
        Icons.refresh_rounded,
        color: onSurface.withValues(alpha: 0.75),
      ),
    );
    final settingsButton = IconButton(
      tooltip: '设置'.tr,
      onPressed: () => Get.toNamed('/settings'),
      icon: Icon(
        Icons.settings_outlined,
        color: onSurface.withValues(alpha: 0.75),
      ),
    );

    if (AppLayout.isPhoneLandscape(context)) {
      // 手机横屏：单行同时容纳问候语、搜索框与操作按钮，搜索框自适应剩余宽度
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
        child: Row(
          children: [
            Text(
              _greeting(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: onSurface,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 40,
                child: TitleSearchField(
                  key: const ValueKey('homeSearchField'),
                  hintText: '搜索歌曲'.tr,
                  width: double.infinity,
                ),
              ),
            ),
            refreshButton,
            settingsButton,
          ],
        ),
      );
    }

    if (isCompact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    _greeting(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: onSurface,
                    ),
                  ),
                ),
                refreshButton,
                settingsButton,
                const SizedBox(width: 4),
              ],
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                height: 40,
                child: TitleSearchField(
                  key: const ValueKey('homeSearchField'),
                  hintText: '搜索歌曲'.tr,
                  width: double.infinity,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 18, 8),
      child: Row(
        children: [
          Text(
            _greeting(),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: onSurface,
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: Center(
              child: TitleSearchField(
                key: const ValueKey('homeSearchField'),
                hintText: '搜索歌曲'.tr,
                width: 340,
              ),
            ),
          ),
          refreshButton,
          settingsButton,
        ],
      ),
    );
  }

  // ==================== 推荐歌曲 ====================

  Widget _buildSongSection(BuildContext context, bool isCompact) {
    final primary = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '推荐歌曲'.tr,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: primary,
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: '播放全部'.tr,
              child: InkWell(
                onTap: _playAllSongs,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primary.withValues(alpha: 0.12),
                  ),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: primary,
                    size: 20,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: '换一批'.tr,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => controller.initSongList(reshuffleOnly: true),
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 19,
                  color: primary.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Obx(() {
          final songs = controller.recommendSongList;
          if (songs.isEmpty) {
            if (controller.isSongLoading.value) {
              return _buildSongGrid(
                context,
                isCompact,
                itemCount: 10,
                itemBuilder: (context, index) => const _SongSkeletonCard(),
              );
            }
            return _SectionEmptyState(
              icon: Icons.music_note_outlined,
              message:
                  (controller.isSongFailed.value ? '获取歌曲失败，请稍后重试' : '暂无推荐歌曲')
                      .tr,
              onRetry: () => controller.initSongList(),
            );
          }

          final visibleSongs = isCompact && !_expandMobileSongs
              ? songs.take(_mobileCollapsedSongCount).toList()
              : songs;
          return Column(
            children: [
              _buildSongGrid(
                context,
                isCompact,
                itemCount: visibleSongs.length,
                itemBuilder: (context, index) {
                  final song = visibleSongs[index];
                  return _SongCard(
                    song: song,
                    onTap: () => _playSongAt(index),
                    onMore: (position) =>
                        _showSongMenu(context, song, position: position),
                  );
                },
              ),
              if (isCompact && songs.length > _mobileCollapsedSongCount) ...[
                const SizedBox(height: 10),
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(
                      () => _expandMobileSongs = !_expandMobileSongs,
                    ),
                    icon: Text(_expandMobileSongs ? '收起'.tr : '展开全部'.tr),
                    label: Icon(
                      _expandMobileSongs
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                    ),
                  ),
                ),
              ],
            ],
          );
        }),
      ],
    );
  }

  Widget _buildSongGrid(
    BuildContext context,
    bool isCompact, {
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final columns = maxWidth >= 1080
            ? 5
            : maxWidth >= 820
            ? 4
            : maxWidth >= 600
            ? 3
            : 2;
        final spacing = isCompact ? 10.0 : 14.0;
        final itemWidth = (maxWidth - spacing * (columns - 1)) / columns;
        final itemHeight = isCompact ? 62.0 : 68.0;

        return GridView.count(
          crossAxisCount: columns,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
          childAspectRatio: itemWidth / itemHeight,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: List.generate(
            itemCount,
            (index) => itemBuilder(context, index),
          ),
        );
      },
    );
  }

  // ==================== 推荐歌单 ====================

  Widget _buildPlaylistSection(BuildContext context, bool isCompact) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '推荐歌单'.tr,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: primary,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => _openDiscover(DiscoverTab.playlist),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '更多'.tr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: onSurface.withValues(alpha: 0.5),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Obx(() {
          final list = controller.recommendPlayList;
          if (list.isEmpty) {
            if (controller.isPlaylistLoading.value) {
              return _buildPlaylistGrid(
                context,
                isCompact,
                itemCount: 6,
                itemBuilder: (context, index) => const _PlaylistSkeletonCard(),
              );
            }
            return _SectionEmptyState(
              icon: Icons.queue_music_rounded,
              message: (controller.isFailed.value ? '获取歌单失败' : '暂无推荐歌单').tr,
              onRetry: controller.initPlayList,
            );
          }

          return _buildPlaylistGrid(
            context,
            isCompact,
            itemCount: list.length,
            itemBuilder: (context, index) {
              final item = list[index];
              return _PlaylistCard(
                item: item,
                onTap: () => _openPlaylist(item),
              );
            },
          );
        }),
      ],
    );
  }

  Widget _buildPlaylistGrid(
    BuildContext context,
    bool isCompact, {
    required int itemCount,
    required IndexedWidgetBuilder itemBuilder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final spacing = isCompact ? 12.0 : 18.0;
        final minExtent = isCompact ? 150.0 : 184.0;
        final columns = ((maxWidth + spacing) / (minExtent + spacing))
            .floor()
            .clamp(2, 6);
        final itemWidth = (maxWidth - spacing * (columns - 1)) / columns;
        final cardHeight = itemWidth + 80;

        return GridView.count(
          crossAxisCount: columns,
          mainAxisSpacing: spacing,
          crossAxisSpacing: spacing,
          childAspectRatio: itemWidth / cardHeight,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: List.generate(
            itemCount,
            (index) => itemBuilder(context, index),
          ),
        );
      },
    );
  }

  // ==================== 歌曲操作菜单（PC 弹出菜单 / 移动端底部弹窗） ====================

  Future<void> _showSongMenu(
    BuildContext pageContext,
    Song song, {
    Offset? position,
  }) async {
    final item = controller.songToItem(song);
    final isCompact =
        MediaQuery.sizeOf(context).width < 640 ||
        AppLayout.isPhoneLandscape(context);

    final actions = <(String, IconData, String)>[
      ('play', Icons.play_arrow_rounded, '立即播放'.tr),
      ('next', Icons.queue_play_next_rounded, '下一首播放'.tr),
      ('queue', Icons.playlist_add_rounded, '添加到播放列表'.tr),
      ('playlist', Icons.library_add_rounded, '添加到歌单'.tr),
      ('like', Icons.favorite_border_rounded, '收藏'.tr),
    ];

    String? selected;
    if (isCompact) {
      selected = await showModalBottomSheet<String>(
        context: pageContext,
        useRootNavigator: true,
        backgroundColor: Theme.of(pageContext).colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetContext) {
          final onSurface = Theme.of(sheetContext).colorScheme.onSurface;
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: song.coverUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: song.coverUrl.replaceAll(
                                      '{size}',
                                      '200',
                                    ),
                                    fit: BoxFit.cover,
                                    errorWidget: (context, url, error) =>
                                        Container(
                                          color: onSurface.withValues(
                                            alpha: 0.06,
                                          ),
                                          child: const Icon(
                                            Icons.music_note_rounded,
                                          ),
                                        ),
                                  )
                                : Container(
                                    color: onSurface.withValues(alpha: 0.06),
                                    child: const Icon(Icons.music_note_rounded),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.songname,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: onSurface,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                song.authorName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: onSurface.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: onSurface.withValues(alpha: 0.08)),
                  for (final entry in actions)
                    ListTile(
                      dense: true,
                      leading: Icon(entry.$2, size: 20),
                      title: Text(
                        entry.$3,
                        style: const TextStyle(fontSize: 14),
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(entry.$1),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      );
    } else {
      var anchor = position;
      if (anchor == null) {
        final box = pageContext.findRenderObject() as RenderBox?;
        anchor = box != null
            ? box.localToGlobal(Offset(box.size.width - 120, box.size.height))
            : Offset.zero;
      }
      final anchorOffset = anchor;
      // 内层 Navigator 的 Overlay 底部位于播放控制栏下方，
      // 使用根 Navigator 并手动避让底部控制栏，避免菜单被遮挡。
      selected = await showGeneralDialog<String>(
        context: pageContext,
        useRootNavigator: true,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(
          pageContext,
        ).modalBarrierDismissLabel,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        pageBuilder: (dialogContext, _, _) {
          final screenSize = MediaQuery.sizeOf(dialogContext);
          const menuWidth = 208.0;
          const menuHeight = 5 * 40.0 + 16;
          final bottomLimit =
              screenSize.height -
              BottomControl.reservedBottomHeight(dialogContext) -
              8;
          final topLimit = MediaQuery.paddingOf(dialogContext).top + 8;
          final maxTop = math.max(topLimit, bottomLimit - menuHeight);

          var top = anchorOffset.dy + menuHeight + 8 <= bottomLimit
              ? anchorOffset.dy
              : anchorOffset.dy - menuHeight - 4;
          top = top.clamp(topLimit, maxTop).toDouble();
          final left = (anchorOffset.dx - 12)
              .clamp(12.0, math.max(12.0, screenSize.width - menuWidth - 12))
              .toDouble();

          final theme = Theme.of(dialogContext);
          final onSurface = theme.colorScheme.onSurface;
          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                child: Material(
                  color: theme.colorScheme.surface,
                  elevation: 12,
                  shadowColor: Colors.black.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: menuWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final entry in actions)
                            InkWell(
                              onTap: () => Navigator.of(
                                dialogContext,
                                rootNavigator: true,
                              ).pop(entry.$1),
                              child: SizedBox(
                                height: 40,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        entry.$2,
                                        size: 18,
                                        color: onSurface.withValues(alpha: 0.8),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        entry.$3,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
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
          );
        },
      );
    }

    if (!mounted || selected == null) return;
    final music = Get.find<MusicController>();
    switch (selected) {
      case 'play':
        final ok = await music.addAndPlaySong(item);
        if (!ok) Get.snackbar('无法播放'.tr, '无法播放该歌曲，请稍后重试'.tr);
        break;
      case 'next':
        unawaited(music.insertNextPlay(item));
        Get.snackbar(
          '提示'.tr,
          '已加入下一首播放'.tr,
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 2),
          backgroundColor: Theme.of(
            context,
          ).colorScheme.inverseSurface.withValues(alpha: 0.95),
          colorText: Theme.of(context).colorScheme.onInverseSurface,
        );
        break;
      case 'queue':
        unawaited(music.addToPlaylist(item));
        Get.snackbar(
          '提示'.tr,
          '已加入播放列表'.tr,
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 2),
          backgroundColor: Theme.of(
            context,
          ).colorScheme.inverseSurface.withValues(alpha: 0.95),
          colorText: Theme.of(context).colorScheme.onInverseSurface,
        );
        break;
      case 'playlist':
        showAddToPlaylistDialog(context, item);
        break;
      case 'like':
        await collectSongToLike(item);
        break;
    }
  }
}

// ==================== 单曲紧凑卡片 ====================

class _SongCard extends StatefulWidget {
  final Song song;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMore;

  const _SongCard({
    required this.song,
    required this.onTap,
    required this.onMore,
  });

  @override
  State<_SongCard> createState() => _SongCardState();
}

class _SongCardState extends State<_SongCard> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;
    final isCompact =
        MediaQuery.sizeOf(context).width < 640 ||
        AppLayout.isPhoneLandscape(context);
    final coverSize = (isCompact ? 62.0 : 68.0) - 16;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onSecondaryTapUp: (details) => widget.onMore(details.globalPosition),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, _hovering ? -2 : 0, 0),
          decoration: BoxDecoration(
            color: _hovering
                ? primary.withValues(alpha: isDark ? 0.14 : 0.07)
                : isDark
                ? onSurface.withValues(alpha: 0.045)
                : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hovering
                  ? primary.withValues(alpha: 0.25)
                  : onSurface.withValues(alpha: 0.05),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.035),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: coverSize,
                        height: coverSize,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            widget.song.coverUrl.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: widget.song.coverUrl.replaceAll(
                                      '{size}',
                                      '200',
                                    ),
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) =>
                                        _CoverPlaceholder(primary: primary),
                                    errorWidget: (context, url, error) =>
                                        _CoverPlaceholder(primary: primary),
                                  )
                                : _CoverPlaceholder(primary: primary),
                            AnimatedOpacity(
                              duration: const Duration(milliseconds: 180),
                              opacity: _hovering ? 1 : 0,
                              child: Container(
                                color: Colors.black38,
                                child: const Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 24,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.song.songname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isCompact ? 13 : 13.5,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.song.authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: onSurface.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 26,
                      height: 32,
                      child: InkWell(
                        onTapUp: (details) =>
                            widget.onMore(details.globalPosition),
                        borderRadius: BorderRadius.circular(6),
                        child: Icon(
                          Icons.more_horiz_rounded,
                          size: 18,
                          color: onSurface.withValues(
                            alpha: _hovering ? 0.75 : 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  final Color primary;

  const _CoverPlaceholder({required this.primary});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: primary.withValues(alpha: 0.08),
      child: Icon(
        Icons.music_note_rounded,
        color: primary.withValues(alpha: 0.5),
        size: 20,
      ),
    );
  }
}

// ==================== 歌单封面卡片 ====================

class _PlaylistCard extends StatefulWidget {
  final PlaylistModel item;
  final VoidCallback onTap;

  const _PlaylistCard({required this.item, required this.onTap});

  @override
  State<_PlaylistCard> createState() => _PlaylistCardState();
}

class _PlaylistCardState extends State<_PlaylistCard> {
  bool _hovering = false;

  String _formatCount(int? count) {
    if (count == null || count <= 0) return '';
    if (count >= 100000000) {
      return '${(count / 100000000).toStringAsFixed(1)}M+';
    }
    if (count >= 10000) {
      return '${(count / 10000).toStringAsFixed(1)}w';
    }
    return count.toString();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;

    final title = (widget.item.specialname ?? '').replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    var intro = (widget.item.intro ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (intro.isEmpty) intro = widget.item.nickname ?? '';
    final coverUrl = homePlaylistCover(widget.item);
    final heroTag = widget.item.globalCollectionId ?? '';
    final countText = _formatCount(widget.item.playCount);

    Widget cover = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedScale(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              scale: _hovering ? 1.06 : 1,
              child: coverUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: coverUrl,
                      fit: BoxFit.cover,
                      placeholder: (context, url) =>
                          _CoverPlaceholder(primary: primary),
                      errorWidget: (context, url, error) =>
                          _CoverPlaceholder(primary: primary),
                    )
                  : _CoverPlaceholder(primary: primary),
            ),
            if (countText.isNotEmpty)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 12,
                      ),
                      Text(
                        countText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (heroTag.isNotEmpty) {
      cover = Hero(tag: heroTag, child: cover);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovering ? -4 : 0, 0),
        decoration: BoxDecoration(
          color: isDark ? onSurface.withValues(alpha: 0.05) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _hovering
                ? primary.withValues(alpha: 0.25)
                : onSurface.withValues(alpha: 0.06),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: isDark ? 0.24 : (_hovering ? 0.09 : 0.05),
              ),
              blurRadius: _hovering ? 22 : 14,
              offset: Offset(0, _hovering ? 10 : 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  cover,
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        color: primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    height: 30,
                    child: Text(
                      intro,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: onSurface.withValues(alpha: 0.52),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== 骨架与空状态 ====================

class _SongSkeletonCard extends StatelessWidget {
  const _SongSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 11,
                  width: 72,
                  color: onSurface.withValues(alpha: 0.06),
                ),
                const SizedBox(height: 7),
                Container(
                  height: 9,
                  width: 46,
                  color: onSurface.withValues(alpha: 0.05),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistSkeletonCard extends StatelessWidget {
  const _PlaylistSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: onSurface.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 12,
            width: 110,
            color: onSurface.withValues(alpha: 0.07),
          ),
          const SizedBox(height: 10),
          Container(
            height: 10,
            width: 80,
            color: onSurface.withValues(alpha: 0.05),
          ),
        ],
      ),
    );
  }
}

class _SectionEmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final VoidCallback onRetry;

  const _SectionEmptyState({
    required this.icon,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: onSurface.withValues(alpha: 0.35)),
          const SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(
              fontSize: 13,
              color: onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: Text('重试'.tr)),
        ],
      ),
    );
  }
}
