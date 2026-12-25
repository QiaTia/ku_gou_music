import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/discover/discover.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';

/// 音乐榜单内容：横向榜单选择器 + 当前榜单信息卡 + 单一垂直曲目列表。
///
/// 不再使用「多榜单卡片各自内部滚动」的布局，整个板块只有一个垂直滚动区。
class RankingContent extends StatefulWidget {
  const RankingContent({super.key});

  @override
  State<RankingContent> createState() => _RankingContentState();
}

class _RankingContentState extends State<RankingContent> {
  late final DiscoverRankingController controller;
  final ScrollController _scrollController = ScrollController();
  late final DiscoverController _shellController;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DiscoverRankingController>()
        ? Get.find<DiscoverRankingController>()
        : Get.put(DiscoverRankingController(), permanent: true);
    _shellController = Get.find<DiscoverController>();
    _shellController.registerScroll(DiscoverTab.ranking, _scrollController);
    _scrollController.addListener(_maybeLoadMore);
  }

  void _maybeLoadMore() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;
    if (position.pixels >= position.maxScrollExtent - 260) {
      controller.loadMore();
    }
  }

  Future<void> _selectRank(int rankId) async {
    if (rankId == controller.activeRankId.value) return;
    await controller.selectRank(rankId);
    if (mounted && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_maybeLoadMore);
    _shellController.unregisterScroll(DiscoverTab.ranking, _scrollController);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = DiscoverLayout.bottomInset(context);

    return Obx(() {
      final ranks = controller.allRanks;
      final activeRank = controller.activeRank;
      final songs = controller.activeSongs;
      final listLoading = controller.songsLoading.value && songs.isEmpty;
      final initialListLoading = ranks.isEmpty && controller.isLoading.value;

      late final List<Widget> bodySlivers;
      if (initialListLoading) {
        bodySlivers = const [_SkeletonRowsSliver()];
      } else if (ranks.isEmpty) {
        bodySlivers = [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 300,
              child: DiscoverStateView(
                icon: Icons.leaderboard_outlined,
                title: '获取榜单失败'.tr,
                actionLabel: '重试'.tr,
                onAction: controller.refreshRanks,
              ),
            ),
          ),
        ];
      } else if (listLoading) {
        bodySlivers = const [_SkeletonRowsSliver()];
      } else if (songs.isEmpty) {
        bodySlivers = [
          SliverToBoxAdapter(
            child: SizedBox(
              height: 300,
              child: DiscoverStateView(
                icon: Icons.music_note_outlined,
                title: controller.songsFailed.value ? '加载榜单歌曲失败'.tr : '暂无数据'.tr,
                actionLabel: '重试'.tr,
                onAction: controller.refreshRanks,
              ),
            ),
          ),
        ];
      } else {
        bodySlivers = [
          SliverToBoxAdapter(child: _SongListHeader(count: songs.length)),
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              if (index == songs.length) {
                return _RankListFooter(controller: controller);
              }
              return _RankSongRow(
                song: songs[index],
                index: index,
                onTap: () => _playSong(songs[index]),
              );
            }, childCount: songs.length + 1),
          ),
        ];
      }

      return CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                _RankSelector(controller: controller, onSelect: _selectRank),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: DiscoverLoadingLine(
                    active:
                        controller.isLoading.value ||
                        controller.songsLoading.value,
                  ),
                ),
              ],
            ),
          ),
          if (activeRank != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _ActiveRankBanner(
                  rank: activeRank,
                  controller: controller,
                ),
              ),
            ),
          ...bodySlivers,
          SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
        ],
      );
    });
  }

  Future<void> _playSong(DiscoverRankSong song) async {
    final ok = await controller.playSong(song);
    if (!ok && mounted) {
      Get.snackbar('无法播放'.tr, '《${song.songname}》暂时无法播放'.tr);
    }
  }
}

class _RankSelector extends StatelessWidget {
  final DiscoverRankingController controller;
  final ValueChanged<int> onSelect;

