import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/views/music/playlist_screen.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

/// PC / Pad 悬浮底部播放控制栏（玻璃面板高 80px）
///
/// 三段式布局：
/// - 左侧：Hero 封面 + 歌曲信息 + 音质角标 + 喜欢（点击封面打开全屏播放页）
/// - 中间：随机 / 上一首 / 播放暂停 / 下一首 / 循环 + 可拖动进度条与时间
/// - 右侧：音量（静音切换与滑块）+ 播放队列 + 展开播放页
///
/// 材质采用液态玻璃配方：高斯模糊 + 半透明主题渐变 + 顶部镜面高光描边 + 柔和落地阴影，
/// 外层留白由自身处理（含底部安全区），由壳层放置在左侧侧栏右侧。
class BottomControl extends GetView<MusicController> {
  const BottomControl({super.key});

  static const double barHeight = 80;
  static const double barRadius = 26;

  /// 播放栏底部与窗口边缘的安全间距（兼容 iPad Home Indicator 安全区）。
  static double bottomGap(BuildContext context) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return math.max(20.0, safeBottom + 12.0);
  }

  /// 悬浮播放栏（含底部间距）占用的总高度，供列表底部留白与弹出菜单避让使用。
  static double reservedBottomHeight(BuildContext context) =>
      barHeight + bottomGap(context);

  void onPlayerPage() {
    Get.toNamed('/player');
  }

  void _cycleLoopMode() {
    final next = switch (controller.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    controller.setLoopMode(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = scheme.primary;

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final availableWidth = outerConstraints.maxWidth.isFinite
            ? outerConstraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final horizontalMargin = availableWidth < 680
            ? 12.0
            : (availableWidth < 1100 ? 16.0 : 20.0);

        final safeRight = MediaQuery.paddingOf(context).right;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalMargin,
            0,
            horizontalMargin + safeRight,
            bottomGap(context),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1560),
              child: Container(
                key: const ValueKey('bottomControlGlassBar'),
                height: barHeight,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(barRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.38 : 0.11,
                      ),
                      blurRadius: 34,
                      spreadRadius: -6,
                      offset: const Offset(0, 14),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.24 : 0.06,
                      ),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(barRadius),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: isDark
                              ? const [Color(0xA8262833), Color(0xBD171923)]
                              : [
                                  Colors.white.withValues(alpha: 0.66),
                                  Colors.white.withValues(alpha: 0.54),
                                ],
                        ),
                        borderRadius: BorderRadius.circular(barRadius),
                        border: Border.all(
                          color: Colors.white.withValues(
                            alpha: isDark ? 0.16 : 0.62,
                          ),
                          width: 1,
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, innerConstraints) {
                          final horizontalPadding =
                              innerConstraints.maxWidth < 760 ? 12.0 : 18.0;
                          final contentWidth =
                              innerConstraints.maxWidth - horizontalPadding * 2;
                          final compact = contentWidth < 640;
                          final sectionGap = compact
                              ? 8.0
                              : (contentWidth < 860 ? 12.0 : 16.0);

                          return Stack(
                            children: [
                              // 顶部镜面高光（液态玻璃边缘反光）
                              Positioned(
                                top: 0,
                                left: 32,
                                right: 32,
                                child: IgnorePointer(
                                  child: Container(
                                    height: 1,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          Colors.white.withValues(alpha: 0),
                                          Colors.white.withValues(
                                            alpha: isDark ? 0.32 : 0.92,
                                          ),
                                          Colors.white.withValues(alpha: 0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: horizontalPadding,
                                ),
                                child: Row(
                                  children: [
                                    // 左：封面与歌曲信息
                                    Expanded(
                                      flex: 3,
                                      child: _LeftSection(
                                        controller: controller,
                                        accent: accent,
                                        compact: compact,
                                      ),
                                    ),
                                    SizedBox(width: sectionGap),
                                    // 中：主控按钮与进度条
                                    Expanded(
                                      flex: 5,
                                      child: _CenterSection(
                                        controller: controller,
                                        accent: accent,
                                        compact: compact,
                                        onCycleLoop: _cycleLoopMode,
                                      ),
                                    ),
                                    SizedBox(width: sectionGap),
                                    // 右：音量与队列（按播放栏实际宽度决定滑块显隐）
                                    Expanded(
                                      flex: 3,
                                      child: _RightSection(
                                        controller: controller,
                                        compact: compact,
                                        showVolumeSlider: contentWidth >= 860,
                                        onOpenPlayer: onPlayerPage,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ==================== 左侧：封面 / 信息 / 收藏 ====================

class _LeftSection extends StatefulWidget {
  final MusicController controller;
  final Color accent;
  final bool compact;

  const _LeftSection({
    required this.controller,
    required this.accent,
    required this.compact,
  });

  @override
  State<_LeftSection> createState() => _LeftSectionState();
}

class _LeftSectionState extends State<_LeftSection> {
  final RxSet<String> _likedHashes = <String>{}.obs;

  Future<void> _like(dynamic song) async {
    if (song == null || _likedHashes.contains(song.hash)) return;
    _likedHashes.add(song.hash);
    await collectSongToLike(song);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return Obx(() {
      final song = controller.currentSong;
      final coverUrl = song?.cover ?? '';
      final liked = song != null && _likedHashes.contains(song.hash);
      final coverSize = widget.compact ? 46.0 : 54.0;
      final coverRadius = widget.compact ? 11.0 : 13.0;

      return Row(
        children: [
          // Hero 封面（阴影留在外层，避免飞行中出现灰色阴影块）
          GestureDetector(
            onTap: () => Get.toNamed('/player'),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                width: coverSize,
                height: coverSize,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(coverRadius),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.24),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: PlayerArtworkHero(
                  radius: coverRadius,
                  imageUrl: coverUrl,
                ),
              ),
            ),
          ),
          SizedBox(width: widget.compact ? 8 : 12),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Get.toNamed('/player'),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song?.name ?? '暂无播放'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: onSurface,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          song == null
                              ? '选择歌曲开始播放'.tr
                              : (song.author.isEmpty
                                    ? '未知艺术家'.tr
                                    : song.author),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: onSurface.withValues(alpha: 0.58),
                            fontSize: 11.5,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (song != null && !widget.compact) ...[
                        const SizedBox(width: 6),
                        _QualityTag(isSq: song.is_sq, accent: widget.accent),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          _HoverIconButton(
            icon: liked
                ? Icons.favorite_rounded
                : Icons.favorite_border_rounded,
            iconSize: 19,
            color: liked ? widget.accent : onSurface.withValues(alpha: 0.68),
            tooltip: '喜欢'.tr,
            onPressed: song == null ? null : () => _like(song),
          ),
        ],
      );
    });
  }
}

class _QualityTag extends StatelessWidget {
  final bool isSq;
  final Color accent;

  const _QualityTag({required this.isSq, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: accent.withValues(alpha: 0.65), width: 0.8),
      ),
      child: Text(
        isSq ? 'SQ' : 'HQ',
        style: TextStyle(
          color: accent,
          fontSize: 8.5,
          fontWeight: FontWeight.w800,
          height: 1.1,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

// ==================== 中间：主控键 + 进度条 ====================

class _CenterSection extends StatelessWidget {
  final MusicController controller;
  final Color accent;
  final bool compact;
  final VoidCallback onCycleLoop;

  const _CenterSection({
    required this.controller,
    required this.accent,
    required this.compact,
    required this.onCycleLoop,
  });

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Obx(() {
      final isPlaying = controller.isPlaying;
      final isBuffering = controller.isBuffering;
      final isShuffled = controller.isShuffled;
      final loopMode = controller.loopMode;
      final loopIcon = switch (loopMode) {
        LoopMode.one => Icons.repeat_one_rounded,
        _ => Icons.repeat_rounded,
      };
      final loopActive = loopMode != LoopMode.off;
      final iconGap = compact ? 8.0 : 12.0;

      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!compact) ...[
                  _HoverIconButton(
                    icon: Icons.shuffle_rounded,
                    iconSize: 19,
                    color: isShuffled
                        ? accent
                        : onSurface.withValues(alpha: 0.68),
                    tooltip: '随机播放'.tr,
                    onPressed: controller.toggleShuffle,
                  ),
                  SizedBox(width: iconGap),
                ],
                _HoverIconButton(
                  icon: Icons.skip_previous_rounded,
                  iconSize: 26,
                  color: onSurface,
                  tooltip: '上一曲'.tr,
                  onPressed: controller.previousSong,
                ),
                SizedBox(width: iconGap),
                Tooltip(
                  message: '播放 / 暂停'.tr,
                  child: _PlayPauseButton(
                    isPlaying: isPlaying,
                    isBuffering: isBuffering,
                    onTap: controller.togglePlayPause,
                  ),
                ),
                SizedBox(width: iconGap),
                _HoverIconButton(
                  icon: Icons.skip_next_rounded,
                  iconSize: 26,
                  color: onSurface,
                  tooltip: '下一曲'.tr,
                  onPressed: controller.nextSong,
                ),
                if (!compact) ...[
                  SizedBox(width: iconGap),
                  _HoverIconButton(
                    icon: loopIcon,
                    iconSize: 19,
                    color: loopActive
                        ? accent
                        : onSurface.withValues(alpha: 0.68),
                    tooltip: '切换播放模式'.tr,
                    onPressed: onCycleLoop,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          const _BarProgressRow(),
        ],
      );
    });
  }
}

class _PlayPauseButton extends StatefulWidget {
  final bool isPlaying;
  final bool isBuffering;
  final VoidCallback onTap;

  const _PlayPauseButton({
    required this.isPlaying,
    required this.isBuffering,
    required this.onTap,
  });

  @override
  State<_PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<_PlayPauseButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final buttonColor = theme.colorScheme.onSurface;
    final iconColor = theme.colorScheme.surface;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hovering ? 1.07 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: buttonColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: _hovering ? 0.26 : 0.16,
                  ),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: widget.isBuffering
                ? Padding(
                    padding: const EdgeInsets.all(11),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: iconColor,
                    ),
                  )
                : Icon(
                    widget.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 24,
                    color: iconColor,
                  ),
          ),
        ),
      ),
    );
  }
}

class _BarProgressRow extends StatefulWidget {
  const _BarProgressRow();

  @override
  State<_BarProgressRow> createState() => _BarProgressRowState();
}

class _BarProgressRowState extends State<_BarProgressRow> {
  final MusicController controller = Get.find<MusicController>();
  double? _dragValue;

  String _format(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final secondary = theme.colorScheme.onSurface.withValues(alpha: 0.56);

    return Obx(() {
      final pos = controller.position;
      final dur = controller.duration.inMilliseconds > 0
          ? controller.duration
          : Duration(milliseconds: controller.currentSong?.timelen ?? 0);
      final progress = dur.inMilliseconds > 0
          ? (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0)
          : 0.0;
      final shown = _dragValue ?? progress;
      final shownPos = Duration(
        milliseconds: (shown * dur.inMilliseconds).round(),
      );

      return SizedBox(
        height: 26,
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Text(
                _format(shownPos),
                style: TextStyle(
                  color: secondary,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child: _buildSlider(
                value: shown,
                accent: accent,
                onChanged: dur.inMilliseconds > 0
                    ? (v) => setState(() => _dragValue = v)
                    : null,
                onChangeStart: (_) => setState(() => _dragValue = progress),
                onChangeEnd: (v) {
                  setState(() => _dragValue = null);
                  controller.seekTo(v);
                },
              ),
            ),
            SizedBox(
              width: 36,
              child: Text(
                _format(dur),
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: secondary,
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildSlider({
    required double value,
    required Color accent,
    ValueChanged<double>? onChanged,
    ValueChanged<double>? onChangeStart,
    ValueChanged<double>? onChangeEnd,
  }) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 2.5,
        activeTrackColor: accent,
        inactiveTrackColor: Theme.of(
          context,
        ).colorScheme.onSurface.withValues(alpha: 0.15),
        thumbColor: accent,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
        overlayColor: accent.withValues(alpha: 0.2),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Slider(
        value: value.clamp(0.0, 1.0),
        onChanged: onChanged,
        onChangeStart: onChangeStart,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

// ==================== 右侧：音量 / 队列 / 展开 ====================

class _RightSection extends StatefulWidget {
  final MusicController controller;
  final bool compact;
  final bool showVolumeSlider;
  final VoidCallback onOpenPlayer;

  const _RightSection({
    required this.controller,
    required this.compact,
    required this.showVolumeSlider,
    required this.onOpenPlayer,
  });

  @override
  State<_RightSection> createState() => _RightSectionState();
}

class _RightSectionState extends State<_RightSection> {
  final GlobalKey _queueButtonKey = GlobalKey();
  double _lastNonZeroVolume = 0.7;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final controller = widget.controller;

    return Obx(() {
      final volume = controller.volume.clamp(0.0, 1.0);
      final volumeIcon = volume == 0
          ? Icons.volume_off_rounded
          : volume < 0.5
          ? Icons.volume_down_rounded
          : Icons.volume_up_rounded;

      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _HoverIconButton(
            icon: volumeIcon,
            iconSize: 20,
            color: volume == 0
                ? onSurface.withValues(alpha: 0.38)
                : onSurface.withValues(alpha: 0.74),
            tooltip: volume == 0 ? '静音'.tr : '声音'.tr,
            onPressed: () {
              if (volume == 0) {
                controller.setVolume(_lastNonZeroVolume);
              } else {
                _lastNonZeroVolume = volume;
                controller.setVolume(0);
              }
            },
          ),
          if (widget.showVolumeSlider) ...[
            const SizedBox(width: 2),
            SizedBox(
              width: 76,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2.5,
                  activeTrackColor: onSurface.withValues(alpha: 0.82),
                  inactiveTrackColor: onSurface.withValues(alpha: 0.16),
                  thumbColor: onSurface,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 4,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                  overlayColor: onSurface.withValues(alpha: 0.12),
                ),
                child: Slider(
                  value: volume,
                  onChanged: (v) {
                    if (v > 0) _lastNonZeroVolume = v;
                    controller.setVolume(v);
                  },
                ),
              ),
            ),
          ],
          SizedBox(width: widget.compact ? 2 : 6),
          _HoverIconButton(
            key: _queueButtonKey,
            icon: Icons.queue_music_rounded,
            iconSize: 22,
            color: onSurface.withValues(alpha: 0.74),
            tooltip: '播放列表'.tr,
            onPressed: () => showCurrentPlaylistPopup(
              context,
              anchorContext: _queueButtonKey.currentContext,
            ),
          ),
          const SizedBox(width: 2),
          _HoverIconButton(
            icon: Icons.open_in_full_rounded,
            iconSize: 16,
            color: onSurface.withValues(alpha: 0.6),
            tooltip: null,
            onPressed: widget.onOpenPlayer,
          ),
        ],
      );
    });
  }
}

// ==================== 通用圆角悬停图标按钮 ====================

class _HoverIconButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final Color color;
  final String? tooltip;
  final VoidCallback? onPressed;

  const _HoverIconButton({
    super.key,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.tooltip,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final hoverColor = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.08);

    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, size: iconSize, color: color),
      tooltip: tooltip,
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 32),
        maximumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        hoverColor: hoverColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
