import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/discover/discover.dart';
import 'package:ku_gou_music/models/search/search_album_info.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
import 'package:ku_gou_music/views/search/search.dart'
    show showSearchAlbumDialog;

/// 新碟上架内容
class DiscoverNewAlbumContent extends StatefulWidget {
  const DiscoverNewAlbumContent({super.key});

  @override
  State<DiscoverNewAlbumContent> createState() =>
      _DiscoverNewAlbumContentState();
}

class _DiscoverNewAlbumContentState extends State<DiscoverNewAlbumContent> {
  late final DiscoverNewAlbumController controller;
  final ScrollController _scrollController = ScrollController();
  late final DiscoverController _shellController;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<DiscoverNewAlbumController>()
        ? Get.find<DiscoverNewAlbumController>()
        : Get.put(DiscoverNewAlbumController(), permanent: true);
    _shellController = Get.find<DiscoverController>();
    _shellController.registerScroll(DiscoverTab.newAlbum, _scrollController);
  }

  @override
  void dispose() {
    _shellController.unregisterScroll(DiscoverTab.newAlbum, _scrollController);
    _scrollController.dispose();
    super.dispose();
  }

  void _openAlbum(DiscoverAlbum album) {
    showSearchAlbumDialog(
      context,
      SearchAlbumInfo(
        albumId: album.albumid,
        albumName: album.albumname,
        singer: album.singername,
        img: album.imgurl,
        songCount: album.songcount,
        publishTime: album.publishtime,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = DiscoverLayout.bottomInset(context);
    final gridDelegate = DiscoverLayout.gridDelegate(context);

    return Obx(() {
      final albums = controller.albums;
      final isInitialLoading = controller.isLoading.value && albums.isEmpty;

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
      } else if (albums.isEmpty) {
        bodySliver = SliverFillRemaining(
          hasScrollBody: false,
          child: DiscoverStateView(
            icon: Icons.album_outlined,
            title: controller.isFailed.value ? '获取新碟失败'.tr : '暂无新碟'.tr,
            actionLabel: controller.isFailed.value ? '重试'.tr : null,
            onAction: controller.isFailed.value
                ? controller.fetchNewAlbums
                : null,
          ),
        );
      } else {
        bodySliver = SliverPadding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, bottomInset),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) => _AlbumCard(
                album: albums[index],
                onTap: () => _openAlbum(albums[index]),
              ),
              childCount: albums.length,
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
                const _AlbumTypeBar(),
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

class _AlbumTypeBar extends StatelessWidget {
  const _AlbumTypeBar();

  static List<(String, String)> get _types => [
    ('', '推荐'.tr),
    ('1', '华语'.tr),
    ('2', '欧美'.tr),
    ('3', '日本'.tr),
    ('4', '韩国'.tr),
  ];

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<DiscoverNewAlbumController>();

    return DiscoverFilterPanel(
      child: Obx(() {
        final selectedType = controller.selectedType.value;
        return Column(
          children: [
            DiscoverFilterLabel(icon: Icons.album_rounded, label: '发行地区'.tr),
            const SizedBox(height: 8),
            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _types.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final (value, label) = _types[index];
                  return DiscoverFilterChip(
                    label: label,
                    active: selectedType == value,
                    onTap: () => controller.selectAlbumType(value),
                  );
                },
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _AlbumCard extends StatelessWidget {
  final DiscoverAlbum album;
  final VoidCallback onTap;

  const _AlbumCard({required this.album, required this.onTap});

  String? _songCountText(int count) {
    if (count <= 0) return null;
    return '@count首'.trParams({'count': '$count'});
  }

  @override
  Widget build(BuildContext context) {
    final date = album.publishtime.split(' ').first.trim();
    final subtitle = [
      album.singername,
      if (date.isNotEmpty) date,
    ].where((e) => e.isNotEmpty).join(' · ');

    return Tooltip(
      message: '查看专辑曲目'.tr,
      child: DiscoverMediaCard(
        imageUrl: album.imgurl,
        title: album.albumname,
        subtitle: subtitle,
        badgeText: _songCountText(album.songcount),
        badgeIcon: null,
        icon: Icons.album_rounded,
        onTap: onTap,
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
        Container(
          height: 14,
          width: double.infinity,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 11,
          width: 90,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ],
    );
  }
}
