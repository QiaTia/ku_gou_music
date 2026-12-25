import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import '../../controllers/music_controller.dart';

/// 当前播放队列页（路由 `/playlist`）
class CurrentPlaylistScreen extends StatefulWidget {
  const CurrentPlaylistScreen({super.key});

  @override
  State<CurrentPlaylistScreen> createState() => _CurrentPlaylistScreenState();
}

class _CurrentPlaylistScreenState extends State<CurrentPlaylistScreen> {
  final MusicController controller = Get.find<MusicController>();
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToCurrent());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _jumpToCurrent() {
    if (!_scrollController.hasClients || controller.playlist.isEmpty) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final target = (controller.currentSongIndex * 76.0 - 120).clamp(
      0.0,
      maxScroll,
    );
    _scrollController.jumpTo(target);
  }

  Future<void> _playAt(int index, {bool popOnSuccess = false}) async {
    final ok = await controller.playSong(index);
    if (!mounted) return;
    if (!ok) {
      final reason = controller.audioService.lastUrlError;
      Get.snackbar(
        '播放失败'.tr,
        reason ?? '无法获取歌曲资源，可能为 VIP 歌曲或暂无版权'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    if (popOnSuccess && Navigator.of(context).canPop()) {
      Get.back();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Obx(() {
          final title = '播放列表'.tr;
          return Text(
            controller.playlist.isEmpty
                ? title
                : '$title (${controller.playlist.length})',
          );
        }),
        actions: [
          Obx(
            () => controller.playlist.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    icon: const Icon(Icons.delete_sweep_rounded),
                    tooltip: '清空列表'.tr,
                    onPressed: () => controller.clearPlaylist(),
                  ),
          ),
        ],
      ),
      body: Obx(() {
        final list = controller.playlist.toList();
        final currentIndex = controller.currentSongIndex;

        if (list.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.queue_music_rounded,
                  size: 72,
                  color: accent.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 18),
                Text(
                  '播放列表为空'.tr,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '选择歌曲开始播放'.tr,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.textTheme.bodySmall?.color?.withValues(
                      alpha: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 24),
          itemCount: list.length,
          itemBuilder: (context, index) {
            final song = list[index];
            final isCurrent = index == currentIndex;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Material(
                color: isCurrent
                    ? accent.withValues(alpha: 0.1)
                    : (isDark
                          ? Colors.white.withValues(alpha: 0.03)
                          : Colors.white),
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _CoverThumb(coverUrl: song.cover),
                          if (isCurrent)
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.45),
                              child: Icon(
                                Icons.equalizer_rounded,
                                color: accent,
                                size: 22,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          song.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isCurrent ? accent : null,
                            fontWeight: isCurrent
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (song.is_sq || song.is_hq) ...[
                        const SizedBox(width: 6),
                        _MiniQualityBadge(isSq: song.is_sq, accent: accent),
                      ],
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      song.author.isEmpty ? '未知艺术家'.tr : song.author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.textTheme.bodyMedium?.color?.withValues(
                          alpha: 0.55,
                        ),
                      ),
                    ),
                  ),
                  trailing: Text(
                    formatMilliseconds(song.timelen),
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.textTheme.bodyMedium?.color?.withValues(
                        alpha: 0.5,
                      ),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  onTap: () => _playAt(index),
                  onLongPress: () => _showSongOptions(song, index),
                ),
              ),
            );
          },
        );
      }),
    );
  }

  void _showSongOptions(SongItemStruct song, int index) {
    final isDark = Theme.of(Get.context!).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF222634) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF1D2230);
    final subColor = isDark ? Colors.white70 : Colors.black54;

    Get.bottomSheet(
      SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: subColor.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: _CoverThumb(coverUrl: song.cover),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.author.isEmpty ? '未知艺术家'.tr : song.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: subColor, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: Icon(Icons.play_arrow_rounded, color: textColor),
                title: Text('立即播放'.tr, style: TextStyle(color: textColor)),
                onTap: () {
                  Get.back();
                  _playAt(index, popOnSuccess: false);
                },
              ),
              ListTile(
                leading: Icon(Icons.favorite_border_rounded, color: textColor),
                title: Text('喜欢'.tr, style: TextStyle(color: textColor)),
                onTap: () {
                  Get.back();
                  collectSongToLike(song);
                },
              ),
              ListTile(
                leading: Icon(Icons.close_rounded, color: subColor),
                title: Text('取消'.tr, style: TextStyle(color: subColor)),
                onTap: () => Get.back(),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverThumb extends StatelessWidget {
  final String coverUrl;

  const _CoverThumb({required this.coverUrl});

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: const Color(0xFF2A3040),
      child: const Icon(
        Icons.music_note_rounded,
        color: Colors.white54,
        size: 24,
      ),
    );
    if (coverUrl.isEmpty) return fallback;
    return CachedNetworkImage(
      imageUrl: coverUrl,
      fit: BoxFit.cover,
      placeholder: (_, _) => fallback,
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _MiniQualityBadge extends StatelessWidget {
  final bool isSq;
  final Color accent;

  const _MiniQualityBadge({required this.isSq, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: accent.withValues(alpha: 0.7), width: 0.8),
      ),
      child: Text(
        isSq ? 'SQ' : 'HQ',
        style: TextStyle(
          color: accent,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    );
  }
}
