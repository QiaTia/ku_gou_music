import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart'
    show collectSongToLike;
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

/// PC 底部播放控制栏（80px）
///
/// 三段式布局：
/// - 左侧：Hero 封面 + 歌曲信息 + 音质角标 + 喜欢（点击封面打开全屏播放页）
/// - 中间：随机 / 上一首 / 播放暂停 / 下一首 / 循环 + 可拖动进度条与时间
/// - 右侧：音量（静音切换与滑块）+ 播放队列 + 展开播放页
///
/// 材质沿用液态玻璃配方：高斯模糊 + 半透明深色渐变 + 顶部细腻高光描边。
class BottomControl extends GetView<MusicController> {
  const BottomControl({super.key});

  static const double barHeight = 80;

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
    final accent = Theme.of(context).colorScheme.primary;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          height: barHeight,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xD9161822), Color(0xEC10121A)],
            ),
            border: Border(
              top: BorderSide(color: Color(0x1FFFFFFF), width: 0.8),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                // 左：封面与歌曲信息
                Expanded(
                  flex: 3,
                  child: _LeftSection(controller: controller, accent: accent),
                ),

                const SizedBox(width: 16),

                // 中：主控按钮与进度条
                Expanded(
                  flex: 5,
                  child: _CenterSection(
                    controller: controller,
                    accent: accent,
                    onCycleLoop: _cycleLoopMode,
                  ),
                ),

                const SizedBox(width: 16),

                // 右：音量与队列
                Expanded(
                  flex: 3,
                  child: _RightSection(
                    controller: controller,
                    onOpenPlayer: onPlayerPage,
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

// ==================== 左侧：封面 / 信息 / 收藏 ====================

class _LeftSection extends StatefulWidget {
  final MusicController controller;
  final Color accent;

  const _LeftSection({required this.controller, required this.accent});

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
    return Obx(() {
      final song = controller.currentSong;
      final coverUrl = song?.cover ?? '';
      final liked = song != null && _likedHashes.contains(song.hash);

      return Row(
        children: [
          // Hero 封面（阴影留在外层，避免飞行中出现灰色阴影块）
          GestureDetector(
            onTap: () => Get.toNamed('/player'),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.38),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: PlayerArtworkHero(radius: 12, imageUrl: coverUrl),
              ),
            ),
          ),
          const SizedBox(width: 12),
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
                    style: const TextStyle(
                      color: Colors.white,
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
                            color: Colors.white.withValues(alpha: 0.55),
                            fontSize: 11.5,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (song != null) ...[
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
            color: liked ? widget.accent : Colors.white70,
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
  final VoidCallback onCycleLoop;

  const _CenterSection({
    required this.controller,
    required this.accent,
    required this.onCycleLoop,
  });

  @override
  Widget build(BuildContext context) {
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

      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _HoverIconButton(
                  icon: Icons.shuffle_rounded,
                  iconSize: 19,
                  color: isShuffled ? accent : Colors.white70,
                  tooltip: '随机播放'.tr,
                  onPressed: controller.toggleShuffle,
                ),
                const SizedBox(width: 12),
                _HoverIconButton(
                  icon: Icons.skip_previous_rounded,
                  iconSize: 26,
                  color: Colors.white,
                  tooltip: '上一曲'.tr,
                  onPressed: controller.previousSong,
                ),
                const SizedBox(width: 12),
                Tooltip(
                  message: '播放 / 暂停'.tr,
                  child: _PlayPauseButton(
                    isPlaying: isPlaying,
                    isBuffering: isBuffering,
                    onTap: controller.togglePlayPause,
                  ),
                ),
                const SizedBox(width: 12),
                _HoverIconButton(
                  icon: Icons.skip_next_rounded,
                  iconSize: 26,
                  color: Colors.white,
                  tooltip: '下一曲'.tr,
                  onPressed: controller.nextSong,
                ),
                const SizedBox(width: 12),
                _HoverIconButton(
                  icon: loopIcon,
                  iconSize: 19,
                  color: loopActive ? accent : Colors.white70,
                  tooltip: '切换播放模式'.tr,
                  onPressed: onCycleLoop,
                ),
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
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: _hovering ? 0.32 : 0.2),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: widget.isBuffering
                ? const Padding(
                    padding: EdgeInsets.all(11),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Color(0xFF161822),
                    ),
                  )
                : Icon(
                    widget.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    size: 24,
                    color: const Color(0xFF161822),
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
                  color: Colors.white.withValues(alpha: 0.55),
                  fontSize: 10.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Expanded(
              child: _buildSlider(
                value: shown,
                accent: Theme.of(context).colorScheme.primary,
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
                  color: Colors.white.withValues(alpha: 0.55),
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
        inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
        thumbColor: Colors.white,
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
  final VoidCallback onOpenPlayer;

  const _RightSection({required this.controller, required this.onOpenPlayer});

  @override
  State<_RightSection> createState() => _RightSectionState();
}

class _RightSectionState extends State<_RightSection> {
  double _lastNonZeroVolume = 0.7;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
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
                ? Colors.white.withValues(alpha: 0.4)
                : Colors.white70,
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
          if (width >= 960)
            SizedBox(
              width: 84,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2.5,
                  activeTrackColor: Colors.white.withValues(alpha: 0.85),
                  inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 4,
                  ),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                  overlayColor: Colors.white.withValues(alpha: 0.12),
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
          const SizedBox(width: 6),
          _HoverIconButton(
            icon: Icons.queue_music_rounded,
            iconSize: 22,
            color: Colors.white70,
            tooltip: '播放列表'.tr,
            onPressed: () => Get.toNamed('/playlist'),
          ),
          const SizedBox(width: 2),
          _HoverIconButton(
            icon: Icons.open_in_full_rounded,
            iconSize: 16,
            color: Colors.white.withValues(alpha: 0.65),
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
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.tooltip,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      icon: Icon(icon, size: iconSize, color: color),
      tooltip: tooltip,
      style: IconButton.styleFrom(
        minimumSize: const Size(32, 32),
        maximumSize: const Size(36, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        hoverColor: Colors.white.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
