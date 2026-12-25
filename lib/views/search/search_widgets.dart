part of 'search.dart';

/// 网络图片加载失败或地址为空时的统一占位处理，自动升级 https
Widget _coverImage(String url, {int size = 240, required Widget placeholder}) {
  if (url.trim().isEmpty) return placeholder;
  return CachedNetworkImage(
    imageUrl: getImageUri(url, size: size),
    fit: BoxFit.cover,
    fadeInDuration: Duration.zero,
    fadeOutDuration: Duration.zero,
    placeholder: (_, _) => placeholder,
    errorWidget: (_, _, _) => placeholder,
  );
}

Widget _placeholderBox(BuildContext context, IconData icon, double iconSize) {
  final scheme = Theme.of(context).colorScheme;
  return ColoredBox(
    color: scheme.onSurface.withValues(alpha: 0.06),
    child: Center(
      child: Icon(
        icon,
        size: iconSize,
        color: scheme.onSurface.withValues(alpha: 0.3),
      ),
    ),
  );
}

class _HistoryChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _HistoryChip({
    required this.label,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Material(
        color: scheme.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 8, 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: scheme.onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 单曲列表项
class _SongListItem extends StatefulWidget {
  final SearchSongInfo song;
  final int? index;
  final bool showIndex;
  final bool compact;

  const _SongListItem({
    required this.song,
    this.index,
    this.showIndex = false,
    this.compact = false,
  });

  @override
  State<_SongListItem> createState() => _SongListItemState();
}

class _SongListItemState extends State<_SongListItem> {
  bool _hovering = false;

  Future<void> _play() async {
    final music = Get.find<MusicController>();
    try {
      final ok = await music.addAndPlaySong(_searchSongToItem(widget.song));
      if (!ok && mounted) {
        _showTipSnackBar(
          context,
          music.audioService.lastUrlError ?? '暂时无法播放该歌曲'.tr,
        );
      }
    } catch (_) {
      if (mounted) _showTipSnackBar(context, '暂时无法播放该歌曲'.tr);
    }
  }

  void _openMv() {
    if (widget.song.mvHash.isEmpty) return;
    Get.toNamed(
      '/mv',
      arguments: {
        'hash': widget.song.mvHash,
        'title': widget.song.displaySongName,
      },
    );
  }

  Future<void> _showMenu({Offset? position}) async {
    final song = widget.song;
    final item = _searchSongToItem(song);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onSurface = scheme.onSurface;
    final isCompact = MediaQuery.sizeOf(context).width < 640;

    final actions = <(String, IconData, String)>[
      ('play', Icons.play_arrow_rounded, '立即播放'.tr),
      ('next', Icons.queue_play_next_rounded, '下一首播放'.tr),
      ('queue', Icons.playlist_add_rounded, '添加到播放列表'.tr),
      ('playlist', Icons.library_add_rounded, '添加到歌单'.tr),
      ('like', Icons.favorite_border_rounded, '收藏'.tr),
      if (song.mvHash.isNotEmpty)
        ('mv', Icons.ondemand_video_rounded, '播放MV'.tr),
    ];

    String? selected;
    if (isCompact) {
      selected = await showModalBottomSheet<String>(
        context: context,
        useRootNavigator: true,
        backgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetContext) {
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: _coverImage(
                              song.coverUrl150,
                              size: 120,
                              placeholder: _placeholderBox(
                                sheetContext,
                                Icons.music_note_rounded,
                                20,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.displaySongName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: onSurface,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                song.displayArtistName,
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
                      ],
                    ),
                  ),
                  Divider(height: 1, color: onSurface.withValues(alpha: 0.08)),
                  for (final entry in actions)
                    ListTile(
                      dense: true,
                      leading: Icon(entry.$2, size: 20),
                      title: Text(
                        entry.$3,
                        style: const TextStyle(fontSize: 14),
                      ),
                      onTap: () => Navigator.of(sheetContext).pop(entry.$1),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      );
    } else {
      var anchor = position;
      if (anchor == null) {
        final box = context.findRenderObject() as RenderBox?;
        anchor = box != null
            ? box.localToGlobal(Offset(box.size.width - 96, box.size.height))
            : Offset.zero;
      }
      final anchorOffset = anchor;
      final menuWidth = 208.0;
      final menuHeight = actions.length * 40.0 + 16;

      selected = await showGeneralDialog<String>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        barrierColor: Colors.transparent,
        transitionDuration: Duration.zero,
        pageBuilder: (dialogContext, _, _) {
          final screenSize = MediaQuery.sizeOf(dialogContext);
          final bottomLimit = screenSize.height - BottomControl.barHeight - 12;
          final topLimit = MediaQuery.paddingOf(dialogContext).top + 8;
          final maxTop = math.max(topLimit, bottomLimit - menuHeight);

          var top = anchorOffset.dy + menuHeight + 8 <= bottomLimit
              ? anchorOffset.dy
              : anchorOffset.dy - menuHeight - 4;
          top = top.clamp(topLimit, maxTop).toDouble();
          final left = (anchorOffset.dx - 12)
              .clamp(12.0, math.max(12.0, screenSize.width - menuWidth - 12))
              .toDouble();

          return Stack(
            children: [
              Positioned(
                left: left,
                top: top,
                child: Material(
                  color: scheme.surface,
                  elevation: 12,
                  shadowColor: Colors.black.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: menuWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final entry in actions)
                            InkWell(
                              onTap: () => Navigator.of(
                                dialogContext,
                                rootNavigator: true,
                              ).pop(entry.$1),
                              child: SizedBox(
                                height: 40,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        entry.$2,
                                        size: 18,
                                        color: onSurface.withValues(alpha: 0.8),
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        entry.$3,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          color: onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    if (!mounted || selected == null) return;
    final music = Get.find<MusicController>();
    switch (selected) {
      case 'play':
        await _play();
        break;
      case 'next':
        unawaited(music.insertNextPlay(item));
        if (context.mounted) _showTipSnackBar(context, '已加入下一首播放'.tr);
        break;
      case 'queue':
        unawaited(music.addToPlaylist(item));
        if (context.mounted) _showTipSnackBar(context, '已加入播放列表'.tr);
        break;
      case 'playlist':
        if (context.mounted) showAddToPlaylistDialog(context, item);
        break;
      case 'like':
        unawaited(collectSongToLike(item));
        break;
      case 'mv':
        _openMv();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);
    final music = Get.find<MusicController>();
    final pageWidth = MediaQuery.sizeOf(context).width;

    return Obx(() {
      final song = widget.song;
      final isPlaying =
          song.fileHash.isNotEmpty && music.currentSong?.hash == song.fileHash;

      return GestureDetector(
        onSecondaryTapUp: (details) =>
            _showMenu(position: details.globalPosition),
        child: Material(
          color: isPlaying
              ? scheme.primary.withValues(alpha: 0.07)
              : _hovering
              ? scheme.onSurface.withValues(alpha: 0.04)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _play,
            onHover: (value) => setState(() => _hovering = value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  if (widget.showIndex && pageWidth >= 860) ...[
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${widget.index ?? 1}',
                        style: TextStyle(fontSize: 13, color: secondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _coverImage(
                            song.image,
                            size: 150,
                            placeholder: _placeholderBox(
                              context,
                              Icons.music_note_rounded,
                              20,
                            ),
                          ),
                          if (isPlaying)
                            ColoredBox(
                              color: scheme.primary.withValues(alpha: 0.78),
                              child: Icon(
                                Icons.volume_up_rounded,
                                size: 20,
                                color: scheme.onPrimary,
                              ),
                            )
                          else if (_hovering)
                            ColoredBox(
                              color: Colors.black.withValues(alpha: 0.38),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                size: 24,
                                color: Colors.white,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                song.displaySongName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: isPlaying
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: isPlaying
                                      ? scheme.primary
                                      : scheme.onSurface,
                                ),
                              ),
                            ),
                            if (song.sqFileHash.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              const _QualityTag(
                                label: 'SQ',
                                color: Color(0xFFB07C24),
                              ),
                            ] else if (song.hqFileHash.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              const _QualityTag(
                                label: 'HQ',
                                color: Color(0xFF4A7EBB),
                              ),
                            ],
                            if (song.mvHash.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                onTap: _openMv,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.pink.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(3),
                                      border: Border.all(
                                        color: Colors.pink,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: const Text(
                                      'MV',
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: Colors.pink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          song.displayArtistName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: secondary),
                        ),
                      ],
                    ),
                  ),
                  if (!widget.compact && pageWidth >= 960) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Text(
                        stripHtmlTags(song.albumName),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: secondary),
                      ),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Text(
                    song.durationLabel,
                    style: TextStyle(fontSize: 12, color: secondary),
                  ),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      iconSize: 20,
                      splashRadius: 18,
                      tooltip: '更多'.tr,
                      color: secondary,
                      icon: const Icon(Icons.more_horiz_rounded),
                      onPressed: _showMenu,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _QualityTag extends StatelessWidget {
  final String label;
  final Color color;

  const _QualityTag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: 0.8), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          height: 1.1,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 圆形歌手头像：无头像或加载失败时显示名字首字彩色徽标，不再显示灰色小人
class _AuthorAvatar extends StatelessWidget {
  final SearchAuthorInfo author;
  final double size;

  const _AuthorAvatar({required this.author, required this.size});

  @override
  Widget build(BuildContext context) {
    final name = author.displayAuthorName.trim();
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    final hue = (name.hashCode.abs() % 360).toDouble();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = HSLColor.fromAHSL(
      1,
      hue,
      0.55,
      isDark ? 0.28 : 0.88,
    ).toColor();
    final fgColor = HSLColor.fromAHSL(
      1,
      hue,
      0.6,
      isDark ? 0.85 : 0.36,
    ).toColor();

    final fallback = ColoredBox(
      color: bgColor,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.36,
            fontWeight: FontWeight.w700,
            color: fgColor,
          ),
        ),
      ),
    );

    final url = author.avatar.isNotEmpty
        ? author.avatar
        : author.firstFrameImage;

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: _coverImage(url, size: 200, placeholder: fallback),
      ),
    );
  }
}

/// 歌手卡片（综合页横向列表用）
class _AuthorCard extends StatelessWidget {
  final SearchAuthorInfo author;

  const _AuthorCard({required this.author});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Get.toNamed(
            '/artist/detail',
            arguments: {'singerid': author.authorId},
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _AuthorAvatar(author: author, size: 84),
                const SizedBox(height: 10),
                Text(
                  author.displayAuthorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  author.audioCount > 0
                      ? '歌曲: ${author.audioCount}'.tr
                      : '歌手'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 歌手列表项（歌手 Tab 网格用）
class _AuthorListItem extends StatelessWidget {
  final SearchAuthorInfo author;

  const _AuthorListItem({required this.author});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void openArtist() {
      Get.toNamed('/artist/detail', arguments: {'singerid': author.authorId});
    }

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.onSurface.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: openArtist,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              _AuthorAvatar(author: author, size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      author.displayAuthorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '歌曲: ${author.audioCount} · 粉丝: ${author.fansNum}'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: scheme.onSurface.withValues(alpha: 0.4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 歌单卡片（综合搜索与歌单搜索共用，封面严格保持正方形，文字区定高防溢出）
class _SpecialCard extends StatelessWidget {
  /// 全局收藏ID（`collection_3_xxx` 格式，即 gid 字段）
  final String id;
  final String name;
  final String img;
  final int songCount;
  final String nickname;
  final String playCount;

  const _SpecialCard({
    required this.id,
    required this.name,
    required this.img,
    required this.songCount,
    required this.nickname,
    this.playCount = '',
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);
    final subtitle = nickname.isNotEmpty
        ? '$songCount首 · $nickname'.tr
        : '$songCount首'.tr;

    Widget cover = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _coverImage(
              img,
              size: 300,
              placeholder: _placeholderBox(context, Icons.album_rounded, 32),
            ),
            if (playCount.isNotEmpty && playCount != '0')
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 13,
                        color: Colors.white,
                      ),
                      Text(
                        playCount,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (id.isNotEmpty) {
      cover = Hero(tag: id, child: cover);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (id.isEmpty) return;
        Get.toNamed(
          '/playlist/detail',
          arguments: {
            'id': id,
            'name': name,
            'pic': getImageUri(img, size: 300),
          },
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          cover,
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: secondary),
          ),
        ],
      ),
    );
  }
}

/// MV 卡片
class _MvCard extends StatelessWidget {
  final SearchMvInfo mv;

  const _MvCard({required this.mv});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        if (mv.mvHash.isEmpty) {
          _showTipSnackBar(context, '该MV暂无可播放资源'.tr);
          return;
        }
        Get.toNamed(
          '/mv',
          arguments: {'hash': mv.mvHash, 'title': mv.displayMvName},
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _coverImage(
                    mv.coverUrl,
                    size: 480,
                    placeholder: _placeholderBox(
                      context,
                      Icons.videocam_rounded,
                      30,
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.2),
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.45),
                        ],
                        stops: const [0, 0.55, 1],
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.32),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.8),
                          width: 1.2,
                        ),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                  if (mv.mvHashMark.isNotEmpty)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          mv.mvHashMark,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (mv.duration > 0)
                    Positioned(
                      right: 8,
                      bottom: 6,
                      child: Text(
                        mv.durationLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            mv.displayMvName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            mv.displaySingerName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: scheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}

/// 专辑卡片（点击弹出专辑歌曲列表）
class _AlbumCard extends StatelessWidget {
  final SearchAlbumInfo album;

  const _AlbumCard({required this.album});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final secondary = scheme.onSurface.withValues(alpha: 0.55);
    final artist = album.displayArtistName;
    final year = album.publishTime.length >= 4
        ? album.publishTime.substring(0, 4)
        : '';
    final subtitle = artist.isNotEmpty && year.isNotEmpty
        ? '$artist · $year'
        : artist.isNotEmpty
        ? artist
        : (year.isNotEmpty ? year : '${album.songCount}首');

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => showSearchAlbumDialog(context, album),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: _coverImage(
                    album.img,
                    size: 300,
                    placeholder: _placeholderBox(
                      context,
                      Icons.album_rounded,
                      32,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 20,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            album.displayAlbumName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: secondary),
          ),
        ],
      ),
    );
  }
}

/// 打开专辑歌曲弹窗（桌面居中对话框，移动端底部弹窗）
void showSearchAlbumDialog(BuildContext context, SearchAlbumInfo album) {
  final width = MediaQuery.sizeOf(context).width;
  if (width < 640) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.85,
        child: _AlbumSongsPanel(album: album),
      ),
    );
    return;
  }

  showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) {
      final height = MediaQuery.sizeOf(dialogContext).height;
      return Dialog(
        backgroundColor: Theme.of(dialogContext).colorScheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 680, maxHeight: height * 0.82),
          child: SizedBox(width: 680, child: _AlbumSongsPanel(album: album)),
        ),
      );
    },
  );
}

