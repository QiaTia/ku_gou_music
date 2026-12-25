import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/top/top.dart';
import 'package:ku_gou_music/views/home/pc/home/home_recommend_cards.dart'
    show homePlaylistCover;
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';

/// 发现歌单内容
class DiscoverPlaylistContent extends StatefulWidget {
  const DiscoverPlaylistContent({super.key});

  @override
  State<DiscoverPlaylistContent> createState() =>
      _DiscoverPlaylistContentState();
}

class _DiscoverPlaylistContentState extends State<DiscoverPlaylistContent> {
  late final DiscoverPlaylistController controller;
  final ScrollController _scrollController = ScrollController();
  late final DiscoverController _shellController;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DiscoverPlaylistController>()
        ? Get.find<DiscoverPlaylistController>()
        : Get.put(DiscoverPlaylistController(), permanent: true);
    _shellController = Get.find<DiscoverController>();
    _shellController.registerScroll(DiscoverTab.playlist, _scrollController);
  }

  @override
  void dispose() {
    _shellController.unregisterScroll(DiscoverTab.playlist, _scrollController);
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = DiscoverLayout.bottomInset(context);
    final gridDelegate = DiscoverLayout.gridDelegate(context);

    return Obx(() {
      final items = controller.playlists;
      final isInitialLoading = controller.isLoading.value && items.isEmpty;
      final isEmpty = items.isEmpty;

      late final Widget bodySliver;
      if (isInitialLoading) {
        bodySliver = SliverPadding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, bottomInset),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (_, _) => const _SkeletonCard(),
              childCount: 10,
            ),
            gridDelegate: gridDelegate,
          ),
        );
      } else if (controller.isFailed.value && isEmpty) {
        bodySliver = SliverFillRemaining(
          hasScrollBody: false,
          child: DiscoverStateView(
            icon: Icons.cloud_off_rounded,
            title: '获取歌单失败'.tr,
            actionLabel: '重试'.tr,
            onAction: controller.ensurePlaylistData,
          ),
        );
      } else if (isEmpty) {
        bodySliver = SliverFillRemaining(
          hasScrollBody: false,
          child: DiscoverStateView(
            icon: Icons.queue_music_outlined,
            title: '暂无歌单'.tr,
          ),
        );
      } else {
        bodySliver = SliverPadding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, bottomInset),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) =>
                  _PlaylistCard(item: items[index], heroIndex: index),
              childCount: items.length,
            ),
            gridDelegate: gridDelegate,
          ),
        );
      }

      return CustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                const _CategoryBar(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: DiscoverLoadingLine(
                    active: controller.isLoading.value,
                  ),
                ),
              ],
            ),
          ),
          bodySliver,
        ],
      );
    });
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar();

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<DiscoverPlaylistController>();
    final skeletonColor = discoverSkeletonColor(context);

    return DiscoverFilterPanel(
      child: Obx(() {
        if (controller.categories.isEmpty) {
          return Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 110,
                  height: 20,
                  decoration: BoxDecoration(
                    color: skeletonColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: 6,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, _) => Container(
                    width: 76,
                    decoration: BoxDecoration(
                      color: skeletonColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        final selectedMain = controller.selectedMain.value;
        final selectedSub = controller.selectedSub.value;
        final subs = controller.currentSubCategories;
        final currentTag = selectedSub < subs.length
            ? subs[selectedSub].tagName
            : '';

        return Column(
          children: [
            DiscoverFilterLabel(
              icon: Icons.tune_rounded,
              label: '歌单分类'.tr,
              trailing: currentTag.isEmpty
                  ? null
                  : Text(
                      currentTag,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: controller.categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => DiscoverFilterChip(
                  label: controller.categories[index].tagName,
                  active: selectedMain == index,
                  onTap: () => controller.selectMainCategory(index),
                ),
              ),
            ),
            if (subs.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 32,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: subs.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, index) => DiscoverFilterChip(
                    label: subs[index].tagName,
                    active: selectedSub == index,
                    onTap: () => controller.selectSubCategory(index),
                  ),
                ),
              ),
            ],
          ],
        );
      }),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final PlaylistModel item;
  final int heroIndex;

  const _PlaylistCard({required this.item, required this.heroIndex});

  String _formatPlayCount(int? count) {
    if (count == null || count <= 0) return '';
    if (count >= 100000000) {
      return '${(count / 100000000).toStringAsFixed(1)}亿'.tr;
    }
    if (count >= 10000) {
      return '${(count / 10000).toStringAsFixed(1)}万'.tr;
    }
    return '$count';
  }

  @override
  Widget build(BuildContext context) {
    final name = (item.specialname ?? '').trim();
    final intro = (item.intro ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final subtitle = intro.isNotEmpty ? intro : (item.nickname ?? '');
    final cover = homePlaylistCover(item, size: 400);
    final gid = item.globalCollectionId ?? '';
    final specialid = item.specialid ?? 0;
    final detailId = gid.isNotEmpty
        ? gid
        : (specialid > 0 ? specialid.toString() : '');
    // 独立 Hero tag 并透传给详情页，避免与保活中的首页同 ID 卡片冲突
    final heroTag = detailId.isEmpty
        ? null
        : 'discover_playlist_${detailId}_$heroIndex';

    return DiscoverMediaCard(
      imageUrl: cover,
      title: name,
      subtitle: subtitle,
      badgeText: _formatPlayCount(item.playCount),
      heroTag: heroTag,
      onTap: detailId.isEmpty
          ? null
          : () => Get.toNamed(
              '/playlist/detail',
              arguments: {
                'id': detailId,
                'name': name,
                'pic': cover,
                'heroTag': heroTag ?? '',
              },
            ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    final color = discoverSkeletonColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(DiscoverLayout.cardRadius),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Container(height: 14, width: double.infinity, color: color),
        const SizedBox(height: 6),
        Container(height: 11, width: 90, color: color),
      ],
    );
  }
}
