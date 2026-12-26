import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike, formatSongDuration;
import 'package:ku_gou_music/views/playlist/playlist_download.dart';

/// 当前播放队列页（移动端路由 `/playlist`）
class CurrentPlaylistScreen extends StatelessWidget {
  const CurrentPlaylistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: const _PlaylistQueuePanel(isPopup: false),
          ),
        ),
      ),
    );
  }
}

/// 在桌面底部队列按钮上方弹出播放队列，点击弹窗外部即可关闭。
Future<void> showCurrentPlaylistPopup(
  BuildContext context, {
  BuildContext? anchorContext,
}) async {
  final overlayState = Overlay.of(context, rootOverlay: true);
  final overlayBox = overlayState.context.findRenderObject() as RenderBox?;
  final anchorBox = anchorContext?.findRenderObject() as RenderBox?;

  Offset? anchorTopLeft;
  double anchorWidth = 0;
  if (overlayBox != null &&
      anchorBox != null &&
      anchorBox.attached &&
      anchorBox.hasSize) {
    anchorTopLeft = anchorBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    anchorWidth = anchorBox.size.width;
  }

  await showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.12),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final size = MediaQuery.sizeOf(dialogContext);
      final topInset = MediaQuery.paddingOf(dialogContext).top;
      final panelWidth = math.min(390.0, math.max(280.0, size.width - 32));
      final bottom = anchorTopLeft != null
          ? size.height - anchorTopLeft.dy + 8
          : 108.0;
      final availableHeight = size.height - bottom - topInset - 24;
      final rightAnchor = anchorTopLeft != null
          ? anchorTopLeft.dx + anchorWidth
          : size.width - 20;
      final maxLeft = math.max(16.0, size.width - panelWidth - 16);
      final left = (rightAnchor - panelWidth).clamp(16.0, maxLeft).toDouble();
      final musicController = Get.find<MusicController>();

      return Obx(() {
        final isEmpty = musicController.playlist.isEmpty;
        // 空队列使用紧凑高度，非空队列限制最大高度，避免弹窗顶部贴近窗口上沿。
        final preferredHeight = isEmpty
            ? math.min(300.0, size.height * 0.46)
            : math.min(440.0, size.height * 0.6);
        final panelHeight = math.min(
          preferredHeight,
          math.max(160.0, availableHeight),
        );
        final safeBottom = math.min(
          bottom,
          math.max(16.0, size.height - topInset - panelHeight - 16),
        );

        return Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              left: left,
              bottom: safeBottom,
              width: panelWidth,
              height: panelHeight,
              child: Material(
                key: const ValueKey('currentPlaylistPopup'),
                color: Theme.of(dialogContext).colorScheme.surface,
                elevation: 24,
                shadowColor: Colors.black.withValues(alpha: 0.28),
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: Theme.of(
                      dialogContext,
                    ).colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: _PlaylistQueuePanel(
                  isPopup: true,
                  onClose: () => Navigator.of(dialogContext).pop(),
                ),
              ),
            ),
          ],
        );
      });
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.04),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _PlaylistQueuePanel extends StatefulWidget {
  final bool isPopup;
  final VoidCallback? onClose;

  const _PlaylistQueuePanel({required this.isPopup, this.onClose});

  @override
  State<_PlaylistQueuePanel> createState() => _PlaylistQueuePanelState();
}

