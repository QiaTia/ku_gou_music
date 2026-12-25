import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/search/search.dart' as search_api;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/search/search_album_info.dart';
import 'package:ku_gou_music/models/search/search_author_info.dart';
import 'package:ku_gou_music/models/search/search_complex_response.dart';
import 'package:ku_gou_music/models/search/search_mv_info.dart';
import 'package:ku_gou_music/models/search/search_song_info.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';
import 'search.controller.dart' as search_ctrl;

part 'search_widgets.dart';

/// 歌单详情接口 `/pubsongs/v2/get_other_list_file_nofilt` 的 `global_collection_id`
/// 只接受「全局收藏ID」（gid，形如 `collection_3_2132029040_287_0`）；
/// 传数字 specialid 会返回 error_code=20010，详情页将拿不到任何歌曲。
String _specialDetailId({required String gid, required int specialId}) {
  if (gid.isNotEmpty) return gid;
  return specialId > 0 ? specialId.toString() : '';
}

/// 将搜索返回的单曲信息转换为播放器使用的歌曲结构
SongItemStruct _searchSongToItem(SearchSongInfo song) {
  return SongItemStruct(
    hash: song.fileHash,
    name: song.displaySongName,
    audio_id: song.id,
    cover: song.image.isEmpty ? '' : getImageUri(song.image),
    mvhash: song.mvHash,
    // SearchSongInfo.duration 单位为秒，播放器统一用毫秒
    timelen: song.duration * 1000,
    origin_name: '${song.displayArtistName} - ${song.displaySongName}',
    privilege: song.privilege,
    author: song.displayArtistName,
    is_hq: song.hqFileHash.isNotEmpty,
    is_sq: song.sqFileHash.isNotEmpty,
    album: stripHtmlTags(song.albumName),
  );
}

String _formatCount(int value) {
  if (value >= 100000000) {
    return '${(value / 100000000).toStringAsFixed(1)}亿'.tr;
  }
  if (value >= 10000) {
    return '${(value / 10000).toStringAsFixed(1)}万'.tr;
  }
  return '$value';
}

String _formatCountText(String raw) {
  final parsed = int.tryParse(raw);
  if (parsed != null) return _formatCount(parsed);
  return raw;
}

void _showTipSnackBar(BuildContext context, String message) {
  final scheme = Theme.of(context).colorScheme;
  Get.snackbar(
    '提示'.tr,
    message,
    snackPosition: SnackPosition.BOTTOM,
    duration: const Duration(seconds: 2),
    backgroundColor: scheme.inverseSurface.withValues(alpha: 0.95),
    colorText: scheme.onInverseSurface,
  );
}

Future<void> _playAllSongs(
  BuildContext context,
  List<SearchSongInfo> songs,
) async {
  if (songs.isEmpty) return;
  final music = Get.find<MusicController>();
  try {
    await music.loadPlaylistMusic(songs.map(_searchSongToItem).toList());
    final ok = await music.playSong(0);
    if (!ok && context.mounted) {
      _showTipSnackBar(
        context,
        music.audioService.lastUrlError ?? '暂时无法播放该歌曲'.tr,
      );
    }
  } catch (_) {
    if (context.mounted) {
      _showTipSnackBar(context, '暂时无法播放该歌曲'.tr);
    }
  }
}

class SearchPage extends StatefulWidget {
  final String? initialKeyword;

  const SearchPage({super.key, this.initialKeyword});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final search_ctrl.SearchController controller =
      search_ctrl.SearchController();

  @override
  void initState() {
    super.initState();
    // 仅在进入页面时触发一次搜索，避免 build 阶段重复发起请求
    final keyword = widget.initialKeyword?.trim() ?? '';
    if (keyword.isNotEmpty) {
      controller.search(keyword);
    }
  }

