import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/discover/discover.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';

/// 新歌速递内容
class DiscoverNewSongContent extends StatefulWidget {
  const DiscoverNewSongContent({super.key});

  @override
  State<DiscoverNewSongContent> createState() => _DiscoverNewSongContentState();
}

class _DiscoverNewSongContentState extends State<DiscoverNewSongContent> {
  late final DiscoverNewSongController controller;
  final ScrollController _scrollController = ScrollController();
  late final DiscoverController _shellController;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DiscoverNewSongController>()
        ? Get.find<DiscoverNewSongController>()
        : Get.put(DiscoverNewSongController(), permanent: true);
    _shellController = Get.find<DiscoverController>();
    _shellController.registerScroll(DiscoverTab.newSong, _scrollController);
  }

  @override
  void dispose() {
    _shellController.unregisterScroll(DiscoverTab.newSong, _scrollController);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _playSong(DiscoverNewSong song) async {
    final ok = await controller.playSong(song);
    if (!ok && mounted) {
      Get.snackbar('无法播放'.tr, '《${song.songname}》暂时无法播放'.tr);
    }
  }

  Future<void> _goToPage(int page) async {
    await controller.goToSongPage(page);
    if (!mounted || controller.isFailed.value) return;
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final currentSongs = controller.newSongs;
      final isInitialLoading =
          controller.isLoading.value && currentSongs.isEmpty;
      final hasSongs = currentSongs.isNotEmpty;
      final totalPages = controller.totalSongPages.value;
      final page = controller.currentSongPage.value;
      final onSurface = Theme.of(context).colorScheme.onSurface;

      return CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                _NewSongSummaryBar(
                  controller: controller,
                  onPlayAll: controller.playAll,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: DiscoverLoadingLine(
                    active: controller.isLoading.value,
                  ),
                ),
              ],
            ),
          ),
          if (isInitialLoading)
            const SliverToBoxAdapter(child: _NewSongSkeletonList())
          else if (currentSongs.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: DiscoverStateView(
                icon: Icons.fiber_new_outlined,
                title: controller.isFailed.value ? '获取新歌失败'.tr : '暂无数据'.tr,
                actionLabel: controller.isFailed.value ? '重试'.tr : null,
                onAction: controller.isFailed.value
                    ? controller.fetchNewSongs
                    : null,
              ),
            )
          else
            SliverToBoxAdapter(
              child: Container(
                decoration: BoxDecoration(
                  color: DiscoverLayout.panelColor(context),
                  borderRadius: BorderRadius.circular(
                    DiscoverLayout.panelRadius,
                  ),
                  border: Border.fromBorderSide(
                    DiscoverLayout.panelBorder(context),
                  ),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < currentSongs.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: DiscoverLayout.isCompact(context) ? 66 : 104,
                          color: onSurface.withValues(alpha: 0.05),
                        ),
                      _NewSongItem(
                        song: currentSongs[i],
                        trackNumber: (page - 1) * newSongPageSize + i + 1,
                        onTap: () => _playSong(currentSongs[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          // 分页器作为列表末尾自然展示，不悬浮遮挡内容
          if (hasSongs && totalPages > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _SongPagination(
                  controller: controller,
                  onGoTo: _goToPage,
                ),
              ),
            ),
          // 仅在滚动到底部后预留底部悬浮栏空间
          SliverToBoxAdapter(
            child: SizedBox(height: DiscoverLayout.bottomInset(context)),
          ),
        ],
      );
    });
  }
}

class _NewSongSummaryBar extends StatelessWidget {
  final DiscoverNewSongController controller;
  final Future<void> Function() onPlayAll;

  const _NewSongSummaryBar({required this.controller, required this.onPlayAll});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return DiscoverFilterPanel(
      child: Obx(() {
        final count = controller.totalSongCount.value;
        final page = controller.currentSongPage.value;
        final pages = controller.totalSongPages.value;
        final pageText = '第 @page / @total 页'.trParams({
          'page': '$page',
          'total': '$pages',
        });
        final countText = '@count首'.trParams({'count': '$count'});
        final summary = count > 0 ? '$countText · $pageText' : pageText;

        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.fiber_new_rounded, size: 16, color: primary),
                      const SizedBox(width: 6),
                      Text(
                        '新歌速递'.tr,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.85,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    summary,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.52,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            FilledButton.tonalIcon(
              onPressed:
                  controller.newSongs.isEmpty || controller.isLoading.value
                  ? null
                  : onPlayAll,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 17),
              label: Text('播放全部'.tr, style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        );
      }),
    );
  }
}

