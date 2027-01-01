import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/playlist/track.dart';
import 'package:ku_gou_music/api/user/user.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'playlist.controller.dart';
import 'playlist_download.dart';

/// 收藏歌曲到"我喜欢"歌单（MoeKoe 的单曲收藏 = 加入"我喜欢"歌单）
Future<void> collectSongToLike(SongItemStruct song) async {
  try {
    final res = await getUserPlaylist(page: 1, pagesize: 100);
    final body = res.body;
    if (body == null || body['status'] != 1) {
      throw Exception(body?['msg'] ?? '获取歌单失败'.tr);
    }
    final list = parseUserPlaylistItems(body);
    Map<String, dynamic>? like;
    for (final item in list) {
      // 服务端歌单名固定为中文「我喜欢」，不能使用本地化后的文案比较
      if (item['name']?.toString() == '我喜欢') {
        like = item;
        break;
      }
    }
    if (like == null) {
      Get.snackbar(
        '提示'.tr,
        '未找到「我喜欢」歌单'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    final listid = parseIntOrNull(like['listid']);
    if (listid == null || listid <= 0) {
      Get.snackbar(
        '提示'.tr,
        '「我喜欢」歌单信息异常'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    final songData = '${song.name}|${song.hash}|0|${song.audio_id}';
    final addRes = await addToPlaylist(songsData: [songData], listId: listid);
    if (addRes.body?['status'] == 1) {
      Get.snackbar(
        '提示'.tr,
        '已收藏到「我喜欢」'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    } else {
      throw Exception(addRes.body?['msg'] ?? '收藏失败'.tr);
    }
  } catch (e) {
    Get.snackbar('收藏失败'.tr, '$e', snackPosition: SnackPosition.BOTTOM);
  }
}

String formatSongDuration(int milliseconds) {
  final totalSeconds = (milliseconds / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

String formatPlayCount(int count) {
  if (count >= 1000000000) return '${(count / 1000000000).toStringAsFixed(1)}B';
  if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}w';
  return count.toString();
}

String cleanIntro(String raw) =>
    stripHtmlTags(raw).replaceAll(RegExp(r'\s+'), ' ').trim();

/// 播放请求代数：快速连点只让最后一次播放请求真正生效
int _playlistPlayGeneration = 0;
bool _openingPlayerRoute = false;

/// 立即同步跳转播放页；同帧连点或已在播放页时不重复入栈
void _openPlayerImmediately({String? artworkHeroTag}) {
  if (Get.currentRoute == '/player' || _openingPlayerRoute) return;
  _openingPlayerRoute = true;
  try {
    Get.toNamed(
      '/player',
      arguments: artworkHeroTag == null
          ? null
          : <String, dynamic>{'artworkHeroTag': artworkHeroTag},
      preventDuplicates: true,
    );
  } finally {
    // Get.toNamed 内部同步执行 Navigator.push；下一微任务释放同帧连点锁即可
    Future.microtask(() => _openingPlayerRoute = false);
  }
}

/// 立即打开播放页，并在后台完成队列设置、取址与播放
///
/// 旧实现把 Get.toNamed('/player') 放在网络取址与播放器锁 await 之后且无 try/catch：
/// 慢响应时页面迟迟不动引发连点、异常时直接不跳、迟到响应还可能重复 push。
/// 这里点击当帧就 push 播放页，setPlaylist 同步写入目标索引的 currentSong，
/// 后续失败留在播放页内给出原因提示，不再出现「点了不跳 / 跳好几次」。
void startPlaylistPlaybackAndOpenPlayer({
  required MusicController musicController,
  required List<SongItemStruct> songs,
  required int startIndex,
  String? artworkHeroTag,
}) {
  if (songs.isEmpty || startIndex < 0 || startIndex >= songs.length) return;
  final requestId = ++_playlistPlayGeneration;

  _openPlayerImmediately(artworkHeroTag: artworkHeroTag);

  unawaited(() async {
    try {
      await musicController.loadPlaylistMusic(songs, index: startIndex);
      if (requestId != _playlistPlayGeneration ||
          startIndex >= musicController.playlist.length) {
        return;
      }
      final ok = await musicController.playSong(startIndex);
      if (requestId != _playlistPlayGeneration) return;
      if (!ok) {
        final songName = songs[startIndex].name;
        Get.snackbar(
          '无法播放'.tr,
          musicController.audioService.lastUrlError ??
              '《@name》暂时无法播放'.trParams({'name': songName}),
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (requestId != _playlistPlayGeneration) return;
      Get.snackbar(
        '播放失败'.tr,
        '无法播放该歌曲，请稍后重试'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }());
}

class PlaylistScreen extends StatefulWidget {
  final String id;
  final String name;
  final String pic;

  /// 可选自定义 Hero tag：不传时沿用 widget.id（兼容首页等现有入口）
  final String heroTag;

  const PlaylistScreen({
    super.key,
    required this.id,
    this.pic = '',
    required this.name,
    this.heroTag = '',
  });

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late final String _tag = 'playlist_${widget.id}_${identityHashCode(this)}';
  late final PlaylistController controller;
  late final MusicController musicController;

  @override
  void initState() {
    super.initState();
    controller = Get.put(PlaylistController(), tag: _tag);
    musicController = Get.find<MusicController>();
    controller.loadPlaylist(widget.id);
  }

  @override
  void dispose() {
    if (Get.isRegistered<PlaylistController>(tag: _tag)) {
      Get.delete<PlaylistController>(tag: _tag);
    }
    super.dispose();
  }

  String get _heroTag => widget.heroTag.isNotEmpty ? widget.heroTag : widget.id;

  String get _coverUrl =>
      widget.pic.isEmpty ? '' : getImageUri(widget.pic, size: 600);

  String get _title => widget.name.isNotEmpty
      ? widget.name
      : (controller.playListInfo.value.specialname ?? '');

  Future<void> _onPlayPlaylist() async {
    final songs = List<SongItemStruct>.from(controller.playlist);
    if (songs.isEmpty) {
      Get.snackbar(
        '提示'.tr,
        '歌单暂无可播放歌曲'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    unawaited(
      PlayHistoryService().addPlaylist(
        PlaylistPlayHistory(
          id: widget.id,
          name: _title,
          cover: widget.pic,
          playTime: DateTime.now().millisecondsSinceEpoch,
          intro: controller.playListInfo.value.intro,
          songCount: songs.length,
        ),
      ),
    );

    controller.resetSort();
    startPlaylistPlaybackAndOpenPlayer(
      musicController: musicController,
      songs: songs,
      startIndex: 0,
    );
  }

  void _toggleFavorite() =>
      controller.toggleFavorite(gid: widget.id, name: _title);

  void _downloadAll() {
    downloadSongsWithProgress(
      context,
      List<SongItemStruct>.from(controller.playlist),
      playlistName: _title,
    );
  }

  void _sharePlaylist() {
    final url = playlistShareUrl(widget.id, controller.playListInfo.value);
    final text = '推荐歌单：《\${title}》 \${url}'.tr
        .replaceAll(r'${title}', _title)
        .replaceAll(r'${url}', url);
    copyShareText(context, text);
  }

  Widget _buildCover(String url, double size, {double radius = 10}) {
    final placeholder = Container(
      color: Colors.black26,
      child: Icon(
        Icons.music_note_rounded,
        color: Colors.white70,
        size: size * 0.4,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                placeholder: (_, _) => placeholder,
                errorWidget: (_, _, _) => placeholder,
              ),
      ),
    );
  }

  Widget _buildTagPills(List<String> tags, {bool darkBackground = true}) {
    if (tags.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final tag in tags.take(4))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: darkBackground
                  ? Colors.white.withValues(alpha: 0.2)
                  : Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              tag,
              style: TextStyle(
                fontSize: 11,
                color: darkBackground
                    ? Colors.white
                    : Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }

  List<String> _tagNames() {
    final tags = controller.playListInfo.value.tags ?? [];
    return tags
        .map((e) => e.tagName?.trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  Widget _buildMetaLine({bool onDark = true, bool compact = false}) {
    final color = onDark
        ? Colors.white.withValues(alpha: 0.82)
        : Theme.of(context).textTheme.bodySmall?.color;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Obx(() {
          final count = controller.playListInfo.value.playCount ?? 0;
          if (count <= 0) return const SizedBox.shrink();
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.headphones_rounded, size: 14, color: color),
              const SizedBox(width: 4),
              Text(
                formatPlayCount(count),
                style: TextStyle(fontSize: 12, color: color),
              ),
            ],
          );
        }),
        Obx(() {
          final count = controller.totalCount.value > 0
              ? controller.totalCount.value
              : controller.playlist.length;
          return Text(
            '共 \${count} 首'.tr.replaceAll(r'${count}', count.toString()),
            style: TextStyle(fontSize: 12, color: color),
          );
        }),
        if (!compact)
          Obx(() {
            final info = controller.playListInfo.value;
            final creator = info.nickname ?? '';
            final date = controller.updateDate.value;
            final parts = <String>[
              if (creator.isNotEmpty) creator,
              if (date.isNotEmpty) date,
            ];
            if (parts.isEmpty) return const SizedBox.shrink();
            return Text(
              parts.join(' · '),
              style: TextStyle(fontSize: 12, color: color),
            );
          }),
      ],
    );
  }

  /// PC 横幅中的次级操作按钮
  Widget _bannerButton(
    IconData icon,
    String label, {
    VoidCallback? onPressed,
    Color? foreground,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground ?? Colors.white,
        side: BorderSide(
          color: (foreground ?? Colors.white).withValues(alpha: 0.55),
        ),
        backgroundColor: Colors.black.withValues(alpha: 0.12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
    );
  }

  Widget _buildWideBannerContent(
    BuildContext context,
    double t,
    Color collapsedIconColor,
  ) {
    final theme = Theme.of(context);
    final bannerOpacity = (1 - t * 1.35).clamp(0.0, 1.0);
    final collapsedOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    final topInset = MediaQuery.paddingOf(context).top;

    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: (1 - t * 1.2).clamp(0.0, 1.0),
          child: _buildBannerBackdrop(),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 20,
          child: Opacity(
            opacity: bannerOpacity,
            child: IgnorePointer(
              ignoring: bannerOpacity < 0.4,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Hero(
                          tag: _heroTag,
                          child: _buildCover(_coverUrl, 148, radius: 12),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black45,
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Obx(
                                () => Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_tagNames().isNotEmpty) ...[
                                      _buildTagPills(_tagNames()),
                                      const SizedBox(height: 6),
                                    ],
                                    _buildMetaLine(),
                                  ],
                                ),
                              ),
                              Obx(() {
                                final intro = cleanIntro(
                                  controller.playListInfo.value.intro ?? '',
                                );
                                if (intro.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Tooltip(
                                    message: '查看完整简介'.tr,
                                    child: InkWell(
                                      onTap: () => _showIntroDialog(intro),
                                      child: Text(
                                        intro,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          height: 1.4,
                                          color: Colors.white.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: _onPlayPlaylist,
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: Obx(
                                      () => Text(
                                        '播放全部 (\${count})'.tr.replaceAll(
                                          r'${count}',
                                          controller.playlist.length.toString(),
                                        ),
                                      ),
                                    ),
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          theme.colorScheme.primary,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                    ),
                                  ),
                                  Obx(
                                    () => _bannerButton(
                                      controller.isFavorited.value
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_outline_rounded,
                                      controller.isFavorited.value
                                          ? '已收藏'.tr
                                          : '收藏'.tr,
                                      onPressed: _toggleFavorite,
                                      foreground: controller.isFavorited.value
                                          ? Colors.pinkAccent
                                          : Colors.white,
                                    ),
                                  ),
                                  _bannerButton(
                                    Icons.download_outlined,
                                    '下载'.tr,
                                    onPressed: _downloadAll,
                                  ),
                                  _bannerButton(
                                    Icons.share_outlined,
                                    '分享'.tr,
                                    onPressed: _sharePlaylist,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // 折叠后工具栏：显示迷你封面 + 标题 + 快捷操作，避免与展开标题重复
        Positioned(
          left: 56,
          right: 12,
          top: topInset,
          height: kToolbarHeight,
          child: Opacity(
            opacity: collapsedOpacity,
            child: IgnorePointer(
              ignoring: collapsedOpacity < 0.5,
              child: Row(
                children: [
                  _buildCover(_coverUrl, 32, radius: 4),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: theme.textTheme.titleMedium?.color,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _onPlayPlaylist,
                    tooltip: '播放全部'.tr,
                    icon: Icon(
                      Icons.play_circle_fill_rounded,
                      color: theme.colorScheme.primary,
                      size: 28,
                    ),
                  ),
                  Obx(
                    () => IconButton(
                      onPressed: _toggleFavorite,
                      tooltip: '收藏'.tr,
                      icon: Icon(
                        controller.isFavorited.value
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: controller.isFavorited.value
                            ? Colors.pinkAccent
                            : collapsedIconColor,
                        size: 22,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMobileFlexibleSpace(BuildContext context, double t) {
    final theme = Theme.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final bannerOpacity = (1 - t * 1.35).clamp(0.0, 1.0);
    final collapsedOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    final toolbarColor = Color.lerp(
      Colors.white,
      theme.textTheme.titleMedium?.color ?? theme.colorScheme.onSurface,
      t,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Opacity(
          opacity: (1 - t * 1.2).clamp(0.0, 1.0),
          child: _buildBannerBackdrop(),
        ),
        // 展开态：小方封面 + 右侧标题与信息，替代原先占满整屏的方形大图
        Positioned(
          left: 16,
          right: 16,
          top: topInset + kToolbarHeight + 6,
          bottom: 14,
          child: Opacity(
            opacity: bannerOpacity,
            child: IgnorePointer(
              ignoring: bannerOpacity < 0.4,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Hero(
                    tag: _heroTag,
                    child: _buildCover(_coverUrl, 92, radius: 10),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _buildMetaLine(compact: true),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 折叠态工具栏标题
        Positioned(
          left: 58,
          right: 52,
          top: topInset,
          height: kToolbarHeight,
          child: Opacity(
            opacity: collapsedOpacity,
            child: IgnorePointer(
              ignoring: collapsedOpacity < 0.5,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: toolbarColor,
                  ),
                ),
              ),
            ),
          ),
        ),
        // 顶部右侧：折叠时播放、始终可分享
        Positioned(
          right: 2,
          top: topInset,
          height: kToolbarHeight,
          child: Opacity(
            opacity: ((t - 0.4) / 0.6).clamp(0.0, 1.0),
            child: IgnorePointer(
              ignoring: t < 0.7,
              child: IconButton(
                onPressed: _onPlayPlaylist,
                tooltip: '播放全部'.tr,
                icon: Icon(
                  Icons.play_circle_fill_rounded,
                  size: 26,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBannerBackdrop() {
    final theme = Theme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: theme.colorScheme.surfaceContainerHighest),
        if (_coverUrl.isNotEmpty)
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 42, sigmaY: 42),
              child: CachedNetworkImage(
                imageUrl: _coverUrl,
                fit: BoxFit.cover,
                errorWidget: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0.0, 0.45, 1.0],
              colors: [Colors.black45, Colors.black26, Colors.black87],
            ),
          ),
        ),
      ],
    );
  }

  void _showIntroDialog(String intro) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('歌单简介'.tr),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 420),
          child: SingleChildScrollView(child: SelectableText(intro)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('知道了'.tr),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileIntroAndTags(ThemeData theme) {
    return Obx(() {
      final intro = cleanIntro(controller.playListInfo.value.intro ?? '');
      final tags = _tagNames();
      if (intro.isEmpty && tags.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (tags.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _buildTagPills(tags, darkBackground: false),
              ),
            if (intro.isNotEmpty)
              ExpandText(
                content: intro,
                numLines: 2,
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      );
    });
  }

  Widget _buildMobileActions(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: _onPlayPlaylist,
              icon: const Icon(Icons.play_arrow_rounded, size: 20),
              label: Obx(
                () => Text(
                  '播放全部 (\${count})'.tr.replaceAll(
                    r'${count}',
                    controller.playlist.length.toString(),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ),
          Obx(
            () => IconButton(
              onPressed: _toggleFavorite,
              tooltip: '收藏'.tr,
              icon: Icon(
                controller.isFavorited.value
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: controller.isFavorited.value ? Colors.pinkAccent : null,
              ),
            ),
          ),
          IconButton(
            onPressed: _downloadAll,
            tooltip: '下载'.tr,
            icon: const Icon(Icons.download_outlined),
          ),
          IconButton(
            onPressed: _sharePlaylist,
            tooltip: '分享'.tr,
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWide = AppLayout.useWideLayout(context, minWidth: 800);
    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      body: PlaylistSongList(
        id: widget.id,
        playlistName: _title,
        controller: controller,
        isWide: isWide,
        headerSlivers: [
          SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: false,
            expandedHeight: isWide
                ? 292.0
                : (AppLayout.isPhoneLandscape(context)
                          ? AppLayout.phoneLandscapeHeaderHeight
                          : 228.0) +
                      topInset,
            backgroundColor: theme.scaffoldBackgroundColor,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            leadingWidth: 52,
            leading: Builder(
              builder: (ctx) {
                final t = _collapseProgress(ctx);
                final iconColor = Color.lerp(
                  Colors.white,
                  theme.iconTheme.color ?? theme.colorScheme.onSurface,
                  t,
                );
                return IconButton(
                  onPressed: () => Get.back(),
                  tooltip: '返回'.tr,
                  icon: Icon(Icons.arrow_back_rounded, color: iconColor),
                );
              },
            ),
            flexibleSpace: LayoutBuilder(
              builder: (ctx, constraints) {
                final t = _collapseProgress(ctx);
                return isWide
                    ? _buildWideBannerContent(
                        ctx,
                        t,
                        theme.iconTheme.color ?? theme.colorScheme.onSurface,
                      )
                    : _buildMobileFlexibleSpace(ctx, t);
              },
            ),
          ),
          if (!isWide)
            SliverToBoxAdapter(child: _buildMobileIntroAndTags(theme)),
          if (!isWide) SliverToBoxAdapter(child: _buildMobileActions(theme)),
          if (!isWide)
            SliverToBoxAdapter(
              child: Divider(
                height: 1,
                color: theme.dividerColor.withValues(alpha: 0.35),
              ),
            ),
        ],
      ),
    );
  }

  double _collapseProgress(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    if (settings == null) return 0.0;
    final delta = math.max(settings.maxExtent - settings.minExtent, 1.0);
    return ((settings.maxExtent - settings.currentExtent) / delta).clamp(
      0.0,
      1.0,
    );
  }
}

/// 歌曲列表区（含歌内搜索、排序表头、右键/长按/更多菜单）
class PlaylistSongList extends StatefulWidget {
  final String id;
  final String playlistName;
  final PlaylistController controller;
  final bool isWide;
  final List<Widget> headerSlivers;

  const PlaylistSongList({
    super.key,
    required this.id,
    required this.playlistName,
    required this.controller,
    required this.isWide,
    this.headerSlivers = const [],
  });

  @override
  State<PlaylistSongList> createState() => _PlaylistSongListState();
}

class _PlaylistSongListState extends State<PlaylistSongList> {
  final TextEditingController _searchController = TextEditingController();
  bool _mobileSearchOpen = false;
  MusicController get musicController => Get.find<MusicController>();

  PlaylistController get controller => widget.controller;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _playAt(List<SongItemStruct> list, int index, {String? artworkHeroTag}) {
    if (index < 0 || index >= list.length) return;
    startPlaylistPlaybackAndOpenPlayer(
      musicController: musicController,
      songs: list,
      startIndex: index,
      artworkHeroTag: artworkHeroTag,
    );
  }

  void _showSongOptions(
    BuildContext context,
    SongItemStruct song,
    int index,
    List<SongItemStruct> list, {
    Offset? globalPosition,
    String? artworkHeroTag,
  }) {
    final items = <_SongMenuAction>[
      _SongMenuAction('play', Icons.play_arrow_rounded, '立即播放'.tr),
      _SongMenuAction('next', Icons.queue_play_next_rounded, '下一首播放'.tr),
      _SongMenuAction('queue', Icons.playlist_add_rounded, '添加到播放队列'.tr),
      _SongMenuAction('like', Icons.favorite_border_rounded, '收藏到「我喜欢」'.tr),
      _SongMenuAction('add', Icons.library_add_outlined, '添加到歌单'.tr),
      _SongMenuAction('download', Icons.download_outlined, '下载'.tr),
      if (song.mvhash.isNotEmpty)
        _SongMenuAction('mv', Icons.music_video_outlined, '播放MV'.tr),
      _SongMenuAction('share', Icons.share_outlined, '分享'.tr),
    ];

    void runAction(String key) {
      switch (key) {
        case 'play':
          _playAt(list, index, artworkHeroTag: artworkHeroTag);
          break;
        case 'next':
          musicController.insertNextPlay(song).then((_) {
            Get.snackbar(
              '提示'.tr,
              '已加入下一首播放'.tr,
              snackPosition: SnackPosition.BOTTOM,
            );
          });
          break;
        case 'queue':
          musicController.addToPlaylist(song).then((_) {
            Get.snackbar(
              '提示'.tr,
              '已添加到播放队列'.tr,
              snackPosition: SnackPosition.BOTTOM,
            );
          });
          break;
        case 'like':
          collectSongToLike(song);
          break;
        case 'add':
          showAddToPlaylistDialog(context, song);
          break;
        case 'download':
          downloadSongsWithProgress(
            context,
            [song],
            playlistName: widget.playlistName,
            groupByPlaylist: false,
          );
          break;
        case 'mv':
          Get.toNamed(
            '/mv',
            arguments: {'hash': song.mvhash, 'title': song.name},
          );
          break;
        case 'share':
          copyShareText(
            context,
            '${song.author} - ${song.name}\n${songShareUrl(song)}',
          );
          break;
      }
    }

    if (widget.isWide) {
      final overlayState = Overlay.of(context);
      final RenderBox overlayBox =
          overlayState.context.findRenderObject() as RenderBox;
      final pos =
          globalPosition ??
          overlayBox.localToGlobal(
            Offset(overlayBox.size.width * 0.5, overlayBox.size.height * 0.3),
          );
      showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          pos.dx,
          pos.dy,
          overlayBox.size.width - pos.dx,
          overlayBox.size.height - pos.dy,
        ),
        items: [
          for (final item in items)
            PopupMenuItem<String>(
              value: item.key,
              height: 38,
              child: Row(
                children: [
                  Icon(item.icon, size: 18),
                  const SizedBox(width: 10),
                  Text(item.label, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
        ],
      ).then((value) {
        if (value != null) runAction(value);
      });
      return;
    }

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Row(
                    children: [
                      _SongCover(url: song.cover, size: 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.name,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              song.author,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  sheetContext,
                                ).textTheme.bodySmall?.color,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      for (final item in items)
                        ListTile(
                          dense: true,
                          leading: Icon(item.icon, size: 22),
                          title: Text(
                            item.label,
                            style: const TextStyle(fontSize: 14),
                          ),
                          onTap: () {
                            Navigator.of(sheetContext).pop();
                            Future.delayed(
                              const Duration(milliseconds: 120),
                              () {
                                if (context.mounted) runAction(item.key);
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchField({required bool autofocus}) {
    return TextField(
      controller: _searchController,
      autofocus: autofocus,
      onChanged: (v) => controller.searchQuery.value = v,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true,
        hintText: '搜索歌单内歌曲'.tr,
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 34,
          minHeight: 32,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _searchController,
          builder: (_, value, _) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () {
                    _searchController.clear();
                    controller.searchQuery.value = '';
                  },
                ),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide.none,
        ),
        filled: true,
        fillColor: Theme.of(context).cardColor,
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isWide ? 20 : 16,
        8,
        widget.isWide ? 20 : 8,
        4,
      ),
      child: Obx(() {
        final searchQuery = controller.searchQuery.value;
        final total = controller.playlist.length;
        return Column(
          children: [
            Row(
              children: [
                Text(
                  '歌曲列表 (\${count})'.tr.replaceAll(
                    r'${count}',
                    total.toString(),
                  ),
                  style: TextStyle(
                    fontSize: widget.isWide ? 16 : 15,
                    fontWeight: FontWeight.w700,
                    color: theme.textTheme.titleMedium?.color,
                  ),
                ),
                const Spacer(),
                if (widget.isWide)
                  SizedBox(
                    width: 240,
                    height: 36,
                    child: _buildSearchField(autofocus: false),
                  )
                else ...[
                  if (!_mobileSearchOpen && searchQuery.isEmpty)
                    IconButton(
                      onPressed: () => setState(() => _mobileSearchOpen = true),
                      tooltip: '搜索歌单内歌曲'.tr,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.search_rounded, size: 22),
                    ),
                  PopupMenuButton<String>(
                    tooltip: '排序'.tr,
                    icon: const Icon(Icons.sort_rounded, size: 22),
                    onSelected: (value) {
                      if (value == 'default') {
                        controller.resetSort();
                      } else {
                        controller.toggleSort(value);
                      }
                    },
                    itemBuilder: (_) => [
                      _sortMenuItem('default', '默认排序'.tr),
                      _sortMenuItem('name', '按歌名'.tr),
                      _sortMenuItem('author', '按歌手'.tr),
                      _sortMenuItem('album', '按专辑'.tr),
                      _sortMenuItem('time', '按时长'.tr),
                    ],
                  ),
                ],
              ],
            ),
            if (!widget.isWide && (_mobileSearchOpen || searchQuery.isNotEmpty))
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 4, 8, 4),
                child: Row(
                  children: [
                    Expanded(child: _buildSearchField(autofocus: true)),
                    IconButton(
                      onPressed: () {
                        _searchController.clear();
                        controller.searchQuery.value = '';
                        setState(() => _mobileSearchOpen = false);
                      },
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ),
          ],
        );
      }),
    );
  }

  PopupMenuItem<String> _sortMenuItem(String value, String label) {
    return PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Obx(
        () => Row(
          children: [
            SizedBox(
              width: 20,
              child: controller.sortField.value == value
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
            ),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: () => controller.refreshPlaylist(widget.id),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          ...widget.headerSlivers,
          SliverToBoxAdapter(child: _buildToolbar(context)),
          if (widget.isWide)
            Obx(() {
              if (controller.playlist.isEmpty) {
                return const SliverToBoxAdapter(child: SizedBox.shrink());
              }
              return SliverPersistentHeader(
                pinned: true,
                delegate: _PlaylistHeaderDelegate(
                  backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                  controller: controller,
                ),
              );
            }),
          Obx(() {
            final playingHash =
                musicController.audioService.currentSong.value?.hash;
            final list = controller.displayPlaylist;
            final len = list.length;

            if (controller.isInitialLoading.value &&
                controller.playlist.isEmpty) {
              return const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              );
            }

            if (controller.isFailed.value && controller.playlist.isEmpty) {
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 40,
                        color: Colors.grey,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '歌单加载失败'.tr,
                        style: const TextStyle(color: Colors.grey),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        onPressed: () => controller.refreshPlaylist(widget.id),
                        child: Text('重试'.tr),
                      ),
                    ],
                  ),
                ),
              );
            }

            if (len == 0) {
              final searching = controller.searchQuery.value.trim().isNotEmpty;
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    searching ? '未找到匹配的歌曲'.tr : '歌单内暂无歌曲'.tr,
                    style: TextStyle(
                      color: Theme.of(context).textTheme.bodySmall?.color,
                    ),
                  ),
                ),
              );
            }

            return SliverList(
              delegate: SliverChildBuilderDelegate((context, index) {
                final item = list[index];
                final heroTag =
                    'playlist_song_${identityHashCode(this)}_${item.hash}_$index';
                final row = _PlaylistSongRow(
                  key: ValueKey('playlist_row_${item.hash}_$index'),
                  index: index,
                  song: item,
                  isWide: widget.isWide,
                  showDurationOnMobile: MediaQuery.sizeOf(context).width >= 380,
                  isPlaying: item.hash == playingHash,
                  heroTag: heroTag,
                  onTap: () => _playAt(list, index, artworkHeroTag: heroTag),
                  onLongPress: () => _showSongOptions(
                    context,
                    item,
                    index,
                    list,
                    artworkHeroTag: heroTag,
                  ),
                  onMoreTap: (buttonContext) {
                    Offset? pos;
                    final box = buttonContext.findRenderObject() as RenderBox?;
                    if (box != null && box.hasSize) {
                      pos = box.localToGlobal(Offset(0, box.size.height));
                    }
                    _showSongOptions(
                      context,
                      item,
                      index,
                      list,
                      globalPosition: pos,
                      artworkHeroTag: heroTag,
                    );
                  },
                  onSecondaryTapUp: (details) => _showSongOptions(
                    context,
                    item,
                    index,
                    list,
                    globalPosition: details.globalPosition,
                    artworkHeroTag: heroTag,
                  ),
                );
                return row;
              }, childCount: len),
            );
          }),
          SliverToBoxAdapter(
            child: Obx(() {
              final loadingMore = controller.isLoadingMore.value;
              return Padding(
                padding: EdgeInsets.only(
                  top: loadingMore ? 14 : 0,
                  bottom: (widget.isWide ? 36 : 24) + bottomPadding,
                ),
                child: loadingMore
                    ? Center(
                        child: Text(
                          '正在加载更多...'.tr,
                          style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).textTheme.bodySmall?.color,
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _SongMenuAction {
  final String key;
  final IconData icon;
  final String label;
  const _SongMenuAction(this.key, this.icon, this.label);
}

class _PlaylistHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Color backgroundColor;
  final PlaylistController controller;

  _PlaylistHeaderDelegate({
    required this.backgroundColor,
    required this.controller,
  });

  @override
  double get minExtent => 40;

  @override
  double get maxExtent => 40;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final textColor = Theme.of(context).textTheme.bodySmall?.color;
    return Material(
      color: backgroundColor,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).dividerColor.withValues(alpha: 0.5),
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 40,
              child: Center(
                child: Text(
                  '#',
                  style: TextStyle(fontSize: 12, color: textColor),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const SizedBox(width: 52),
            Expanded(flex: 3, child: _headerCell(context, '歌名'.tr, 'name')),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: _headerCell(context, '歌手'.tr, 'author')),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: _headerCell(context, '专辑'.tr, 'album')),
            const SizedBox(width: 8),
            SizedBox(
              width: 64,
              child: Align(
                alignment: Alignment.centerRight,
                child: _headerCell(context, '时间'.tr, 'time', alignEnd: true),
              ),
            ),
            const SizedBox(width: 44),
          ],
        ),
      ),
    );
  }

  Widget _headerCell(
    BuildContext context,
    String label,
    String field, {
    bool alignEnd = false,
  }) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final textColor = Theme.of(context).textTheme.bodySmall?.color;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => controller.toggleSort(field),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Obx(() {
          final active = controller.sortField.value == field;
          final asc = controller.sortAscending.value;
          final effectiveColor = active ? primaryColor : textColor;
          return Align(
            alignment: alignEnd ? Alignment.centerRight : Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: effectiveColor,
                  ),
                ),
                if (active)
                  Icon(
                    asc
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    size: 13,
                    color: effectiveColor,
                  )
                else
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 13,
                    color: effectiveColor?.withValues(alpha: 0.55),
                  ),
              ],
            ),
          );
        }),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PlaylistHeaderDelegate oldDelegate) {
    return oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.controller != controller;
  }
}

class _SongBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _SongBadge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      margin: const EdgeInsets.only(left: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.85), width: 0.8),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9,
          color: color,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
    );
  }
}

class _SongCover extends StatelessWidget {
  final String url;
  final double size;
  const _SongCover({required this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size,
      height: size,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(
        Icons.music_note_rounded,
        size: size * 0.45,
        color: Colors.grey,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: url.isEmpty
          ? placeholder
          : CachedNetworkImage(
              imageUrl: url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              placeholder: (_, _) => placeholder,
              errorWidget: (_, _, _) => placeholder,
            ),
    );
  }
}

class _PlaylistSongRow extends StatelessWidget {
  final int index;
  final SongItemStruct song;
  final bool isWide;
  final bool showDurationOnMobile;
  final bool isPlaying;
  final String heroTag;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueChanged<BuildContext> onMoreTap;
  final GestureTapUpCallback onSecondaryTapUp;

  const _PlaylistSongRow({
    super.key,
    required this.index,
    required this.song,
    required this.isWide,
    required this.showDurationOnMobile,
    required this.isPlaying,
    required this.heroTag,
    required this.onTap,
    required this.onLongPress,
    required this.onMoreTap,
    required this.onSecondaryTapUp,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final subColor = theme.textTheme.bodySmall?.color;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTapUp: onSecondaryTapUp,
      hoverColor: primary.withValues(alpha: 0.07),
      child: Container(
        padding: isWide
            ? const EdgeInsets.symmetric(horizontal: 20, vertical: 10)
            : const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: isPlaying ? primary.withValues(alpha: 0.06) : null,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.3),
              width: 0.5,
            ),
          ),
        ),
        child: isWide
            ? _buildWideRow(primary, subColor)
            : _buildMobileRow(primary, subColor),
      ),
    );
  }

  Widget _buildIndex(Color primary, Color? subColor) {
    return SizedBox(
      width: isWide ? 40 : 24,
      child: Center(
        child: isPlaying
            ? Icon(Icons.volume_up_rounded, size: 16, color: primary)
            : Text(
                '${index + 1}',
                style: TextStyle(fontSize: 12, color: subColor),
              ),
      ),
    );
  }

  Widget _buildBadges() {
    final badges = <Widget>[
      if (song.privilege > 0)
        const _SongBadge(text: 'VIP', color: Colors.orange),
      if (song.is_sq)
        const _SongBadge(text: 'SQ', color: Colors.blue)
      else if (song.is_hq)
        const _SongBadge(text: 'HQ', color: Colors.blue),
      if (song.mvhash.isNotEmpty)
        GestureDetector(
          onTap: () => Get.toNamed(
            '/mv',
            arguments: {'hash': song.mvhash, 'title': song.name},
          ),
          child: const MouseRegion(
            cursor: SystemMouseCursors.click,
            child: _SongBadge(text: 'MV', color: Colors.pink),
          ),
        ),
    ];
    if (badges.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: badges);
  }

  Widget _buildMoreButton(Color? subColor) {
    return Builder(
      builder: (btnCtx) => IconButton(
        onPressed: () => onMoreTap(btnCtx),
        icon: Icon(
          isWide ? Icons.more_horiz_rounded : Icons.more_vert_rounded,
          size: 20,
          color: subColor,
        ),
        tooltip: '更多'.tr,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        padding: EdgeInsets.zero,
      ),
    );
  }

  Widget _buildHeroCover(double size, {bool showPlayingOverlay = false}) {
    final artwork = PlayerArtworkHero(
      tag: heroTag,
      radius: 8,
      imageUrl: song.cover,
    );
    return SizedBox.square(
      dimension: size,
      child: showPlayingOverlay && isPlaying
          ? Stack(
              fit: StackFit.expand,
              children: [
                artwork,
                IgnorePointer(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.38),
                    child: Icon(
                      Icons.equalizer_rounded,
                      color: Colors.white,
                      size: size * 0.45,
                    ),
                  ),
                ),
              ],
            )
          : artwork,
    );
  }

  Widget _buildWideRow(Color primary, Color? subColor) {
    return Row(
      children: [
        _buildIndex(primary, subColor),
        const SizedBox(width: 4),
        _buildHeroCover(44),
        const SizedBox(width: 8),
        Expanded(
          flex: 3,
          child: Row(
            children: [
              Flexible(
                child: Text(
                  song.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: isPlaying ? FontWeight.w600 : FontWeight.w400,
                    color: isPlaying ? primary : null,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _buildBadges(),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Text(
            song.author,
            style: TextStyle(fontSize: 13, color: subColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: Text(
            song.album.isEmpty ? '-' : song.album,
            style: TextStyle(fontSize: 13, color: subColor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          child: Text(
            formatSongDuration(song.timelen),
            style: TextStyle(fontSize: 12, color: subColor),
            textAlign: TextAlign.right,
          ),
        ),
        SizedBox(width: 44, child: Center(child: _buildMoreButton(subColor))),
      ],
    );
  }

  Widget _buildMobileRow(Color primary, Color? subColor) {
    return Row(
      children: [
        _buildHeroCover(46, showPlayingOverlay: true),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                song.name,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: isPlaying ? primary : null,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      song.author,
                      style: TextStyle(fontSize: 12, color: subColor),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _buildBadges(),
                ],
              ),
            ],
          ),
        ),
        if (showDurationOnMobile)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(
              formatSongDuration(song.timelen),
              style: TextStyle(fontSize: 11.5, color: subColor),
            ),
          ),
        const SizedBox(width: 2),
        _buildMoreButton(subColor),
      ],
    );
  }
}

/// 可展开/收起的简介文本（按真实行高计算，修复固定像素高度裁出半行的问题）
class ExpandText extends StatefulWidget {
  final String content;
  final TextStyle? style;
  final int numLines;

  const ExpandText({
    super.key,
    required this.content,
    this.style,
    this.numLines = 2,
  });

  @override
  State<ExpandText> createState() => _ExpandTextState();
}

class _ExpandTextState extends State<ExpandText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(
      context,
    ).style.merge(widget.style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 32;
        final painter = TextPainter(
          text: TextSpan(text: widget.content, style: effectiveStyle),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: maxWidth);
        final hasOverflow =
            painter.computeLineMetrics().length > widget.numLines;
        final primary = Theme.of(context).colorScheme.primary;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.content,
              style: widget.style,
              maxLines: (_expanded || !hasOverflow) ? null : widget.numLines,
              overflow: (_expanded || !hasOverflow)
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
            if (hasOverflow)
              InkWell(
                onTap: () => setState(() => _expanded = !_expanded),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _expanded ? '收起'.tr : '展开'.tr,
                        style: TextStyle(fontSize: 12, color: primary),
                      ),
                      Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: primary,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