class _PlaylistQueuePanelState extends State<_PlaylistQueuePanel> {
  final MusicController controller = Get.find<MusicController>();
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  double get _itemExtent => widget.isPopup ? 68 : 78;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToCurrent());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<_QueueEntry> _filteredEntries(List<SongItemStruct> songs) {
    final keyword = _query.trim().toLowerCase();
    final entries = <_QueueEntry>[];
    for (var i = 0; i < songs.length; i++) {
      final song = songs[i];
      if (keyword.isEmpty ||
          song.name.toLowerCase().contains(keyword) ||
          song.author.toLowerCase().contains(keyword) ||
          song.album.toLowerCase().contains(keyword)) {
        entries.add(_QueueEntry(index: i, song: song));
      }
    }
    return entries;
  }

  void _jumpToCurrent() {
    if (!_scrollController.hasClients || controller.playlist.isEmpty) return;
    final entries = _filteredEntries(controller.playlist);
    final visibleIndex = entries.indexWhere(
      (entry) => entry.index == controller.currentSongIndex,
    );
    if (visibleIndex < 0) return;
    final position = _scrollController.position;
    final target =
        (visibleIndex * _itemExtent + 8 - position.viewportDimension * 0.35)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble();
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Future<void> _playAt(int index, {bool forcePlay = false}) async {
    if (index < 0 || index >= controller.playlist.length) return;
    if (!forcePlay && index == controller.currentSongIndex) {
      await controller.togglePlayPause();
      return;
    }
    final ok = await controller.playSong(index);
    if (!mounted || ok) return;
    Get.snackbar(
      '播放失败'.tr,
      controller.audioService.lastUrlError ?? '无法获取歌曲资源，可能为 VIP 歌曲或暂无版权'.tr,
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return ColoredBox(
      color: widget.isPopup
          ? Colors.transparent
          : theme.scaffoldBackgroundColor,
      child: Column(
        children: [
          _buildHeader(theme, accent),
          Obx(() {
            if (controller.playlist.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: EdgeInsets.fromLTRB(
                widget.isPopup ? 14 : 16,
                0,
                widget.isPopup ? 14 : 16,
                10,
              ),
              child: _buildSearchField(theme),
            );
          }),
          Divider(
            height: 1,
            thickness: 1,
            color: theme.dividerColor.withValues(alpha: 0.35),
          ),
          Expanded(
            child: Obx(() {
              final list = controller.playlist.toList();
              final currentIndex = controller.currentSongIndex;
              final isPlaying = controller.isPlaying;
              final entries = _filteredEntries(list);

              if (list.isEmpty) {
                return _buildEmptyState(
                  theme,
                  accent,
                  icon: Icons.queue_music_rounded,
                  title: '播放列表为空'.tr,
                  subtitle: '选择歌曲开始播放'.tr,
                );
              }

              if (entries.isEmpty) {
                return _buildEmptyState(
                  theme,
                  accent,
                  icon: Icons.search_off_rounded,
                  title: '未找到匹配的歌曲'.tr,
                  subtitle: '',
                );
              }

              return ListView.builder(
                key: const ValueKey('queueListView'),
                controller: _scrollController,
                itemExtent: _itemExtent,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
                itemCount: entries.length,
                itemBuilder: (context, position) {
                  final entry = entries[position];
                  return _QueueSongTile(
                    key: ValueKey('queue_${entry.index}_${entry.song.hash}'),
                    song: entry.song,
                    isCurrent: entry.index == currentIndex,
                    isPlaying: entry.index == currentIndex && isPlaying,
                    isPopup: widget.isPopup,
                    onTap: () => _playAt(entry.index),
                    onPlayNow: () => _playAt(entry.index, forcePlay: true),
                    onOptions: (buttonContext, globalPosition) =>
                        _showSongOptions(
                          entry.song,
                          entry.index,
                          buttonContext: buttonContext,
                          globalPosition: globalPosition,
                        ),
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, Color accent) {
    final onSurface = theme.colorScheme.onSurface;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.isPopup ? 8 : 12,
        widget.isPopup ? 10 : 8,
        widget.isPopup ? 8 : 12,
        10,
      ),
      child: Row(
        children: [
          if (widget.isPopup)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Icon(Icons.queue_music_rounded, color: accent, size: 22),
            )
          else
            IconButton(
              onPressed: () => Get.back(),
              tooltip: '返回'.tr,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          const SizedBox(width: 4),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '播放列表'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: widget.isPopup ? 16 : 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Obx(() {
                  final count = controller.playlist.length;
                  if (count == 0) return const SizedBox.shrink();
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: accent,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          Obx(() {
            if (controller.playlist.isEmpty) return const SizedBox.shrink();
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  onPressed: _jumpToCurrent,
                  tooltip: '定位到当前播放'.tr,
                  icon: Icon(
                    Icons.my_location_rounded,
                    size: 19,
                    color: onSurface.withValues(alpha: 0.68),
                  ),
                ),
                IconButton(
                  onPressed: controller.clearPlaylist,
                  tooltip: '清空列表'.tr,
                  icon: Icon(
                    Icons.delete_sweep_rounded,
                    size: 21,
                    color: onSurface.withValues(alpha: 0.72),
                  ),
                ),
              ],
            );
          }),
          if (widget.isPopup)
            IconButton(
              onPressed: widget.onClose,
              tooltip: '关闭播放列表'.tr,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: onSurface.withValues(alpha: 0.72),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchField(ThemeData theme) {
    final hintColor = theme.textTheme.bodySmall?.color;
    return SizedBox(
      height: 38,
      child: TextField(
        key: const ValueKey('queueSearchField'),
        controller: _searchController,
        onChanged: (value) => setState(() => _query = value),
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜索队列歌曲'.tr,
          hintStyle: TextStyle(fontSize: 12.5, color: hintColor),
          prefixIcon: Icon(Icons.search_rounded, size: 18, color: hintColor),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 34,
            minHeight: 34,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  onPressed: _clearSearch,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          filled: true,
          fillColor: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.55,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(
              color: theme.colorScheme.primary.withValues(alpha: 0.45),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    ThemeData theme,
    Color accent, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.09),
              ),
              child: Icon(icon, size: 34, color: accent.withValues(alpha: 0.7)),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.textTheme.bodySmall?.color?.withValues(
                    alpha: 0.65,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showSongOptions(
    SongItemStruct song,
    int index, {
    BuildContext? buttonContext,
    Offset? globalPosition,
  }) {
    final actions = <_QueueAction>[
      _QueueAction('play', Icons.play_arrow_rounded, '立即播放'.tr),
      _QueueAction('like', Icons.favorite_border_rounded, '收藏到「我喜欢」'.tr),
      _QueueAction('share', Icons.share_outlined, '分享'.tr),
      if (song.mvhash.isNotEmpty)
        _QueueAction('mv', Icons.music_video_outlined, '播放MV'.tr),
    ];

    void runAction(String key) {
      switch (key) {
        case 'play':
          _playAt(index, forcePlay: true);
          break;
        case 'like':
          collectSongToLike(song);
          break;
        case 'share':
          if (!mounted) return;
          copyShareText(
            context,
            '${song.author} - ${song.name}\n${songShareUrl(song)}',
          );
          break;
        case 'mv':
          Get.toNamed(
            '/mv',
            arguments: {'hash': song.mvhash, 'title': song.name},
          );
          break;
      }
    }

    if (widget.isPopup || MediaQuery.sizeOf(context).width >= 800) {
      final overlayState = Overlay.of(context);
      final overlayBox = overlayState.context.findRenderObject() as RenderBox;
      var pos = globalPosition;
      final buttonBox = buttonContext?.findRenderObject() as RenderBox?;
      if (pos == null && buttonBox != null && buttonBox.hasSize) {
        pos = buttonBox.localToGlobal(Offset(0, buttonBox.size.height));
      }
      pos ??= overlayBox.localToGlobal(
        Offset(overlayBox.size.width * 0.6, overlayBox.size.height * 0.4),
      );
      final relativePos = pos - overlayBox.localToGlobal(Offset.zero);

      showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(
          relativePos.dx,
          relativePos.dy,
          overlayBox.size.width - relativePos.dx,
          overlayBox.size.height - relativePos.dy,
        ),
        items: [
          for (final item in actions)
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

    final theme = Theme.of(context);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox.square(
                        dimension: 48,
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
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            song.author.isEmpty ? '未知艺术家'.tr : song.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              for (final item in actions)
                ListTile(
                  leading: Icon(item.icon, size: 21),
                  title: Text(item.label, style: const TextStyle(fontSize: 14)),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    Future.delayed(
                      const Duration(milliseconds: 120),
                      () => runAction(item.key),
                    );
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

class _QueueEntry {
  final int index;
  final SongItemStruct song;
  const _QueueEntry({required this.index, required this.song});
}

class _QueueAction {
  final String key;
  final IconData icon;
  final String label;
  const _QueueAction(this.key, this.icon, this.label);
}

class _QueueSongTile extends StatefulWidget {
  final SongItemStruct song;
  final bool isCurrent;
  final bool isPlaying;
  final bool isPopup;
  final VoidCallback onTap;
  final VoidCallback onPlayNow;
  final void Function(BuildContext buttonContext, Offset? globalPosition)
  onOptions;

  const _QueueSongTile({
    super.key,
    required this.song,
    required this.isCurrent,
    required this.isPlaying,
    required this.isPopup,
    required this.onTap,
    required this.onPlayNow,
    required this.onOptions,
  });

  @override
  State<_QueueSongTile> createState() => _QueueSongTileState();
}

class _QueueSongTileState extends State<_QueueSongTile> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final song = widget.song;
    final subColor = onSurface.withValues(alpha: 0.56);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: widget.isCurrent
              ? accent.withValues(alpha: 0.11)
              : (_hovering
                    ? onSurface.withValues(alpha: 0.05)
                    : Colors.transparent),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: () => widget.onOptions(context, null),
            onSecondaryTapUp: (details) =>
                widget.onOptions(context, details.globalPosition),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: SizedBox.square(
                      dimension: widget.isPopup ? 44 : 50,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _CoverThumb(coverUrl: song.cover),
                          if (widget.isCurrent)
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.42),
                              child: Icon(
                                widget.isPlaying
                                    ? Icons.equalizer_rounded
                                    : Icons.play_arrow_rounded,
                                color: accent,
                                size: 22,
                              ),
                            )
                          else if (_hovering)
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.32),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                song.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: widget.isPopup ? 13.5 : 14.5,
                                  fontWeight: widget.isCurrent
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: widget.isCurrent ? accent : null,
                                ),
                              ),
                            ),
                            if (song.is_sq || song.is_hq) ...[
                              const SizedBox(width: 5),
                              _MiniQualityBadge(
                                isSq: song.is_sq,
                                accent: accent,
                              ),
                            ],
                            if (song.privilege > 0) ...[
                              const SizedBox(width: 5),
                              const _MiniTextBadge(
                                text: 'VIP',
                                color: Colors.orange,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          song.author.isEmpty ? '未知艺术家'.tr : song.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: subColor),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: widget.isPopup ? 94 : 100,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          formatSongDuration(song.timelen),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: subColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Builder(
                          builder: (menuContext) => IconButton(
                            onPressed: () {
                              final box =
                                  menuContext.findRenderObject() as RenderBox?;
                              final pos = box != null && box.hasSize
                                  ? box.localToGlobal(
                                      Offset(0, box.size.height),
                                    )
                                  : null;
                              widget.onOptions(menuContext, pos);
                            },
                            tooltip: '更多'.tr,
                            padding: EdgeInsets.zero,
                            style: IconButton.styleFrom(
                              minimumSize: const Size(24, 32),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            constraints: const BoxConstraints.tightFor(
                              width: 24,
                              height: 32,
                            ),
                            icon: Icon(
                              Icons.more_vert_rounded,
                              size: 17,
                              color: subColor,
                            ),
                          ),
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
        size: 22,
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

class _MiniTextBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _MiniTextBadge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: 0.8), width: 0.8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          height: 1.1,
        ),
      ),
    );
  }
}

class _MiniQualityBadge extends StatelessWidget {
  final bool isSq;
  final Color accent;

  const _MiniQualityBadge({required this.isSq, required this.accent});

  @override
  Widget build(BuildContext context) {
    return _MiniTextBadge(text: isSq ? 'SQ' : 'HQ', color: accent);
  }
}
