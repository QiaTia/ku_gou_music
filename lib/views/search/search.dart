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
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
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
    // 直接构造 controller（不经 Get.put），需显式触发 onInit 加载持久化搜索历史
    controller.onInit();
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

  static double sidePadding(BuildContext context) =>
      DiscoverLayout.isCompact(context) ? 14.0 : 24.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: Obx(() {
                if (controller.keyword.value.isEmpty) {
                  return _buildEmptyWidget();
                }
                if (controller.isFailed.value) {
                  return _buildErrorWidget();
                }
                return _buildTabContent();
              }),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== 顶栏与分类 Tab ====================

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = DiscoverLayout.isCompact(context);
    final side = sidePadding(context);
    final onSurface = theme.colorScheme.onSurface;

    return Obx(() {
      final keyword = controller.keyword.value;
      return Container(
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(color: onSurface.withValues(alpha: 0.06)),
          ),
        ),
        padding: EdgeInsets.fromLTRB(
          side,
          isCompact ? 10 : 14,
          side,
          isCompact ? 10 : 12,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 40,
              child: Row(
                children: [
                  IconButton(
                    key: const ValueKey('searchPageBackButton'),
                    onPressed: () => Get.back(),
                    tooltip: '返回'.tr,
                    padding: EdgeInsets.zero,
                    iconSize: 20,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                    style: IconButton.styleFrom(
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    splashRadius: 18,
                    icon: Icon(
                      Icons.arrow_back,
                      color: onSurface.withValues(alpha: 0.85),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TitleSearchField(
                      key: const ValueKey('searchPageInput'),
                      hintText: '搜索歌曲、歌手、歌单...'.tr,
                      initialKeyword: keyword,
                      width: double.infinity,
                      onChanged: (value) {
                        if (value.trim().isEmpty &&
                            controller.keyword.value.isNotEmpty) {
                          controller.reset();
                        }
                      },
                      onSubmitted: (kw) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        controller.search(kw);
                      },
                    ),
                  ),
                  const SizedBox(width: 4),
                  DiscoverHeaderActionButton(
                    icon: Icons.settings_outlined,
                    tooltip: '设置'.tr,
                    size: 40,
                    iconSize: 20,
                    onTap: () => Get.toNamed('/settings'),
                  ),
                ],
              ),
            ),
            if (keyword.isNotEmpty) ...[
              const SizedBox(height: 10),
              _SearchCategoryBar(controller: controller),
            ],
          ],
        ),
      );
    });
  }

  // ==================== 空态 / 历史 / 错误 ====================

  Widget _buildEmptyWidget() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);
    final side = sidePadding(context);

    return Obx(() {
      final history = controller.searchHistory.toList();
      return CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 18, side, 36),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Container(
                    padding: EdgeInsets.all(
                      DiscoverLayout.isCompact(context) ? 16 : 24,
                    ),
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
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.search_rounded,
                              size: 30,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '输入关键词开始搜索'.tr,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                        if (history.isNotEmpty) ...[
                          const SizedBox(height: 24),
                          Divider(
                            height: 1,
                            color: scheme.onSurface.withValues(alpha: 0.06),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Text(
                                '搜索历史'.tr,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface.withValues(
                                    alpha: 0.88,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              TextButton.icon(
                                onPressed: controller.clearHistory,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: secondary,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: secondary,
                                ),
                                label: Text(
                                  '清空'.tr,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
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
                        ],
                      ],
                    ),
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
    final side = sidePadding(context);
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 32),
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              height: 320,
              child: DiscoverStateView(
                icon: Icons.cloud_off_rounded,
                title: '搜索失败'.tr,
                actionLabel: '重试'.tr,
                onAction: () {
                  final index = controller.selectedTabIndex.value;
                  if (index > 0) {
                    controller.searchByType(
                      search_ctrl.SearchController.tabs[index]['key']!,
                    );
                  } else {
                    controller.search(controller.keyword.value);
                  }
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNoDataSliver(String message) {
    final side = sidePadding(context);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: side),
      sliver: SliverToBoxAdapter(
        child: SizedBox(
          height: 280,
          child: DiscoverStateView(
            icon: Icons.search_off_rounded,
            title: message,
          ),
        ),
      ),
    );
  }

  List<Widget> _skeletonSlivers() {
    final blockColor = discoverSkeletonColor(context);
    final side = sidePadding(context);
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 14, side, 0),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: DiscoverLayout.panelColor(context),
                borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
                border: Border.fromBorderSide(
                  DiscoverLayout.panelBorder(context),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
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
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: 0.55,
                          child: Container(
                            height: 13,
                            decoration: BoxDecoration(
                              color: blockColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 9),
                        FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: 0.32,
                          child: Container(
                            height: 11,
                            decoration: BoxDecoration(
                              color: blockColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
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
    final bottomSpace = MediaQuery.paddingOf(context).bottom + 32;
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
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (loading) ..._skeletonSlivers(),
            if (isEmpty) _buildNoDataSliver('暂无结果'.tr),
            if (!loading && !isEmpty) ...bodySliversBuilder(context),
            if (!loading && !isEmpty) _paginationFooterSliver(type),
            SliverToBoxAdapter(child: SizedBox(height: bottomSpace)),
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
    final side = sidePadding(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(0.0, constraints.crossAxisExtent - side * 2);
        final crossAxisCount = (width / minCrossAxisExtent).floor().clamp(
          minColumns,
          maxColumns,
        );
        final cellWidth =
            (width - crossSpacing * (crossAxisCount - 1)) / crossAxisCount;
        return SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 0),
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
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [..._skeletonSlivers()],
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
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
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
                height: MediaQuery.paddingOf(context).bottom + 36,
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
    final side = sidePadding(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 20, side - 6, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface.withValues(alpha: 0.9),
              ),
            ),
          ),
          if (onPlayAll != null)
            TextButton.icon(
              onPressed: onPlayAll,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: scheme.primary,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: Text('播放全部'.tr, style: const TextStyle(fontSize: 12.5)),
            ),
          if (onPlayAll != null) const SizedBox(width: 4),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onTapMore,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '查看更多(@count)'.trParams({'count': '$count'}),
                    style: TextStyle(fontSize: 12.5, color: secondary),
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
            padding: EdgeInsets.symmetric(horizontal: sidePadding(context)),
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
          padding: EdgeInsets.symmetric(horizontal: sidePadding(context) - 8),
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
          height: 240,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: sidePadding(context)),
            itemCount: albums.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SizedBox(
                width: 166,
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
          height: 240,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: sidePadding(context)),
            itemCount: collects.length,
            itemBuilder: (context, index) {
              final collect = collects[index];
              return Padding(
                padding: const EdgeInsets.only(right: 12),
                child: SizedBox(
                  width: 166,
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
            padding: EdgeInsets.symmetric(horizontal: sidePadding(context)),
            itemCount: mvs.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SizedBox(width: 216, child: _MvCard(mv: mvs[index])),
            ),
          ),
        ),
      ],
    );
  }

  // ==================== 分类 Tab ====================

  Widget _buildSongTab() {
    final side = sidePadding(context);
    return _buildCategoryScaffold(
      type: 'song',
      bodySliversBuilder: (context) {
        final songs = controller.songResult.value?.lists ?? const [];
        final total = controller.totalCount('song');
        final scheme = Theme.of(context).colorScheme;
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                0,
                12,
                0,
                10,
              ).add(EdgeInsets.symmetric(horizontal: side)),
              child: Row(
                children: [
                  Text(
                    '共 @count 首'.trParams({'count': '$total'}),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface.withValues(alpha: 0.58),
                    ),
                  ),
                  const Spacer(),
                  FilledButton.tonalIcon(
                    onPressed: () => _playAllSongs(context, songs),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: Text(
                      '播放全部'.tr,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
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
    final side = sidePadding(context);
    return _buildCategoryScaffold(
      type: 'special',
      bodySliversBuilder: (context) {
        final specials = controller.specialResult.value?.lists ?? const [];
        return [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 0),
            sliver: SliverGrid(
              gridDelegate: DiscoverLayout.gridDelegate(context),
              delegate: SliverChildBuilderDelegate((context, index) {
                final special = specials[index];
                return _SpecialCard(
                  id: _specialDetailId(
                    gid: special.gid,
                    specialId: special.specialId,
                  ),
                  name: special.displaySpecialName,
                  img: special.img,
                  songCount: special.songCount,
                  nickname: special.nickname,
                  playCount: _formatCount(special.playCount),
                );
              }, childCount: specials.length),
            ),
          ),
        ];
      },
    );
  }

  Widget _buildAlbumTab() {
    final side = sidePadding(context);
    return _buildCategoryScaffold(
      type: 'album',
      bodySliversBuilder: (context) {
        final albums = controller.albumResult.value?.lists ?? const [];
        return [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 0),
            sliver: SliverGrid(
              gridDelegate: DiscoverLayout.gridDelegate(context),
              delegate: SliverChildBuilderDelegate((context, index) {
                return _AlbumCard(album: albums[index]);
              }, childCount: albums.length),
            ),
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
          _gridSectionSliver(
            mvs,
            minCrossAxisExtent: 270,
            minColumns: 1,
            maxColumns: 4,
            crossSpacing: 16,
            mainAxisSpacing: 18,
            extentForWidth: (w) => w * 9 / 16 + 66,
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
          _gridSectionSliver(
            authors,
            minCrossAxisExtent: 460,
            minColumns: 1,
            maxColumns: 2,
            crossSpacing: 12,
            mainAxisSpacing: 10,
            extentForWidth: (_) => 84,
            itemBuilder: (author) => _AuthorListItem(author: author),
          ),
        ];
      },
    );
  }
}

/// 搜索分类分段 Tab：6 个分类等宽铺满一行，窄屏也全部完整可见、无需横向滑动
class _SearchCategoryBar extends StatelessWidget {
  final search_ctrl.SearchController controller;

  const _SearchCategoryBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final tabs = search_ctrl.SearchController.tabs;
      final activeIndex = controller.selectedTabIndex.value.clamp(
        0,
        tabs.length - 1,
      );

      return Container(
        height: 40,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: theme.colorScheme.onSurface.withValues(
            alpha: isDark ? 0.06 : 0.045,
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.05),
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / tabs.length;
            final itemHeight = constraints.maxHeight;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  left: activeIndex * itemWidth,
                  top: 0,
                  child: SizedBox(
                    width: itemWidth,
                    height: itemHeight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2B2E36)
                              : theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(9),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.2 : 0.06,
                              ),
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final (index, tab) in tabs.indexed)
                      Expanded(
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: ValueKey<String>('searchTab_$index'),
                            borderRadius: BorderRadius.circular(9),
                            onTap: () => controller.selectTab(index),
                            child: SizedBox(
                              height: itemHeight,
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                  ),
                                  child: Text(
                                    tab['label']!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    softWrap: false,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: index == activeIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: index == activeIndex
                                          ? primary
                                          : theme.colorScheme.onSurface
                                                .withValues(alpha: 0.65),
                                    ),
                                  ),
                                ),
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
    });
  }
}