  const _RankSelector({required this.controller, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final ranks = controller.allRanks;
    final skeletonColor = discoverSkeletonColor(context);

    return DiscoverFilterPanel(
      child: Column(
        children: [
          DiscoverFilterLabel(
            icon: Icons.leaderboard_rounded,
            label: '榜单选择'.tr,
            trailing: ranks.isEmpty
                ? null
                : Text(
                    '共 @count 个榜单'.trParams({'count': '${ranks.length}'}),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: ranks.isEmpty
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 6,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, _) => Container(
                      width: 156,
                      decoration: BoxDecoration(
                        color: skeletonColor,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  )
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: ranks.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final rank = ranks[index];
                      final selected =
                          controller.activeRankId.value == rank.rankid;
                      return _RankSelectorCard(
                        rank: rank,
                        selected: selected,
                        onTap: () => onSelect(rank.rankid),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _RankSelectorCard extends StatelessWidget {
  final DiscoverRank rank;
  final bool selected;
  final VoidCallback onTap;

  const _RankSelectorCard({
    required this.rank,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: selected
          ? primary.withValues(alpha: isDark ? 0.2 : 0.12)
          : theme.colorScheme.onSurface.withValues(
              alpha: isDark ? 0.05 : 0.035,
            ),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          key: ValueKey('rankSelector_${rank.rankid}'),
          width: 176,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? primary.withValues(alpha: 0.3)
                  : theme.colorScheme.onSurface.withValues(alpha: 0.05),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child: DiscoverCoverImage(
                  imageUrl: rank.imgurl,
                  icon: Icons.leaderboard_rounded,
                  radius: 8,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rank.rankname,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? primary
                        : theme.colorScheme.onSurface.withValues(alpha: 0.75),
                  ),
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                Icon(Icons.check_circle_rounded, size: 14, color: primary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveRankBanner extends StatelessWidget {
  final DiscoverRank rank;
  final DiscoverRankingController controller;

  const _ActiveRankBanner({required this.rank, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final intro = controller.formatIntro(rank.intro);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            primary.withValues(alpha: 0.1),
            primary.withValues(alpha: 0.02),
          ],
        ),
        borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
        border: Border.fromBorderSide(DiscoverLayout.panelBorder(context)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final roomy = constraints.maxWidth >= 520;
          final coverSize = roomy ? 80.0 : 64.0;
          return Row(
            children: [
              SizedBox(
                width: coverSize,
                height: coverSize,
                child: DiscoverCoverImage(
                  imageUrl: rank.imgurl,
                  icon: Icons.leaderboard_rounded,
                  radius: 12,
                ),
              ),
              SizedBox(width: roomy ? 16 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rank.rankname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: roomy ? 20 : 17,
                        fontWeight: FontWeight.w700,
                        color: onSurface.withValues(alpha: 0.92),
                      ),
                    ),
                    if (intro.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        intro,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: onSurface.withValues(alpha: 0.56),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (roomy)
                FilledButton.icon(
                  onPressed:
                      controller.activeSongs.isEmpty ||
                          controller.songsLoading.value
                      ? null
                      : controller.playActiveRank,
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text('播放全部'.tr),
                )
              else
                Material(
                  color: primary,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap:
                        controller.activeSongs.isEmpty ||
                            controller.songsLoading.value
                        ? null
                        : controller.playActiveRank,
                    child: const SizedBox(
                      width: 38,
                      height: 38,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 22,
                        color: Colors.white,
                      ),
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

class _SongListHeader extends StatelessWidget {
  final int count;

  const _SongListHeader({required this.count});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
      child: Row(
        children: [
          Text(
            '榜单曲目'.tr,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: onSurface.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '@count首'.trParams({'count': '$count'}),
            style: TextStyle(
              fontSize: 11.5,
              color: onSurface.withValues(alpha: 0.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _RankListFooter extends StatelessWidget {
  final DiscoverRankingController controller;

  const _RankListFooter({required this.controller});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: controller.songsLoading.value
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '加载中...'.tr,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              )
            : controller.hasMore.value || controller.songsFailed.value
            ? TextButton.icon(
                onPressed: controller.loadMore,
                icon: Icon(
                  controller.songsFailed.value
                      ? Icons.refresh_rounded
                      : Icons.expand_more_rounded,
                  size: 17,
                ),
                label: Text(controller.songsFailed.value ? '重试'.tr : '加载更多'.tr),
              )
            : Text(
                '已加载全部歌曲'.tr,
                style: TextStyle(
                  fontSize: 11.5,
                  color: onSurface.withValues(alpha: 0.4),
                ),
              ),
      ),
    );
  }
}

class _RankSongRow extends StatefulWidget {
  final DiscoverRankSong song;
  final int index;
  final VoidCallback onTap;

  const _RankSongRow({
    required this.song,
    required this.index,
    required this.onTap,
  });

  @override
  State<_RankSongRow> createState() => _RankSongRowState();
}

class _RankSongRowState extends State<_RankSongRow> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final song = widget.song;
    final isTopThree = widget.index < 3;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Material(
        color: _hovering
            ? onSurface.withValues(alpha: 0.045)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final showAlbum = constraints.maxWidth >= 620;
                return Row(
                  children: [
                    SizedBox(
                      width: 32,
                      child: Text(
                        '${widget.index + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: isTopThree ? 16 : 12.5,
                          fontWeight: isTopThree
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: isTopThree
                              ? primary
                              : onSurface.withValues(alpha: 0.42),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DiscoverCoverImage(
                            imageUrl: song.unionCoverSmall.isNotEmpty
                                ? song.unionCoverSmall
                                : song.unionCover,
                            radius: 10,
                          ),
                          AnimatedOpacity(
                            opacity: _hovering ? 1 : 0,
                            duration: const Duration(milliseconds: 160),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.38),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.songname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: onSurface.withValues(alpha: 0.88),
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
                    if (showAlbum) ...[
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 2,
                        child: Text(
                          song.albumName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            color: onSurface.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 16),
                    Text(
                      formatMilliseconds(song.duration),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: onSurface.withValues(alpha: 0.42),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SkeletonRowsSliver extends StatelessWidget {
  const _SkeletonRowsSliver();

  @override
  Widget build(BuildContext context) {
    final color = discoverSkeletonColor(context);
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (_, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          child: Row(
            children: [
              Container(width: 32, height: 14, color: color),
              const SizedBox(width: 10),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 13, width: 180, color: color),
                    const SizedBox(height: 7),
                    Container(height: 11, width: 100, color: color),
                  ],
                ),
              ),
            ],
          ),
        ),
        childCount: 10,
      ),
    );
  }
}
