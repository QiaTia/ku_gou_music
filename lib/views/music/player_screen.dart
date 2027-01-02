import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ku_gou_music/services/lyric_cache_service.dart';
import 'package:ku_gou_music/services/window_service.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

import '../../controllers/music_controller.dart';
import '../../controllers/settings_controller.dart';

/// 全屏播放页
///
/// 响应式三档布局：
/// - 窄屏（< 600）：手机竖屏单栏，PageView 滑动切换封面 / 歌词，队列以底部弹窗呈现
/// - 中屏（600 ~ 959）：平板竖屏 / 中等桌面窗口，紧凑双栏
/// - 宽屏（>= 960）：桌面 / 宽屏平板，左侧封面控制台，右侧歌词与播放队列面板切换
class MusicPlayerScreen extends StatefulWidget {
  final String? artworkHeroTag;

  const MusicPlayerScreen({super.key, this.artworkHeroTag});

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen> {
  final MusicController controller = Get.find<MusicController>();
  final PageController _pageController = PageController();
  final RxSet<String> _likedHashes = <String>{}.obs;

  int _rightTabIndex = 0; // 0: 歌词, 1: 播放列表（宽屏右侧面板）
  int _phonePageIndex = 0; // 0: 封面, 1: 歌词（手机端）
  double _lastNonZeroVolume = 0.7;

  @override
  void dispose() {
    if (WindowService.fullScreenNotifier.value) {
      unawaited(WindowService.instance.setFullScreen(false));
    }
    _pageController.dispose();
    super.dispose();
  }

  Color _accent(BuildContext context) => Theme.of(context).colorScheme.primary;

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        WindowService.fullScreenNotifier.value) {
      unawaited(WindowService.instance.setFullScreen(false));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _setFullScreen(bool fullScreen) async {
    final ok = await WindowService.instance.setFullScreen(fullScreen);
    if (!mounted || ok) return;
    Get.snackbar('提示'.tr, '全屏切换失败'.tr, snackPosition: SnackPosition.BOTTOM);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      key: const ValueKey('playerScreenKeyboardFocus'),
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0D14),
        body: Stack(
          children: [
            _AmbientBackground(
              controller: controller,
              accent: _accent(context),
            ),
            SafeArea(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  WindowService.fullScreenNotifier,
                  DesktopWindowBridge.immersiveTopBar,
                ]),
                builder: (context, _) {
                  // 桌面非全屏沉浸模式下，窗口栏透明叠在播放页顶部：
                  // 让内容整体下移一个栏高，避免返回按钮与左上角窗口按钮重叠。
                  final topInset =
                      WindowService.isDesktop &&
                          DesktopWindowBridge.immersiveTopBar.value &&
                          !WindowService.fullScreenNotifier.value
                      ? DesktopTitleBar.barHeight
                      : 0.0;
                  return Padding(
                    padding: EdgeInsets.only(top: topInset),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        if (w < 600) return _buildPhoneLayout(context);
                        return _buildSplitLayout(context, isWide: w >= 960);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== 顶栏 ====================

  Widget _buildTopBar(
    BuildContext context, {
    required bool isPhone,
    required double horizontalPadding,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPadding,
        vertical: isPhone ? 6 : 8,
      ),
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            _GlassCircleButton(
              icon: isPhone
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.arrow_back_rounded,
              iconSize: isPhone ? 30 : 22,
              tooltip: null,
              onPressed: () => Get.back(),
            ),
            if (isPhone)
              Expanded(
                child: Center(
                  child: _PageIndicatorDots(
                    count: 2,
                    activeIndex: _phonePageIndex,
                    activeColor: Colors.white,
                    onTap: (index) {
                      _pageController.animateToPage(
                        index,
                        duration: const Duration(milliseconds: 320),
                        curve: Curves.easeOutCubic,
                      );
                    },
                  ),
                ),
              )
            else
              const Spacer(),
            if (isPhone)
              _GlassCircleButton(
                icon: Icons.queue_music_rounded,
                iconSize: 22,
                tooltip: '播放列表'.tr,
                onPressed: () => _showQueueSheet(context),
              )
            else ...[
              _GlassCircleButton(
                icon: Icons.queue_music_rounded,
                iconSize: 22,
                tooltip: '播放列表'.tr,
                onPressed: () {
                  setState(() => _rightTabIndex = _rightTabIndex == 1 ? 0 : 1);
                },
              ),
              const SizedBox(width: 10),
              _buildMoreMenu(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMoreMenu(BuildContext context) {
    return Obx(() {
      final hasSong = controller.currentSong != null;
      return ValueListenableBuilder<bool>(
        valueListenable: WindowService.fullScreenNotifier,
        builder: (context, isFullScreen, _) {
          return Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.08),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_horiz_rounded,
                color: Colors.white,
                size: 20,
              ),
              color: const Color(0xFF222634),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              tooltip: '更多'.tr,
              onSelected: (value) {
                final song = controller.currentSong;
                if (value == 'like' && song != null) {
                  _likeSong(song);
                } else if (value == 'playlist' && song != null) {
                  showAddToPlaylistDialog(context, song);
                } else if (value == 'fullscreen') {
                  unawaited(
                    _setFullScreen(!WindowService.fullScreenNotifier.value),
                  );
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'like',
                  enabled: hasSong,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.favorite_border,
                        color: Colors.white70,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '喜欢'.tr,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'playlist',
                  enabled: hasSong,
                  child: Row(
                    children: [
                      const Icon(
                        Icons.library_add_outlined,
                        color: Colors.white70,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '添加到歌单'.tr,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                if (WindowService.isDesktop) ...[
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    key: const ValueKey('playerFullscreenMenuItem'),
                    value: 'fullscreen',
                    child: Row(
                      children: [
                        Icon(
                          isFullScreen
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          color: Colors.white70,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          isFullScreen ? '退出全屏'.tr : '全屏播放'.tr,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      );
    });
  }

  void _likeSong(SongItemStruct song) {
    _likedHashes.add(song.hash);
    collectSongToLike(song);
  }

  // ==================== 手机竖屏布局 ====================

  Widget _buildPhoneLayout(BuildContext context) {
    return Column(
      children: [
        _buildTopBar(context, isPhone: true, horizontalPadding: 16),
        Expanded(
          child: PageView(
            controller: _pageController,
            onPageChanged: (index) => setState(() => _phonePageIndex = index),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 8, 28, 0),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: _AlbumArtwork(
                          controller: controller,
                          borderRadius: 26,
                          heroTag: widget.artworkHeroTag,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _LyricEntryPill(
                      key: const ValueKey('phoneLyricEntry'),
                      label: '歌词'.tr,
                      onTap: () {
                        _pageController.animateToPage(
                          1,
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: _SongLyric(
                  key: const ValueKey('phoneLyric'),
                  normalFontSize: 18,
                  activeFontSize: 22,
                  centered: true,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _SongInfoHeader(
                controller: controller,
                likedHashes: _likedHashes,
                onLike: _likeSong,
                titleSize: 21,
              ),
              const SizedBox(height: 8),
              _ProgressBar(controller: controller),
              const SizedBox(height: 4),
              _TransportControls(
                controller: controller,
                iconSize: 30,
                playButtonSize: 70,
                accent: _accent(context),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== 平板 / 宽屏双栏布局 ====================

  Widget _buildSplitLayout(BuildContext context, {required bool isWide}) {
    final horizontalPadding = isWide ? 44.0 : 28.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isShort = constraints.maxHeight < 560;
        final coverSideMax = isWide ? 400.0 : 330.0;
        final iconSize = isWide ? 30.0 : 26.0;
        final playButtonSize = isShort ? 58.0 : (isWide ? 72.0 : 64.0);

        Widget leftPanel = Column(
          mainAxisSize: isShort ? MainAxisSize.min : MainAxisSize.max,
          children: [
            isShort
                ? SizedBox(
                    height: 210,
                    child: Center(
                      child: _AlbumArtwork(
                        controller: controller,
                        borderRadius: 22,
                        maxSide: coverSideMax,
                        heroTag: widget.artworkHeroTag,
                      ),
                    ),
                  )
                : Expanded(
                    child: Center(
                      child: _AlbumArtwork(
                        controller: controller,
                        borderRadius: isWide ? 26 : 22,
                        maxSide: coverSideMax,
                        heroTag: widget.artworkHeroTag,
                      ),
                    ),
                  ),
            SizedBox(height: isShort ? 12 : 20),
            _SongInfoHeader(
              controller: controller,
              likedHashes: _likedHashes,
              onLike: _likeSong,
              titleSize: isWide ? 24 : 20,
            ),
            const SizedBox(height: 6),
            _ProgressBar(controller: controller),
            const SizedBox(height: 2),
            _TransportControls(
              controller: controller,
              iconSize: iconSize,
              playButtonSize: playButtonSize,
              accent: _accent(context),
            ),
            const SizedBox(height: 4),
            _VolumeControl(
              controller: controller,
              lastNonZeroVolume: _lastNonZeroVolume,
              onMuteChange: (muted) {
                if (muted) {
                  if (controller.volume > 0) {
                    _lastNonZeroVolume = controller.volume;
                  }
                  controller.setVolume(0);
                } else {
                  controller.setVolume(_lastNonZeroVolume);
                }
              },
            ),
          ],
        );

        if (isShort) {
          leftPanel = SingleChildScrollView(child: leftPanel);
        }

        return Column(
          children: [
            _buildTopBar(
              context,
              isPhone: false,
              horizontalPadding: horizontalPadding,
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1320),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      0,
                      horizontalPadding,
                      24,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: isWide ? 45 : 43, child: leftPanel),
                        SizedBox(width: isWide ? 56 : 30),
                        Expanded(
                          flex: isWide ? 55 : 57,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: _CapsuleSwitcher(
                                    selectedIndex: _rightTabIndex,
                                    onChanged: (index) =>
                                        setState(() => _rightTabIndex = index),
                                    items: [
                                      _SwitchItem(
                                        icon: Icons.lyrics_outlined,
                                        label: '歌词'.tr,
                                      ),
                                      _SwitchItem(
                                        icon: Icons.queue_music_rounded,
                                        label: '播放列表'.tr,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 240),
                                  child: _rightTabIndex == 0
                                      ? _SongLyric(
                                          key: const ValueKey('splitLyric'),
                                          normalFontSize: isWide ? 20 : 17,
                                          activeFontSize: isWide ? 26 : 22,
                                          centered: false,
                                        )
                                      : _QueuePanel(
                                          key: const ValueKey('splitQueue'),
                                          controller: controller,
                                          onSongTap: (index) {
                                            controller.playSong(index);
                                          },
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
          ],
        );
      },
    );
  }

  // ==================== 手机端队列弹窗 ====================

  void _showQueueSheet(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Container(
          height: screenHeight * 0.68,
          decoration: const BoxDecoration(
            color: Color(0xF2181B26),
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Obx(() {
                        final title = '播放列表'.tr;
                        return Text(
                          '$title (${controller.playlist.length})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }),
                    ),
                    Obx(
                      () => controller.playlist.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              icon: const Icon(
                                Icons.delete_sweep_outlined,
                                color: Colors.white70,
                              ),
                              tooltip: '清空列表'.tr,
                              onPressed: () => controller.clearPlaylist(),
                            ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white70,
                      ),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _QueueList(
                  controller: controller,
                  onSongTap: (index) {
                    controller.playSong(index);
                    Navigator.of(sheetContext).pop();
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ==================== 氛围背景 ====================

class _AmbientBackground extends StatelessWidget {
  final MusicController controller;
  final Color accent;

  const _AmbientBackground({required this.controller, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Obx(() {
          final cover = controller.currentSong?.cover ?? '';
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFF0B0D14)),
              if (cover.isNotEmpty)
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.32,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: 70,
                        sigmaY: 70,
                        tileMode: TileMode.mirror,
                      ),
                      child: CachedNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                        placeholder: (_, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      accent.withValues(alpha: 0.14),
                      Colors.black.withValues(alpha: 0.52),
                      const Color(0xFF0A0C12).withValues(alpha: 0.92),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: -200,
                left: -100,
                right: -100,
                height: 520,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        accent.withValues(alpha: 0.22),
                        accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

// ==================== 专辑封面 ====================

class _AlbumArtwork extends StatelessWidget {
  final MusicController controller;
  final double borderRadius;
  final double maxSide;
  final String? heroTag;

  const _AlbumArtwork({
    required this.controller,
    required this.borderRadius,
    this.maxSide = 420,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final song = controller.currentSong;
      final isPlaying = controller.isPlaying;
      return LayoutBuilder(
        builder: (context, constraints) {
          final available = math.min(
            constraints.maxWidth.isFinite ? constraints.maxWidth : maxSide,
            constraints.maxHeight.isFinite ? constraints.maxHeight : maxSide,
          );
          final side = math.min(available, maxSide);
          return Center(
            child: AnimatedScale(
              scale: isPlaying ? 1.0 : 0.95,
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              child: Container(
                width: side,
                height: side,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(borderRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 38,
                      spreadRadius: -8,
                      offset: const Offset(0, 22),
                    ),
                  ],
                ),
                child: PlayerArtworkHero(
                  tag: heroTag ?? kPlayerArtworkHeroTag,
                  radius: borderRadius,
                  imageUrl: song?.cover ?? '',
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

// ==================== 歌曲信息与收藏 ====================

class _SongInfoHeader extends StatelessWidget {
  final MusicController controller;
  final RxSet<String> likedHashes;
  final void Function(SongItemStruct song) onLike;
  final double titleSize;

  const _SongInfoHeader({
    required this.controller,
    required this.likedHashes,
    required this.onLike,
    required this.titleSize,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final song = controller.currentSong;
      final liked = song != null && likedHashes.contains(song.hash);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  song?.name ?? '暂无播放'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: titleSize,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        song == null
                            ? '选择歌曲开始播放'.tr
                            : (song.author.isEmpty ? '未知艺术家'.tr : song.author),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.58),
                          fontSize: titleSize * 0.64,
                        ),
                      ),
                    ),
                    if (song != null && (song.is_sq || song.is_hq)) ...[
                      const SizedBox(width: 8),
                      _QualityBadge(isSq: song.is_sq),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: song == null ? null : () => onLike(song),
            tooltip: '喜欢'.tr,
            icon: Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: liked
                  ? Theme.of(context).colorScheme.primary
                  : Colors.white.withValues(alpha: 0.72),
              size: 25,
            ),
          ),
        ],
      );
    });
  }
}

class _QualityBadge extends StatelessWidget {
  final bool isSq;

  const _QualityBadge({required this.isSq});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Text(
        isSq ? 'SQ' : 'HQ',
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.8),
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
      ),
    );
  }
}

// ==================== 进度条 ====================

class _ProgressBar extends StatefulWidget {
  final MusicController controller;

  const _ProgressBar({required this.controller});

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  double? _dragValue;

  String _format(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    return hours > 0
        ? '${two(hours)}:${two(minutes)}:${two(seconds)}'
        : '${two(minutes)}:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final controller = widget.controller;
      final duration = controller.duration;
      final position = controller.position;
      final progress = duration.inMilliseconds > 0
          ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      final shown = _dragValue ?? progress;
      final previewPos = Duration(
        milliseconds: (shown * duration.inMilliseconds).round(),
      );

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: Colors.white,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              thumbColor: Colors.white,
              overlayColor: Colors.white.withValues(alpha: 0.12),
            ),
            child: Slider(
              value: shown,
              onChangeStart: (v) => setState(() => _dragValue = v),
              onChanged: (v) => setState(() => _dragValue = v),
              onChangeEnd: (v) {
                setState(() => _dragValue = null);
                controller.seekTo(v);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _format(previewPos),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  _format(duration),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }
}

// ==================== 主播放控制 ====================

class _TransportControls extends StatelessWidget {
  final MusicController controller;
  final double iconSize;
  final double playButtonSize;
  final Color accent;

  const _TransportControls({
    required this.controller,
    required this.iconSize,
    required this.playButtonSize,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: iconSize * 0.55,
          children: [
            Obx(() {
              final shuffled = controller.isShuffled;
              return IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: iconSize * 0.82,
                  color: shuffled
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.6),
                ),
                tooltip: '随机播放'.tr,
                onPressed: controller.toggleShuffle,
              );
            }),
            IconButton(
              icon: Icon(
                Icons.skip_previous_rounded,
                size: iconSize * 1.2,
                color: Colors.white,
              ),
              tooltip: '上一曲'.tr,
              onPressed: controller.previousSong,
            ),
            Obx(() {
              final buffering = controller.isBuffering;
              final playing = controller.isPlaying;
              return Tooltip(
                message: '播放 / 暂停'.tr,
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 8,
                  shadowColor: Colors.black.withValues(alpha: 0.45),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: controller.togglePlayPause,
                    child: SizedBox(
                      width: playButtonSize,
                      height: playButtonSize,
                      child: Center(
                        child: buffering
                            ? SizedBox(
                                width: playButtonSize * 0.34,
                                height: playButtonSize * 0.34,
                                child: const CircularProgressIndicator(
                                  strokeWidth: 2.6,
                                  color: Color(0xFF151822),
                                ),
                              )
                            : Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: playButtonSize * 0.5,
                                color: const Color(0xFF151822),
                              ),
                      ),
                    ),
                  ),
                ),
              );
            }),
            IconButton(
              icon: Icon(
                Icons.skip_next_rounded,
                size: iconSize * 1.2,
                color: Colors.white,
              ),
              tooltip: '下一曲'.tr,
              onPressed: controller.nextSong,
            ),
            Obx(() {
              final mode = controller.loopMode;
              IconData icon;
              Color color;
              String tooltip;
              switch (mode) {
                case LoopMode.one:
                  icon = Icons.repeat_one_rounded;
                  color = Colors.white;
                  tooltip = '单曲循环'.tr;
                  break;
                case LoopMode.all:
                  icon = Icons.repeat_rounded;
                  color = Colors.white;
                  tooltip = '列表循环'.tr;
                  break;
                default:
                  icon = Icons.repeat_rounded;
                  color = Colors.white.withValues(alpha: 0.55);
                  tooltip = '切换播放模式'.tr;
              }
              return IconButton(
                icon: Icon(icon, size: iconSize * 0.86, color: color),
                tooltip: tooltip,
                onPressed: () {
                  if (mode == LoopMode.off) {
                    controller.setLoopMode(LoopMode.all);
                  } else if (mode == LoopMode.all) {
                    controller.setLoopMode(LoopMode.one);
                  } else {
                    controller.setLoopMode(LoopMode.off);
                  }
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}

// ==================== 音量控制 ====================

class _VolumeControl extends StatelessWidget {
  final MusicController controller;
  final double lastNonZeroVolume;
  final void Function(bool muted) onMuteChange;

  const _VolumeControl({
    required this.controller,
    required this.lastNonZeroVolume,
    required this.onMuteChange,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final volume = controller.volume;
      final muted = volume <= 0.001;
      final icon = muted
          ? Icons.volume_off_rounded
          : (volume < 0.45
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded);
      return Row(
        children: [
          IconButton(
            icon: Icon(
              icon,
              size: 21,
              color: Colors.white.withValues(alpha: 0.75),
            ),
            tooltip: muted ? '声音'.tr : '静音'.tr,
            onPressed: () => onMuteChange(!muted),
          ),
          SizedBox(
            width: 112,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: Colors.white.withValues(alpha: 0.9),
                inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                thumbColor: Colors.white,
                overlayColor: Colors.white.withValues(alpha: 0.1),
              ),
              child: Slider(
                value: volume.clamp(0.0, 1.0),
                onChanged: controller.setVolume,
              ),
            ),
          ),
        ],
      );
    });
  }
}

// ==================== 歌词面板 ====================

class _SongLyric extends StatefulWidget {
  final double normalFontSize;
  final double activeFontSize;
  final bool centered;

  const _SongLyric({
    super.key,
    required this.normalFontSize,
    required this.activeFontSize,
    required this.centered,
  });

  @override
  State<_SongLyric> createState() => _SongLyricState();
}

class _SongLyricState extends State<_SongLyric> {
  final lrcController = LyricController();
  final controller = Get.find<MusicController>();
  final settings = Get.find<SettingsController>();
  final lyricCache = LyricCacheService();
  late final Worker worker;
  late final Worker translationWorker;
  LyricStyle? _style;
  int _loadToken = 0;
  LyricBundle? _bundle;
  bool _translationEnabled = true;

  bool get _rawTranslationEnabled =>
      settings.values['lyricsTranslation'] != 'off';

  @override
  void initState() {
    super.initState();
    _translationEnabled = _rawTranslationEnabled;
    onInitLyric();
    lrcController.setOnTapLineCallback((duration) {
      controller.audioService.seek(duration);
    });
    worker = ever(controller.audioService.currentSong, (_) => onInitLyric());
    translationWorker = ever(settings.values, (_) {
      final enabled = _rawTranslationEnabled;
      if (enabled == _translationEnabled) return;
      _translationEnabled = enabled;
      _applyLyric();
    });
  }

  Future<void> onInitLyric() async {
    final token = ++_loadToken;
    final song = controller.currentSong;
    if (song == null) {
      _bundle = null;
      lrcController.loadLyric('[00:00.000] 暂无歌词'.tr);
      return;
    }

    final hash = song.hash;
    _bundle = null;

    // 缓存优先并与状态栏歌词共享同一个进行中的下载请求
    final bundle = await lyricCache.loadOrFetchBundle(hash);
    if (token != _loadToken) return; // 已切歌，丢弃过期结果
    _bundle = bundle;
    _applyLyric();
  }

  void _applyLyric() {
    final main = _bundle?.main;
    if (main == null || main.isEmpty) {
      lrcController.loadLyric('[00:00.000] 暂无歌词'.tr);
      return;
    }
    final translation = _translationEnabled ? _bundle?.translation : null;
    lrcController.loadLyric(main, translationLyric: translation);
  }

  LyricStyle _buildStyle() {
    final base = LyricStyle(
      textStyle: TextStyle(
        fontSize: widget.normalFontSize,
        color: Colors.white.withValues(alpha: 0.36),
        fontWeight: FontWeight.w600,
        height: 1.4,
      ),
      activeStyle: TextStyle(
        fontSize: widget.activeFontSize,
        color: Colors.white,
        fontWeight: FontWeight.w800,
        height: 1.4,
      ),
      translationStyle: TextStyle(
        fontSize: widget.normalFontSize * 0.78,
        color: Colors.white.withValues(alpha: 0.5),
        height: 1.35,
      ),
      lineTextAlign: widget.centered ? TextAlign.center : TextAlign.left,
      lineGap: widget.centered ? 22 : 24,
      contentAlignment: widget.centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      translationLineGap: 6,
      contentPadding: EdgeInsets.symmetric(
        horizontal: widget.centered ? 24 : 28,
      ),
      selectionAnchorPosition: 0.32,
      activeAnchorPosition: 0.32,
      selectionAlignment: widget.centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      activeAlignment: widget.centered
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      selectedColor: Colors.white,
      selectedTranslationColor: Colors.white70,
      scrollDuration: const Duration(milliseconds: 320),
      scrollCurve: Curves.easeOutCubic,
      selectionAutoResumeDuration: const Duration(milliseconds: 350),
      activeAutoResumeDuration: const Duration(milliseconds: 3500),
      activeHighlightColor: Colors.white,
      fadeRange: FadeRange(top: 56, bottom: 72),
      enableSwitchAnimation: true,
    );
    return base;
  }

  @override
  void dispose() {
    worker.dispose();
    translationWorker.dispose();
    lrcController.cancelOnTapLineCallback();
    lrcController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _style ??= _buildStyle();
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Obx(() {
        if (controller.currentSong == null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.music_note_rounded,
                  size: 52,
                  color: Colors.white.withValues(alpha: 0.24),
                ),
                const SizedBox(height: 14),
                Text(
                  '暂无播放'.tr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '选择歌曲开始播放'.tr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          );
        }
        lrcController.setProgress(controller.position);
        return LyricView(
          controller: lrcController,
          style: _style,
          width: double.infinity,
          height: double.infinity,
        );
      }),
    );
  }
}

// ==================== 队列面板 ====================

class _QueuePanel extends StatelessWidget {
  final MusicController controller;
  final void Function(int index) onSongTap;

  const _QueuePanel({
    super.key,
    required this.controller,
    required this.onSongTap,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: _QueueList(controller: controller, onSongTap: onSongTap),
        ),
      ),
    );
  }
}

class _QueueList extends StatefulWidget {
  final MusicController controller;
  final void Function(int index) onSongTap;

  const _QueueList({required this.controller, required this.onSongTap});

  @override
  State<_QueueList> createState() => _QueueListState();
}

class _QueueListState extends State<_QueueList> {
  /// 队列项高度：上下外边距 4 + 上下内边距 16 + 封面 40
  static const double _estimatedItemExtent = 60;
  static const double _listVerticalPadding = 8;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _currentItemKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // 首次展开播放列表时自动定位到当前播放歌曲
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToCurrent());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _jumpToCurrent() {
    if (!mounted) return;
    // 优先按当前项真实尺寸定位，避免字体缩放/标题换行导致估算高度偏差
    final currentContext = _currentItemKey.currentContext;
    if (currentContext != null) {
      Scrollable.ensureVisible(
        currentContext,
        alignment: 0.35,
        duration: Duration.zero,
      );
      return;
    }
    if (!_scrollController.hasClients) return;
    final list = widget.controller.playlist;
    final index = widget.controller.currentSongIndex;
    if (list.isEmpty || index < 0 || index >= list.length) return;
    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;
    final target =
        (index * _estimatedItemExtent +
                _listVerticalPadding -
                position.viewportDimension * 0.35)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble();
    _scrollController.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final list = widget.controller.playlist;
      final currentIndex = widget.controller.currentSongIndex;
      final accent = Theme.of(context).colorScheme.primary;
      if (list.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.queue_music_rounded,
                size: 48,
                color: Colors.white.withValues(alpha: 0.25),
              ),
              const SizedBox(height: 12),
              Text(
                '播放列表为空'.tr,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.5),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        );
      }
      return ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: _listVerticalPadding,
        ),
        itemCount: list.length,
        itemBuilder: (context, index) {
          final song = list[index];
          final isCurrent = index == currentIndex;
          return Padding(
            key: isCurrent ? _currentItemKey : null,
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Material(
              color: isCurrent
                  ? Colors.white.withValues(alpha: 0.09)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => widget.onSongTap(index),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              song.cover.isEmpty
                                  ? Container(
                                      color: const Color(0xFF262B3B),
                                      child: const Icon(
                                        Icons.music_note_rounded,
                                        color: Colors.white38,
                                        size: 20,
                                      ),
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: song.cover,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, _, _) => Container(
                                        color: const Color(0xFF262B3B),
                                        child: const Icon(
                                          Icons.music_note_rounded,
                                          color: Colors.white38,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                              if (isCurrent)
                                ColoredBox(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  child: Icon(
                                    Icons.equalizer_rounded,
                                    color: accent,
                                    size: 20,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isCurrent ? accent : Colors.white,
                                fontSize: 14,
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              song.author.isEmpty ? '未知艺术家'.tr : song.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.5),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatDuration((song.timelen / 1000).round()),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.42),
                          fontSize: 12,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

// ==================== 小型通用组件 ====================

class _GlassCircleButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final String? tooltip;
  final VoidCallback onPressed;

  const _GlassCircleButton({
    required this.icon,
    required this.iconSize,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Material(
      color: Colors.white.withValues(alpha: 0.08),
      shape: CircleBorder(
        side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: iconSize),
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: btn) : btn;
  }
}

class _LyricEntryPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _LyricEntryPill({super.key, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF282C3B),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        splashColor: Colors.white.withValues(alpha: 0.1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 16,
                color: Colors.white.withValues(alpha: 0.88),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_up_rounded,
                size: 16,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageIndicatorDots extends StatelessWidget {
  final int count;
  final int activeIndex;
  final Color activeColor;
  final void Function(int index) onTap;

  const _PageIndicatorDots({
    required this.count,
    required this.activeIndex,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(count, (index) {
        final active = index == activeIndex;
        return GestureDetector(
          onTap: () => onTap(index),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: active ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: active
                    ? activeColor
                    : Colors.white.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _SwitchItem {
  final IconData icon;
  final String label;

  const _SwitchItem({required this.icon, required this.label});
}

class _CapsuleSwitcher extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final List<_SwitchItem> items;

  const _CapsuleSwitcher({
    required this.selectedIndex,
    required this.onChanged,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(items.length, (index) {
          final selected = index == selectedIndex;
          final item = items[index];
          return GestureDetector(
            onTap: () => onChanged(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.icon,
                    size: 16,
                    color: selected
                        ? const Color(0xFF141722)
                        : Colors.white.withValues(alpha: 0.65),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? const Color(0xFF141722)
                          : Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
