import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/models/search/search_album_info.dart';
import 'package:ku_gou_music/models/user/vip_info.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/my/playlist.controller.dart';
import 'package:ku_gou_music/views/search/search.dart'
    show showSearchAlbumDialog;

/// 「我的」页面（对应 MoeKoeMusic 的 Library.vue）
///
/// 与发现页 / 最近播放统一视觉规范：
/// - 统一大标题页头 + 主题色渐变资料面板（替代原深棕 SliverAppBar 与跨页返回按钮）
/// - 「我喜欢听」紧凑自适应卡片网格，支持播放全部与可恢复的折叠/展开
/// - 吸顶分类胶囊 + 单一 CustomScrollView 网格，全部页面共用一个纵向滚动区
class MyScreen extends StatefulWidget {
  const MyScreen({super.key});

  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> {
  late final MyPlaylistController controller;
  late final bool _ownsController;
  final RxBool _showAllListen = false.obs;
  Worker? _routeWorker;

  @override
  void initState() {
    super.initState();
    _ownsController = !Get.isRegistered<MyPlaylistController>();
    controller = _ownsController
        ? Get.put(MyPlaylistController())
        : Get.find<MyPlaylistController>();
    if (!_ownsController) controller.ensureFreshOnEnter();

    if (Get.isRegistered<LocalRouterController>()) {
      final router = Get.find<LocalRouterController>();
      _routeWorker = ever<String>(router.currentRouteRx, (route) {
        if (route == '/my') controller.ensureFreshOnEnter();
      });
    }
  }

  @override
  void dispose() {
    _routeWorker?.dispose();
    if (_ownsController && Get.isRegistered<MyPlaylistController>()) {
      Get.delete<MyPlaylistController>();
    }
    super.dispose();
  }

  Future<void> _openLogin() async {
    await Get.toNamed('/login');
    if (userInstance.token.isNotEmpty) {
      await controller.refreshData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: Obx(() {
          // 读取 userInfo 使登录/登出/资料刷新时自动重算登录态展示
          final info = controller.userInfo.value;
          final loggedIn = userInstance.token.isNotEmpty;
          final side = DiscoverLayout.isCompact(context) ? 14.0 : 24.0;

          if (!loggedIn) {
            return Column(
              children: [
                _MyTopBar(controller: controller, subtitle: '登录后同步你的个人音乐资产'.tr),
                Expanded(
                  child: DiscoverStateView(
                    icon: Icons.person_outline_rounded,
                    title: '登录后查看我的音乐'.tr,
                    message: '同步你创建的歌单、收藏的专辑、关注歌手与听歌足迹'.tr,
                    actionLabel: '立即登录'.tr,
                    actionIcon: Icons.login_rounded,
                    onAction: _openLogin,
                  ),
                ),
              ],
            );
          }

          return RefreshIndicator(
            onRefresh: controller.refreshData,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _MyTopBar(
                    controller: controller,
                    subtitle:
                        info?.nickname != null && info!.nickname.isNotEmpty
                        ? '欢迎回来，@name'.trParams({'name': info.nickname})
                        : '管理你的歌单、专辑与关注'.tr,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _ProfilePanel(controller: controller),
                ),
                _buildListenSectionSliver(context, side),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _CategoryTabsDelegate(
                    controller: controller,
                    sidePadding: side,
                    height: DiscoverLayout.isCompact(context) ? 52 : 56,
                  ),
                ),
                _buildCategoryContentSliver(context, side),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildListenSectionSliver(BuildContext context, double side) {
    return Obx(() {
      final songs = controller.listenHistory.toList();
      final collapsed = controller.isListenSectionHidden.value;
      final loading = controller.isLoading.value;
      final showAll = _showAllListen.value;

      if (!loading && songs.isEmpty) {
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      }

      final visibleSongs = showAll ? songs : songs.take(8).toList();
      final theme = Theme.of(context);
      final primary = theme.colorScheme.primary;
      final onSurface = theme.colorScheme.onSurface;

      return SliverPadding(
        padding: EdgeInsets.fromLTRB(side, 14, side, 6),
        sliver: SliverToBoxAdapter(
          child: Container(
            decoration: BoxDecoration(
              color: DiscoverLayout.panelColor(context),
              borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
              border: Border.fromBorderSide(
                DiscoverLayout.panelBorder(context),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                  child: Row(
                    children: [
                      Icon(Icons.favorite_rounded, size: 18, color: primary),
                      const SizedBox(width: 8),
                      Text(
                        '我喜欢听'.tr,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: onSurface.withValues(alpha: 0.88),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (songs.isNotEmpty)
                        Text(
                          '@count首'.trParams({'count': '${songs.length}'}),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: onSurface.withValues(alpha: 0.48),
                          ),
                        ),
                      const Spacer(),
                      if (!collapsed && songs.isNotEmpty)
                        IconButton(
                          tooltip: '播放全部'.tr,
                          onPressed: controller.addAllSongsToQueue,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(34, 34),
                            maximumSize: const Size(34, 34),
                          ),
                          icon: Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: primary,
                          ),
                        ),
                      IconButton(
                        tooltip: collapsed ? '展开'.tr : '收起'.tr,
                        onPressed: controller.toggleListenSection,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(34, 34),
                          maximumSize: const Size(34, 34),
                        ),
                        icon: Icon(
                          collapsed
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.keyboard_arrow_up_rounded,
                          size: 21,
                          color: onSurface.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!collapsed) ...[
                  if (loading && songs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 880
                              ? 3
                              : constraints.maxWidth >= 560
                              ? 2
                              : 1;
                          final itemWidth =
                              ((constraints.maxWidth - 10 * (cols - 1)) / cols)
                                  .floorToDouble();
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (var i = 0; i < cols * 2; i++)
                                SizedBox(
                                  width: itemWidth,
                                  height: 62,
                                  child: _ListenSkeletonCard(width: itemWidth),
                                ),
                            ],
                          );
                        },
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final cols = constraints.maxWidth >= 880
                              ? 3
                              : constraints.maxWidth >= 560
                              ? 2
                              : 1;
                          final itemWidth =
                              ((constraints.maxWidth - 10 * (cols - 1)) / cols)
                                  .floorToDouble();
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final song in visibleSongs)
                                _ListenSongCard(
                                  song: song,
                                  width: itemWidth,
                                  onTap: () async {
                                    final ok = await controller.playListenSong(
                                      song,
                                    );
                                    if (!ok) {
                                      Get.snackbar(
                                        '无法播放'.tr,
                                        '《@name》暂时无法播放'.trParams({
                                          'name': song.displayName,
                                        }),
                                      );
                                    }
                                  },
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    if (songs.length > 8)
                      Center(
                        child: TextButton.icon(
                          onPressed: () => _showAllListen.value = !showAll,
                          icon: Icon(
                            showAll
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18,
                          ),
                          label: Text(
                            showAll ? '收起'.tr : '展开更多'.tr,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildCategoryContentSliver(BuildContext context, double side) {
    final bottomInset = DiscoverLayout.bottomInset(context);

    return Obx(() {
      final tab = controller.selectedTab.value;
      final loading = controller.isLoading.value;

      final playlists = tab == 1 ? controller.collectedPlaylists : null;
      final albums = tab == 2 ? controller.collectedAlbums : null;
      final artists = tab == 3 ? controller.followedArtists : null;
      final friends = tab == 4 ? controller.collectedFriends : null;
      final created = tab == 0 ? controller.userPlaylists : null;

      final activeCount =
          created?.length ??
          playlists?.length ??
          albums?.length ??
          artists?.length ??
          friends?.length ??
          0;

      // 初始加载骨架（静态色块，不用无限动画）
      if (loading && activeCount == 0 && tab != 0) {
        return SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 10, side, bottomInset),
          sliver: SliverGrid(
            gridDelegate: DiscoverLayout.gridDelegate(context),
            delegate: SliverChildBuilderDelegate(
              (_, _) => const _MediaSkeletonCard(),
              childCount: 8,
            ),
          ),
        );
      }

      final sideListPadding = EdgeInsets.fromLTRB(side, 10, side, bottomInset);

      // Tab 0：我创建的歌单 + 末尾创建歌单卡片
      if (created != null) {
        if (loading && created.isEmpty) {
          return SliverPadding(
            padding: sideListPadding,
            sliver: SliverGrid(
              gridDelegate: DiscoverLayout.gridDelegate(context),
              delegate: SliverChildBuilderDelegate(
                (_, _) => const _MediaSkeletonCard(),
                childCount: 8,
              ),
            ),
          );
        }
        final childCount = created.length + 1;
        return SliverPadding(
          padding: sideListPadding,
          sliver: SliverGrid(
            gridDelegate: DiscoverLayout.gridDelegate(context),
            delegate: SliverChildBuilderDelegate((context, index) {
              if (index == created.length) {
                return _CreatePlaylistCard(
                  onTap: controller.showCreatePlaylistDialog,
                );
              }
              final item = created[index];
              final heroTag =
                  'my_created_${item.global_collection_id}_${item.global_collection_id.hashCode}_$index';
              return DiscoverMediaCard(
                imageUrl: item.pic,
                title: item.name,
                subtitle: '@count首'.trParams({'count': '${item.count}'}),
                icon: Icons.queue_music_rounded,
                badgeIcon: null,
                heroTag: heroTag,
                onTap: () => _openPlaylistDetail(item, heroTag),
              );
            }, childCount: childCount),
          ),
        );
      }

      // Tab 1 我收藏的歌单 / Tab 2 我收藏的专辑
      final mediaItems = playlists ?? albums;
      if (mediaItems != null) {
        if (mediaItems.isEmpty) {
          return _emptyCategorySliver(
            context,
            icon: albums != null
                ? Icons.album_outlined
                : Icons.queue_music_outlined,
          );
        }
        return SliverPadding(
          padding: sideListPadding,
          sliver: SliverGrid(
            gridDelegate: DiscoverLayout.gridDelegate(context),
            delegate: SliverChildBuilderDelegate((context, index) {
              final item = mediaItems[index];
              if (albums != null) {
                return DiscoverMediaCard(
                  imageUrl: item.pic,
                  title: item.name,
                  subtitle: item.authorName.isNotEmpty
                      ? item.authorName
                      : '@count首'.trParams({'count': '${item.count}'}),
                  icon: Icons.album_rounded,
                  badgeIcon: null,
                  onTap: () => _openCollectedAlbum(item),
                );
              }
              final heroTag =
                  'my_collected_${item.global_collection_id}_${item.global_collection_id.hashCode}_$index';
              return DiscoverMediaCard(
                imageUrl: item.pic,
                title: item.name,
                subtitle: '@count首'.trParams({'count': '${item.count}'}),
                icon: Icons.queue_music_rounded,
                badgeIcon: null,
                heroTag: heroTag,
                onTap: () => _openPlaylistDetail(item, heroTag),
              );
            }, childCount: mediaItems.length),
          ),
        );
      }

      // Tab 3 歌手 / Tab 4 好友
      final users = artists ?? friends ?? const <FollowUser>[];
      if (users.isEmpty) {
        return _emptyCategorySliver(
          context,
          icon: Icons.person_outline_rounded,
        );
      }
      return SliverPadding(
        padding: sideListPadding,
        sliver: SliverGrid(
          gridDelegate: DiscoverLayout.gridDelegate(context),
          delegate: SliverChildBuilderDelegate((context, index) {
            final user = users[index];
            final canOpenArtist = user.singerid > 0;
            return DiscoverMediaCard(
              imageUrl: user.pic,
              title: user.nickname,
              subtitle: canOpenArtist ? '歌手'.tr : '好友'.tr,
              icon: Icons.person_rounded,
              badgeIcon: null,
              onTap: canOpenArtist
                  ? () => Get.toNamed(
                      '/artist/detail',
                      arguments: {'singerid': user.singerid, 'unfollow': true},
                    )
                  : null,
            );
          }, childCount: users.length),
        ),
      );
    });
  }

  Widget _emptyCategorySliver(BuildContext context, {required IconData icon}) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.only(
          bottom: DiscoverLayout.mobileBottomInset,
        ),
        child: SizedBox(
          height: 280,
          child: DiscoverStateView(icon: icon, title: '这里什么都还没有'.tr),
        ),
      ),
    );
  }

  void _openPlaylistDetail(PlaylistItemStruct item, String heroTag) {
    if (item.global_collection_id.isEmpty) {
      Get.snackbar('提示'.tr, '歌单信息不完整，暂时无法打开'.tr);
      return;
    }
    Get.toNamed(
      '/playlist/detail',
      arguments: {
        'id': item.global_collection_id,
        'name': item.name,
        'pic': item.pic,
        'heroTag': heroTag,
      },
    );
  }

  void _openCollectedAlbum(PlaylistItemStruct item) {
    if (item.albumid > 0) {
      showSearchAlbumDialog(
        context,
        SearchAlbumInfo(
          albumId: item.albumid,
          albumName: item.name,
          singer: item.authorName,
          img: item.pic,
          songCount: item.count,
        ),
      );
      return;
    }
    // 缺少数字 albumid 时退回歌单详情尝试打开
    _openPlaylistDetail(item, '');
  }
}

/// 页头：与发现页 / 最近播放一致的标题 + 副标题 + 右侧操作
class _MyTopBar extends StatelessWidget {
  final MyPlaylistController controller;
  final String subtitle;

  const _MyTopBar({required this.controller, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = DiscoverLayout.isCompact(context);
    final onSurface = theme.colorScheme.onSurface;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isCompact ? 14 : 24,
        isCompact ? 12 : 16,
        isCompact ? 14 : 24,
        10,
      ),
      child: SizedBox(
        height: 54,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showSearchField = constraints.maxWidth >= 840;
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '我的'.tr,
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
                        subtitle,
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
                if (showSearchField) ...[
                  TitleSearchField(
                    hintText: '搜索歌曲'.tr,
                    width: constraints.maxWidth < 1000 ? 170 : 220,
                  ),
                  const SizedBox(width: 4),
                ] else
                  DiscoverHeaderActionButton(
                    icon: Icons.search_rounded,
                    tooltip: '搜索歌曲'.tr,
                    onTap: () => Get.toNamed('/search'),
                  ),
                DiscoverHeaderActionButton(
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新'.tr,
                  onTap: controller.refreshData,
                ),
                DiscoverHeaderActionButton(
                  icon: Icons.settings_outlined,
                  tooltip: '设置'.tr,
                  onTap: () => Get.toNamed('/settings'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 用户资料面板
class _ProfilePanel extends StatelessWidget {
  final MyPlaylistController controller;

  const _ProfilePanel({required this.controller});

  String _formatListenDuration(int minutes) {
    if (minutes <= 0) return '';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h > 0) {
      return '@h小时 @m分钟'.trParams({'h': '$h', 'm': '$m'});
    }
    return '@m分钟'.trParams({'m': '$m'});
  }

  String _musicAgeTag(int rtimeSeconds) {
    if (rtimeSeconds <= 0) return '';
    final registerDate = DateTime.fromMillisecondsSinceEpoch(
      rtimeSeconds * 1000,
    );
    final years = DateTime.now().difference(registerDate).inDays ~/ 365;
    if (years < 1) return '';
    return '乐龄 @age 年'.trParams({'age': '$years'});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isCompact = DiscoverLayout.isCompact(context);
    final side = isCompact ? 14.0 : 24.0;

    return Obx(() {
      final info = controller.userInfo.value;
      final vip = controller.vipInfo.value;

      final loginPic = userInstance.pic ?? '';
      final pic = _ensureHttps(
        (loginPic.isNotEmpty ? loginPic : (info?.pic ?? '')).replaceAll(
          '{size}',
          '240',
        ),
      );
      final loginNickname = userInstance.nickname ?? '';
      final nickname = loginNickname.isNotEmpty
          ? loginNickname
          : (info?.nickname ?? '');
      final bgPic = _ensureHttps(info?.bgPic ?? '');
      final descri = info?.descri ?? '';
      final gender = info?.gender ?? 0;
      final duration = info?.duration ?? 0;
      final ageTag = _musicAgeTag(info?.rtime ?? 0);

      return Padding(
        padding: EdgeInsets.fromLTRB(side, 4, side, 0),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
            border: Border.fromBorderSide(DiscoverLayout.panelBorder(context)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                primary.withValues(alpha: isDark ? 0.2 : 0.12),
                DiscoverLayout.panelColor(context),
              ],
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              if (bgPic.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: isDark ? 0.12 : 0.09,
                      child: CachedNetworkImage(
                        imageUrl: bgPic,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(isCompact ? 14 : 20),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrowActions = constraints.maxWidth < 620;
                    final tags = <Widget>[
                      ..._buildVipBadges(vip),
                      if (gender > 0)
                        _SmallTag(
                          child: Icon(
                            gender == 1
                                ? Icons.male_rounded
                                : Icons.female_rounded,
                            size: 14,
                            color: primary,
                          ),
                        ),
                      if (duration > 0)
                        _SmallTag(
                          text: '@duration 听歌时长'.trParams({
                            'duration': _formatListenDuration(duration),
                          }),
                        ),
                      if (ageTag.isNotEmpty) _SmallTag(text: ageTag),
                    ];

                    final actionRow = _ProfileActions(controller: controller);

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(
                                    alpha: isDark ? 0.25 : 0.95,
                                  ),
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.12),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: CircleAvatar(
                                radius: isCompact ? 31 : 36,
                                backgroundColor: primary.withValues(
                                  alpha: 0.14,
                                ),
                                backgroundImage: pic.isNotEmpty
                                    ? CachedNetworkImageProvider(pic)
                                    : null,
                                child: pic.isEmpty
                                    ? Icon(
                                        Icons.person_rounded,
                                        size: 28,
                                        color: primary,
                                      )
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          nickname.isEmpty
                                              ? '酷狗用户'.tr
                                              : nickname,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: isCompact ? 19 : 21,
                                            fontWeight: FontWeight.w800,
                                            color: onSurface.withValues(
                                              alpha: 0.92,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _SmallTag(
                                        text: 'Lv.${info?.pGrade ?? 0}',
                                        highlighted: true,
                                      ),
                                    ],
                                  ),
                                  if (descri.isNotEmpty) ...[
                                    const SizedBox(height: 5),
                                    Text(
                                      descri,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: onSurface.withValues(
                                          alpha: 0.58,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (tags.isNotEmpty) ...[
                                    const SizedBox(height: 7),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: tags,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (!narrowActions) ...[
                              const SizedBox(width: 14),
                              actionRow,
                            ],
                          ],
                        ),
                        if (narrowActions) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: actionRow,
                          ),
                        ],
                        const SizedBox(height: 14),
                        Divider(
                          height: 1,
                          color: onSurface.withValues(alpha: 0.07),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _StatColumn(
                              label: '关注'.tr,
                              value: '${info?.follows ?? 0}',
                            ),
                            _StatColumn(
                              label: '粉丝'.tr,
                              value: '${info?.fans ?? 0}',
                            ),
                            _StatColumn(
                              label: '好友'.tr,
                              value:
                                  '${info?.friends ?? info?.friendTotal ?? 0}',
                            ),
                            _StatColumn(
                              label: '访问'.tr,
                              value:
                                  '${info?.hvisitors ?? info?.visitors ?? 0}',
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  List<Widget> _buildVipBadges(VipInfo? vip) {
    final busiVip = vip?.busiVip ?? [];
    final badges = <Widget>[];
    final names = ['概念版'.tr, '畅听版'.tr];
    for (var i = 0; i < busiVip.length && i < 2; i++) {
      if (busiVip[i].isVip != 1) continue;
      badges.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE8C26B), Color(0xFFB8863B)],
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            'VIP ${names[i]}',
            style: const TextStyle(
              fontSize: 10,
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
    }
    return badges;
  }
}

class _SmallTag extends StatelessWidget {
  final String? text;
  final Widget? child;
  final bool highlighted;

  const _SmallTag({this.text, this.child, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = highlighted
        ? primary.withValues(alpha: isDark ? 0.24 : 0.12)
        : Theme.of(
            context,
          ).colorScheme.onSurface.withValues(alpha: isDark ? 0.07 : 0.045);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child:
          child ??
          Text(
            text ?? '',
            maxLines: 1,
            style: TextStyle(
              fontSize: 11,
              fontWeight: highlighted ? FontWeight.w600 : FontWeight.w500,
              color: highlighted
                  ? primary
                  : Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.68),
            ),
          ),
    );
  }
}

class _ProfileActions extends StatelessWidget {
  final MyPlaylistController controller;

  const _ProfileActions({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final signingIn = controller.isSigningIn.value;
      final gettingVip = controller.isGettingVip.value;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.tonalIcon(
            onPressed: signingIn ? null : controller.signIn,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: signingIn
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.event_available_rounded, size: 17),
            label: Text('签到'.tr, style: const TextStyle(fontSize: 12.5)),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: gettingVip ? null : controller.getVip,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: gettingVip
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.workspace_premium_rounded, size: 17),
            label: const Text('VIP', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      );
    });
  }
}

class _StatColumn extends StatelessWidget {
  final String label;
  final String value;

  const _StatColumn({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: onSurface.withValues(alpha: 0.88),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: onSurface.withValues(alpha: 0.5),
          ),
        ),
      ],
    );
  }
}

/// 「我喜欢听」单曲紧凑横卡
class _ListenSongCard extends StatelessWidget {
  final ListenSong song;
  final double width;
  final VoidCallback onTap;

  const _ListenSongCard({
    required this.song,
    required this.width,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final cover = song.cover(size: 120);

    return SizedBox(
      width: width,
      height: 62,
      child: Material(
        color: theme.colorScheme.surface.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.5 : 0.85,
        ),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: DiscoverCoverImage(imageUrl: cover, radius: 8),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: onSurface.withValues(alpha: 0.88),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        song.singername,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: onSurface.withValues(alpha: 0.52),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.play_circle_fill_rounded, size: 22, color: primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ListenSkeletonCard extends StatelessWidget {
  final double width;

  const _ListenSkeletonCard({required this.width});

  @override
  Widget build(BuildContext context) {
    final color = discoverSkeletonColor(context);
    return Container(
      width: width,
      height: 62,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: color,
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
                  color: color,
                  margin: const EdgeInsets.only(right: 24),
                ),
                const SizedBox(height: 7),
                Container(height: 10, width: 72, color: color),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CreatePlaylistCard extends StatelessWidget {
  final VoidCallback onTap;

  const _CreatePlaylistCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(DiscoverLayout.cardRadius + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(
                    DiscoverLayout.cardRadius,
                  ),
                  border: Border.all(
                    color: primary.withValues(alpha: 0.24),
                    style: BorderStyle.solid,
                  ),
                ),
                child: Center(
                  child: Icon(
                    Icons.add_rounded,
                    size: 38,
                    color: primary.withValues(alpha: 0.85),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                '创建歌单'.tr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: primary,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                '收藏你的心动旋律'.tr,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.35,
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.54),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaSkeletonCard extends StatelessWidget {
  const _MediaSkeletonCard();

  @override
  Widget build(BuildContext context) {
    final color = discoverSkeletonColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(DiscoverLayout.cardRadius),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 6),
        FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: 0.55,
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryTabsDelegate extends SliverPersistentHeaderDelegate {
  final MyPlaylistController controller;
  final double sidePadding;
  final double height;

  _CategoryTabsDelegate({
    required this.controller,
    required this.sidePadding,
    required this.height,
  });

  List<String> get _labels => [
    '我创建的歌单'.tr,
    '我收藏的歌单'.tr,
    '我收藏的专辑'.tr,
    '我关注的歌手'.tr,
    '我关注的好友'.tr,
  ];

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final theme = Theme.of(context);
    final labels = _labels;

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(
            color: overlapsContent
                ? theme.colorScheme.onSurface.withValues(alpha: 0.06)
                : Colors.transparent,
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(sidePadding, 10, sidePadding, 10),
      child: Obx(() {
        final selected = controller.selectedTab.value;
        return ListView.separated(
          padding: EdgeInsets.zero,
          scrollDirection: Axis.horizontal,
          itemCount: labels.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            return Center(
              child: DiscoverFilterChip(
                key: ValueKey<String>('myCategoryTab_$index'),
                label: labels[index],
                active: selected == index,
                onTap: () => controller.selectedTab.value = index,
              ),
            );
          },
        );
      }),
    );
  }

  @override
  bool shouldRebuild(covariant _CategoryTabsDelegate oldDelegate) {
    return oldDelegate.height != height ||
        oldDelegate.sidePadding != sidePadding ||
        oldDelegate.controller != controller;
  }
}

/// 将 http:// 图片 URL 升级为 https（对应 Vue 的 ensureHttps）
String _ensureHttps(String url) =>
    url.startsWith('http://') ? url.replaceFirst('http://', 'https://') : url;