class _NewSongItem extends StatefulWidget {
  final DiscoverNewSong song;
  final int trackNumber;
  final VoidCallback onTap;

  const _NewSongItem({
    required this.song,
    required this.trackNumber,
    required this.onTap,
  });

  @override
  State<_NewSongItem> createState() => _NewSongItemState();
}

class _NewSongItemState extends State<_NewSongItem> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final song = widget.song;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Material(
        color: _hovering
            ? onSurface.withValues(alpha: isDark ? 0.06 : 0.04)
            : Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth > 560;
                final compact = constraints.maxWidth < 360;
                return Row(
                  children: [
                    if (!compact) ...[
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${widget.trackNumber}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: onSurface.withValues(alpha: 0.4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          DiscoverCoverImage(imageUrl: song.cover, radius: 9),
                          AnimatedOpacity(
                            opacity: _hovering ? 1 : 0,
                            duration: const Duration(milliseconds: 160),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.38),
                                borderRadius: BorderRadius.circular(9),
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
                              color: onSurface.withValues(alpha: 0.56),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (wide) ...[
                      const SizedBox(width: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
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
                    const SizedBox(width: 12),
                    Text(
                      formatMilliseconds(song.timelength),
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

class _SongPagination extends StatelessWidget {
  final DiscoverNewSongController controller;
  final ValueChanged<int> onGoTo;

  const _SongPagination({required this.controller, required this.onGoTo});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final currentPage = controller.currentSongPage.value;
      final totalPages = controller.totalSongPages.value;
      final loading = controller.isLoading.value;
      final pageNumbers = controller.buildPageNumbers(totalPages, currentPage);

      return Center(
        child: SizedBox(
          height: 32,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: '上一页'.tr,
                  onPressed: !loading && currentPage > 1
                      ? () => onGoTo(currentPage - 1)
                      : null,
                  style: _navButtonStyle(context),
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                ),
                const SizedBox(width: 8),
                for (final (index, page) in pageNumbers.indexed) ...[
                  if (index > 0) const SizedBox(width: 5),
                  page is int
                      ? _PageNumberButton(
                          page: page,
                          active: page == currentPage,
                          onPressed: loading ? null : () => onGoTo(page),
                        )
                      : const SizedBox(
                          width: 24,
                          child: Text('...', textAlign: TextAlign.center),
                        ),
                ],
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '下一页'.tr,
                  onPressed: !loading && currentPage < totalPages
                      ? () => onGoTo(currentPage + 1)
                      : null,
                  style: _navButtonStyle(context),
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  ButtonStyle _navButtonStyle(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return IconButton.styleFrom(
      minimumSize: const Size(32, 32),
      maximumSize: const Size(32, 32),
      backgroundColor: DiscoverLayout.panelColor(context),
      foregroundColor: onSurface.withValues(alpha: 0.75),
    );
  }
}

class _PageNumberButton extends StatelessWidget {
  final int page;
  final bool active;
  final VoidCallback? onPressed;

  const _PageNumberButton({
    required this.page,
    required this.active,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: active
          ? primary.withValues(alpha: isDark ? 0.2 : 0.12)
          : DiscoverLayout.panelColor(context),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Container(
          constraints: const BoxConstraints(minWidth: 32),
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? primary.withValues(alpha: 0.26)
                  : theme.colorScheme.onSurface.withValues(alpha: 0.05),
            ),
          ),
          child: Text(
            '$page',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              color: active
                  ? primary
                  : theme.colorScheme.onSurface.withValues(alpha: 0.72),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewSongSkeletonList extends StatelessWidget {
  const _NewSongSkeletonList();

  @override
  Widget build(BuildContext context) {
    final color = discoverSkeletonColor(context);
    return Container(
      decoration: BoxDecoration(
        color: DiscoverLayout.panelColor(context),
        borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
      ),
      child: Column(
        children: [
          for (var i = 0; i < 10; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 13,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Container(
                          height: 11,
                          width: 120,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