  @override
  void dispose() {
    controller.onClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNarrow = MediaQuery.sizeOf(context).width < 640;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: TitleBar(
        actions: const [],
        showBackButton: true,
        onBack: () => Get.back(),
        searchField: Obx(
          () => TitleSearchField(
            hintText: '搜索歌曲、歌手、歌单...'.tr,
            initialKeyword: controller.keyword.value.isEmpty
                ? (widget.initialKeyword ?? '')
                : controller.keyword.value,
            width: isNarrow ? 220 : 420,
            onSubmitted: (kw) {
              FocusManager.instance.primaryFocus?.unfocus();
              controller.search(kw);
            },
          ),
        ),
      ),
      body: Obx(() {
        if (controller.keyword.value.isEmpty) {
          return _buildEmptyWidget();
        }
        if (controller.isFailed.value) {
          return _buildErrorWidget();
        }
        return _buildTabContent();
      }),
    );
  }

  // ==================== 顶栏 Tab ====================

  SliverPersistentHeader _pinnedTabBar() {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _TabBarSliverDelegate(child: _buildTabBar()),
    );
  }

  Widget _buildTabBar() {
    final scheme = Theme.of(context).colorScheme;
    final tabs = search_ctrl.SearchController.tabs;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final label = tabs[index]['label']!;
          return Obx(() {
            final selected = controller.selectedTabIndex.value == index;
            return Material(
              color: selected
                  ? scheme.primary
                  : scheme.onSurface.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => controller.selectTab(index),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: selected
                            ? scheme.onPrimary
                            : scheme.onSurface.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                ),
              ),
            );
          });
        },
      ),
    );
  }

  // ==================== 空态 / 历史 / 错误 ====================

  Widget _buildEmptyWidget() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);

    return Obx(() {
      final history = controller.searchHistory;
      return CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.search_rounded,
                          size: 36,
                          color: scheme.primary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        '输入关键词开始搜索'.tr,
                        style: TextStyle(fontSize: 15, color: secondary),
                      ),
                      if (history.isNotEmpty) ...[
                        const SizedBox(height: 36),
                        Row(
                          children: [
                            Text(
                              '搜索历史'.tr,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface,
                              ),
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: controller.clearHistory,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 17,
                                color: secondary,
                              ),
                              label: Text(
                                '清空'.tr,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final item in history)
                                _HistoryChip(
                                  label: item,
                                  onTap: () => controller.search(item),
                                  onRemove: () =>
                                      controller.removeHistory(item),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildErrorWidget() {
    final scheme = Theme.of(context).colorScheme;
    return CustomScrollView(
      slivers: [
        _pinnedTabBar(),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 52,
                color: scheme.onSurface.withValues(alpha: 0.4),
              ),
              const SizedBox(height: 14),
              Text(
                '搜索失败'.tr,
                style: TextStyle(fontSize: 16, color: scheme.onSurface),
              ),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: () {
                  final index = controller.selectedTabIndex.value;
                  if (index > 0) {
                    controller.searchByType(
                      search_ctrl.SearchController.tabs[index]['key']!,
                    );
                  } else {
                    controller.search(controller.keyword.value);
                  }
                },
                child: Text('重试'.tr),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNoDataSliver(String message) {
    final scheme = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.music_off_rounded,
              size: 44,
              color: scheme.onSurface.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: TextStyle(
                fontSize: 14,
                color: scheme.onSurface.withValues(alpha: 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _skeletonSlivers() {
    final scheme = Theme.of(context).colorScheme;
    final blockColor = scheme.onSurface.withValues(alpha: 0.06);
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: blockColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 160,
                          height: 14,
                          decoration: BoxDecoration(
                            color: blockColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: 96,
                          height: 12,
                          decoration: BoxDecoration(
                            color: blockColor,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }, childCount: 8),
        ),
      ),
    ];
  }

  // ==================== 分类页框架与分页 ====================

  Widget _buildTabContent() {
    return Obx(() {
      switch (controller.selectedTabIndex.value) {
        case 0:
          return _buildComplexTab();
        case 1:
          return _buildSongTab();
        case 2:
          return _buildSpecialTab();
        case 3:
          return _buildAlbumTab();
        case 4:
          return _buildMvTab();
        case 5:
          return _buildAuthorTab();
        default:
          return const SizedBox.shrink();
      }
    });
  }

  Widget _buildCategoryScaffold({
    required String type,
    required List<Widget> Function(BuildContext context) bodySliversBuilder,
  }) {
    return Obx(() {
      final loading =
          !controller.hasTypeResult(type) ||
          (controller.isLoading.value && controller.loadedCount(type) == 0);
      final isEmpty = !loading && controller.loadedCount(type) == 0;

      return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if ((notification is ScrollUpdateNotification ||
                  notification is ScrollEndNotification) &&
              notification.metrics.extentAfter < 300) {
            controller.loadMore(type);
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
            _pinnedTabBar(),
            if (loading) ..._skeletonSlivers(),
            if (isEmpty) _buildNoDataSliver('暂无结果'.tr),
            if (!loading && !isEmpty) ...bodySliversBuilder(context),
            if (!loading && !isEmpty) _paginationFooterSliver(type),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + 24,
              ),
            ),
          ],
        ),
      );
    });
  }

  SliverToBoxAdapter _paginationFooterSliver(String type) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Obx(() {
            if (controller.isLoadingMore.value) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text('正在加载更多...'.tr),
                ],
              );
            }
            if (controller.hasMore(type)) {
              return TextButton(
                onPressed: () => controller.loadMore(type),
                child: Text('加载更多'.tr),
              );
            }
            final scheme = Theme.of(context).colorScheme;
            return Text(
              '已加载全部'.tr,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurface.withValues(alpha: 0.45),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _gridSectionSliver<T>(
    List<T> items, {
    required int minCrossAxisExtent,
    required int minColumns,
    required int maxColumns,
    required double crossSpacing,
    required double mainAxisSpacing,
    required double Function(double cellWidth) extentForWidth,
    required Widget Function(T item) itemBuilder,
  }) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(0.0, constraints.crossAxisExtent - 32);
        final crossAxisCount = (width / minCrossAxisExtent).floor().clamp(
          minColumns,
          maxColumns,
        );
        final cellWidth =
            (width - crossSpacing * (crossAxisCount - 1)) / crossAxisCount;
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: mainAxisSpacing,
              crossAxisSpacing: crossSpacing,
              mainAxisExtent: extentForWidth(cellWidth),
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => itemBuilder(items[index]),
              childCount: items.length,
            ),
          ),
        );
      },
    );
  }

  // ==================== 综合 Tab ====================

  Widget _buildComplexTab() {
    return Obx(() {
      final result = controller.complexResult.value;
      if (result == null) {
        return CustomScrollView(
          slivers: [_pinnedTabBar(), ..._skeletonSlivers()],
        );
      }

      final songGroup = _findGroup(result, 'song');
      final albumGroup = _findGroup(result, 'album');
      final specialGroup = _findGroup(result, 'collect');
      final mvGroup = _findGroup(result, 'mv');
      final authorGroup = _findGroup(result, 'author');

      final hasAny =
          (songGroup?.songList.isNotEmpty ?? false) ||
          (albumGroup?.albumList.isNotEmpty ?? false) ||
          (specialGroup?.collectList.isNotEmpty ?? false) ||
          (mvGroup?.mvList.isNotEmpty ?? false) ||
          (authorGroup?.authorList.isNotEmpty ?? false);

      return CustomScrollView(
        slivers: [
          _pinnedTabBar(),
          if (!hasAny)
            _buildNoDataSliver('未找到相关搜索结果，换个关键词试试吧'.tr)
          else ...[
            if (authorGroup != null && authorGroup.authorList.isNotEmpty)
              SliverToBoxAdapter(child: _buildAuthorSection(authorGroup)),
            if (songGroup != null && songGroup.songList.isNotEmpty)
              SliverToBoxAdapter(child: _buildSongSection(songGroup)),
            if (albumGroup != null && albumGroup.albumList.isNotEmpty)
              SliverToBoxAdapter(child: _buildAlbumSection(albumGroup)),
            if (specialGroup != null && specialGroup.collectList.isNotEmpty)
              SliverToBoxAdapter(child: _buildSpecialSection(specialGroup)),
            if (mvGroup != null && mvGroup.mvList.isNotEmpty)
              SliverToBoxAdapter(child: _buildMvSection(mvGroup)),
            SliverToBoxAdapter(
              child: SizedBox(
                height: MediaQuery.paddingOf(context).bottom + 32,
              ),
            ),
          ],
        ],
      );
    });
  }

  SearchComplexGroup? _findGroup(SearchComplexResponse response, String type) {
    try {
      return response.lists.firstWhere((g) => g.type == type);
    } catch (_) {
      return null;
    }
  }

  Widget _buildSectionHeader(
    String title,
    int count,
    VoidCallback onTapMore, {
    VoidCallback? onPlayAll,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 12, 10),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const Spacer(),
          if (onPlayAll != null)
            TextButton.icon(
              onPressed: onPlayAll,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: scheme.primary,
              ),
              icon: const Icon(Icons.play_circle_outline_rounded, size: 19),
              label: Text('播放全部'.tr, style: const TextStyle(fontSize: 13)),
            ),
          if (onPlayAll != null) const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTapMore,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '查看更多($count)'.tr,
                    style: TextStyle(fontSize: 13, color: secondary),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 18, color: secondary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAuthorSection(SearchComplexGroup authorGroup) {
    // 优先展示实名认证歌手（IsReal == 1），后援会/电台等非歌手账号排后
    final raw = authorGroup.authorList;
    final authors = [
      ...raw.where((a) => a.isReal == 1),
      ...raw.where((a) => a.isReal != 1),
    ].take(10).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          '歌手'.tr,
          authorGroup.total,
          () => controller.selectTab(5),
        ),
        SizedBox(
          height: 154,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: authors.length,
            itemBuilder: (context, index) =>
                _AuthorCard(author: authors[index]),
          ),
        ),
      ],
    );
  }

  Widget _buildSongSection(SearchComplexGroup songGroup) {
    final songs = songGroup.songList;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          '单曲'.tr,
          songGroup.total,
          () => controller.selectTab(1),
          onPlayAll: () => _playAllSongs(context, songs),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 920) {
                final shown = songs.take(6).toList();
                return GridView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: shown.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisExtent: 68,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 4,
                  ),
                  itemBuilder: (context, index) =>
                      _SongListItem(song: shown[index], compact: true),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final song in songs.take(5))
                    _SongListItem(song: song, compact: true),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAlbumSection(SearchComplexGroup albumGroup) {
    final albums = albumGroup.albumList.take(12).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          '专辑'.tr,
          albumGroup.total,
          () => controller.selectTab(3),
        ),
        SizedBox(
          height: 226,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: albums.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 14),
              child: SizedBox(
                width: 162,
                child: _AlbumCard(album: albums[index]),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpecialSection(SearchComplexGroup specialGroup) {
    final collects = specialGroup.collectList.take(12).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          '歌单'.tr,
          specialGroup.total,
          () => controller.selectTab(2),
        ),
        SizedBox(
          height: 232,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: collects.length,
            itemBuilder: (context, index) {
              final collect = collects[index];
              return Padding(
                padding: const EdgeInsets.only(right: 14),
                child: SizedBox(
                  width: 164,
                  child: _SpecialCard(
                    id: _specialDetailId(
                      gid: collect.gid,
                      specialId: collect.specialId,
                    ),
                    name: stripHtmlTags(collect.specialName),
                    img: collect.img,
                    songCount: collect.songCount,
                    nickname: collect.nickname,
                    playCount: _formatCountText(collect.playCount),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMvSection(SearchComplexGroup mvGroup) {
    final mvs = mvGroup.mvList.take(12).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('MV', mvGroup.total, () => controller.selectTab(4)),
        SizedBox(
          height: 200,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: mvs.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 14),
              child: SizedBox(width: 216, child: _MvCard(mv: mvs[index])),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 分类 Tab ====================

  Widget _buildSongTab() {
    return _buildCategoryScaffold(
      type: 'song',
      bodySliversBuilder: (context) {
        final songs = controller.songResult.value?.lists ?? const [];
        final total = controller.totalCount('song');
        final scheme = Theme.of(context).colorScheme;
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Text(
                    '共 $total 首'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () => _playAllSongs(context, songs),
                    icon: const Icon(Icons.play_arrow_rounded, size: 20),
                    label: Text('播放全部'.tr),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => _SongListItem(
                  song: songs[index],
                  index: index + 1,
                  showIndex: true,
                ),
                childCount: songs.length,
              ),
            ),
          ),
        ];
      },
    );
  }

  Widget _buildSpecialTab() {
    return _buildCategoryScaffold(
      type: 'special',
      bodySliversBuilder: (context) {
        final specials = controller.specialResult.value?.lists ?? const [];
        return [
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          _gridSectionSliver(
            specials,
            minCrossAxisExtent: 190,
            minColumns: 2,
            maxColumns: 6,
            crossSpacing: 14,
            mainAxisSpacing: 20,
            extentForWidth: (w) => w + 62,
            itemBuilder: (special) => _SpecialCard(
              id: _specialDetailId(
                gid: special.gid,
                specialId: special.specialId,
              ),
              name: special.displaySpecialName,
              img: special.img,
              songCount: special.songCount,
              nickname: special.nickname,
              playCount: _formatCount(special.playCount),
            ),
          ),
        ];
      },
    );
  }

  Widget _buildAlbumTab() {
    return _buildCategoryScaffold(
      type: 'album',
      bodySliversBuilder: (context) {
        final albums = controller.albumResult.value?.lists ?? const [];
        return [
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          _gridSectionSliver(
            albums,
            minCrossAxisExtent: 180,
            minColumns: 2,
            maxColumns: 6,
            crossSpacing: 14,
            mainAxisSpacing: 20,
            extentForWidth: (w) => w + 62,
            itemBuilder: (album) => _AlbumCard(album: album),
          ),
        ];
      },
    );
  }

  Widget _buildMvTab() {
    return _buildCategoryScaffold(
      type: 'mv',
      bodySliversBuilder: (context) {
        final mvs = controller.mvResult.value?.lists ?? const [];
        return [
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          _gridSectionSliver(
            mvs,
            minCrossAxisExtent: 270,
            minColumns: 1,
            maxColumns: 4,
            crossSpacing: 16,
            mainAxisSpacing: 20,
            extentForWidth: (w) => w * 9 / 16 + 62,
            itemBuilder: (mv) => _MvCard(mv: mv),
          ),
        ];
      },
    );
  }

  Widget _buildAuthorTab() {
    return _buildCategoryScaffold(
      type: 'author',
      bodySliversBuilder: (context) {
        final authors = controller.authorResult.value?.lists ?? const [];
        return [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          _gridSectionSliver(
            authors,
            minCrossAxisExtent: 460,
            minColumns: 1,
            maxColumns: 2,
            crossSpacing: 16,
            mainAxisSpacing: 4,
            extentForWidth: (_) => 82,
            itemBuilder: (author) => _AuthorListItem(author: author),
          ),
        ];
      },
    );
  }
}

// ==================== Sliver 吸顶 Tab 栏委托 ====================

class _TabBarSliverDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;

  _TabBarSliverDelegate({required this.child});

  @override
  double get minExtent => 48;

  @override
  double get maxExtent => 48;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      elevation: overlapsContent ? 2 : 0,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      color: Theme.of(context).scaffoldBackgroundColor,
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarSliverDelegate oldDelegate) {
    return true;
  }
}