class _AlbumSongsPanel extends StatefulWidget {
  final SearchAlbumInfo album;

  const _AlbumSongsPanel({required this.album});

  @override
  State<_AlbumSongsPanel> createState() => _AlbumSongsPanelState();
}

class _AlbumSongsPanelState extends State<_AlbumSongsPanel> {
  final List<SearchSongInfo> _songs = [];
  int _total = 0;
  int _page = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  Future<void> _loadFirst() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await search_api.getAlbumSongs(
        widget.album.albumId,
        page: 1,
        pagesize: 60,
      );
      if (!mounted) return;
      setState(() {
        _songs
          ..clear()
          ..addAll(res.songs);
        _total = res.total > 0 ? res.total : res.songs.length;
        _page = 1;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '获取专辑歌曲失败'.tr;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final res = await search_api.getAlbumSongs(
        widget.album.albumId,
        page: nextPage,
        pagesize: 60,
      );
      if (!mounted) return;
      final hashes = _songs.map((e) => e.fileHash).toSet();
      setState(() {
        _songs.addAll(res.songs.where((s) => !hashes.contains(s.fileHash)));
        _total = res.total > 0 ? res.total : _songs.length;
        _page = nextPage;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final album = widget.album;
    final year = album.publishTime.length >= 7
        ? album.publishTime.substring(0, 7)
        : album.publishTime;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 68,
                  height: 68,
                  child: _coverImage(
                    album.img,
                    size: 200,
                    placeholder: _placeholderBox(
                      context,
                      Icons.album_rounded,
                      26,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      album.displayAlbumName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        album.displayArtistName,
                        if (year.isNotEmpty) year,
                      ].where((e) => e.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: _songs.isEmpty
                    ? null
                    : () => _playAlbumAll(context, List.of(_songs)),
                icon: const Icon(Icons.play_arrow_rounded, size: 20),
                label: Text('播放全部'.tr),
              ),
              const Spacer(),
              Text(
                _total > 0 ? '共 $_total 首'.tr : '',
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: scheme.onSurface.withValues(alpha: 0.08)),
        Expanded(child: _buildBody()),
      ],
    );
  }

  void _playAlbumAll(BuildContext context, List<SearchSongInfo> songs) {
    final album = widget.album;
    if (album.albumId > 0) {
      unawaited(
        PlayHistoryService().addAlbum(
          AlbumPlayHistory(
            id: album.albumId.toString(),
            name: album.displayAlbumName,
            cover: album.img.isEmpty ? '' : getImageUri(album.img),
            playTime: DateTime.now().millisecondsSinceEpoch,
            singerName: album.displayArtistName,
            publishTime: album.publishTime,
            songCount: album.songCount > 0 ? album.songCount : songs.length,
            intro: album.intro,
          ),
        ),
      );
    }
    _playAllSongs(context, songs);
  }

  Widget _buildBody() {
    final scheme = Theme.of(context).colorScheme;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.65)),
            ),
            const SizedBox(height: 10),
            TextButton(onPressed: _loadFirst, child: Text('重试'.tr)),
          ],
        ),
      );
    }
    if (_songs.isEmpty) {
      return Center(
        child: Text(
          '暂无结果'.tr,
          style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.55)),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
      itemCount: _songs.length + (_songs.length < _total ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _songs.length) {
          return Center(
            child: TextButton(
              onPressed: _loadingMore ? null : _loadMore,
              child: Text(_loadingMore ? '加载中...'.tr : '加载更多'.tr),
            ),
          );
        }
        return _SongListItem(song: _songs[index], compact: true);
      },
    );
  }
}
