import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/utils/utils.dart';

import 'home.controller.dart';

/// 获取歌单封面（优先弹性封面，回退 imgurl/pic）
String homePlaylistCover(PlaylistModel item, {int size = 480}) {
  for (final raw in [item.flexibleCover, item.imgurl, item.pic]) {
    if (raw != null && raw.trim().isNotEmpty) {
      return getImageUri(raw, size: size);
    }
  }
  return '';
}

/// 首页顶部推荐大卡区（参考 MoeKoeMusic HomeRecommendations）
class HomeRecommendCards extends StatelessWidget {
  final HomeTopController controller;
  final VoidCallback onOpenRanking;
  final VoidCallback onOpenFeaturedPlaylist;

  const HomeRecommendCards({
    super.key,
    required this.controller,
    required this.onOpenRanking,
    required this.onOpenFeaturedPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 标题点击可切换卡片样式（海报大卡 / 图标简洁卡）
        Tooltip(
          message: '切换卡片样式'.tr,
          child: InkWell(
            onTap: controller.toggleRecommendCardStyle,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '推荐'.tr,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: primary,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Obx(
                    () => Icon(
                      controller.useIconCardStyle.value
                          ? Icons.grid_view_rounded
                          : Icons.style_outlined,
                      size: 17,
                      color: primary.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Obx(() {
          final iconStyle = controller.useIconCardStyle.value;
          final coverUrl = controller.recommendSongList.isNotEmpty
              ? controller.recommendSongList.first.coverUrl
              : '';
          final featured = controller.recommendPlayList.isNotEmpty
              ? controller.recommendPlayList.first
              : null;
          return LayoutBuilder(
            builder: (context, constraints) {
              // 手机横屏横向空间充足但高度有限，优先使用三卡并排的矮版布局
              final isWide =
                  constraints.maxWidth >= 900 ||
                  (AppLayout.isPhoneLandscape(context) &&
                      constraints.maxWidth >= 680);
              if (isWide) {
                return SizedBox(
                  height: 172,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 12,
                        child: _RadioCard(
                          controller: controller,
                          coverUrl: coverUrl,
                          iconStyle: iconStyle,
                          isDark: isDark,
                          dense: false,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 9,
                        child: _RankingEntryCard(
                          iconStyle: iconStyle,
                          dense: false,
                          onTap: onOpenRanking,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        flex: 10,
                        child: _FeaturedPlaylistCard(
                          playlist: featured,
                          iconStyle: iconStyle,
                          dense: false,
                          onTap: onOpenFeaturedPlaylist,
                        ),
                      ),
                    ],
                  ),
                );
              }

              // 窄屏（手机/平板竖屏）：电台大卡整行 + 两张入口小卡并排
              return Column(
                children: [
                  SizedBox(
                    height: 146,
                    child: _RadioCard(
                      controller: controller,
                      coverUrl: coverUrl,
                      iconStyle: iconStyle,
                      isDark: isDark,
                      dense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 124,
                          child: _RankingEntryCard(
                            iconStyle: iconStyle,
                            dense: true,
                            onTap: onOpenRanking,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 124,
                          child: _FeaturedPlaylistCard(
                            playlist: featured,
                            iconStyle: iconStyle,
                            dense: true,
                            onTap: onOpenFeaturedPlaylist,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        }),
      ],
    );
  }
}

class _RadioCard extends StatelessWidget {
  final HomeTopController controller;
  final String coverUrl;
  final bool iconStyle;
  final bool isDark;
  final bool dense;

  const _RadioCard({
    required this.controller,
    required this.coverUrl,
    required this.iconStyle,
    required this.isDark,
    required this.dense,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() => _buildCard(context, controller.currentRadioMode));
  }

  Widget _buildCard(BuildContext context, RadioModeInfo mode) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    if (iconStyle) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: controller.cycleRadioMode,
          borderRadius: BorderRadius.circular(20),
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  primary.withValues(alpha: isDark ? 0.2 : 0.13),
                  theme.colorScheme.surface,
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: primary.withValues(alpha: 0.2)),
            ),
            child: Padding(
              padding: EdgeInsets.all(dense ? 14 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      _SoftIconBadge(
                        icon: mode.icon,
                        color: primary,
                        size: dense ? 34 : 42,
                      ),
                      const Spacer(),
                      _PlayCircleButton(
                        isLoading: controller.isFmLoading.value,
                        onTap: controller.playRadio,
                        size: dense ? 32 : 38,
                        backgroundColor: primary,
                        iconColor: Colors.white,
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        mode.subtitle.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 14.5 : 17,
                          fontWeight: FontWeight.w700,
                          color: onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'KuGou FM · ${mode.label.tr}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: onSurface.withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final endColor =
        Color.lerp(primary, const Color(0xFF62DFCE), 0.62) ?? primary;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, endColor],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: isDark ? 0.24 : 0.2),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned(
              right: -36,
              top: -40,
              child: _CircleOutline(
                size: 150,
                color: Colors.white.withValues(alpha: 0.12),
              ),
            ),
            Positioned(
              right: -12,
              bottom: -54,
              child: _CircleOutline(
                size: 110,
                color: Colors.white.withValues(alpha: 0.1),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(dense ? 14 : 18),
              child: Row(
                children: [
                  // 黑胶唱片：中心白色播放键点击播放电台
                  _VinylDisc(
                    size: dense ? 110 : 120,
                    coverUrl: coverUrl,
                    isLoading: controller.isFmLoading.value,
                    onPlay: controller.playRadio,
                  ),
                  SizedBox(width: dense ? 14 : 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Icon(
                              mode.icon,
                              size: 15,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                'KuGou FM · ${mode.label.tr}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: 0.9),
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          mode.subtitle.tr,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: dense ? 15.5 : 18,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          onTap: controller.cycleRadioMode,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.swap_horiz_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '切换模式'.tr,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VinylDisc extends StatelessWidget {
  final double size;
  final String coverUrl;
  final bool isLoading;
  final VoidCallback onPlay;

  const _VinylDisc({
    required this.size,
    required this.coverUrl,
    required this.isLoading,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF202028),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
              border: Border.all(color: Colors.white24, width: 1.5),
            ),
          ),
          Container(
            width: size * 0.82,
            height: size * 0.82,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white12, width: 1.5),
            ),
          ),
          Container(
            width: size * 0.62,
            height: size * 0.62,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white10, width: 1.5),
            ),
          ),
          ClipOval(
            child: SizedBox(
              width: size * 0.48,
              height: size * 0.48,
              child: coverUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: coverUrl.replaceAll('{size}', '200'),
                      fit: BoxFit.cover,
                      placeholder: (context, url) =>
                          Container(color: const Color(0xFF34343E)),
                      errorWidget: (context, url, error) => Container(
                        color: const Color(0xFF34343E),
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: Colors.white54,
                          size: 22,
                        ),
                      ),
                    )
                  : Container(
                      color: const Color(0xFF34343E),
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: Colors.white54,
                        size: 22,
                      ),
                    ),
            ),
          ),
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 3,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: isLoading ? null : onPlay,
              child: Tooltip(
                message: '播放电台'.tr,
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(9),
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        )
                      : Icon(
                          Icons.play_arrow_rounded,
                          color: Theme.of(context).colorScheme.primary,
                          size: 22,
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleOutline extends StatelessWidget {
  final double size;
  final Color color;

  const _CircleOutline({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.5),
        ),
      ),
    );
  }
}

class _RankingEntryCard extends StatelessWidget {
  final bool iconStyle;
  final bool dense;
  final VoidCallback onTap;

  const _RankingEntryCard({
    required this.iconStyle,
    required this.dense,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final accent = Color.lerp(primary, const Color(0xFF7C6CF6), 0.5) ?? primary;

    return _EntrySurface(
      onTap: onTap,
      borderRadius: 20,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.12), Colors.transparent],
          ),
        ),
        padding: EdgeInsets.all(dense ? 14 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                _SoftIconBadge(
                  icon: Icons.leaderboard_rounded,
                  color: accent,
                  size: dense ? 34 : 46,
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: onSurface.withValues(alpha: 0.35),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '音乐榜单'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: dense ? 14.5 : 19,
                    fontWeight: FontWeight.w800,
                    color: onSurface,
                  ),
                ),
                SizedBox(height: dense ? 3 : 6),
                Text(
                  '发现你的专属好歌'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: dense ? 11 : 13,
                    color: onSurface.withValues(alpha: 0.56),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FeaturedPlaylistCard extends StatelessWidget {
  final PlaylistModel? playlist;
  final bool iconStyle;
  final bool dense;
  final VoidCallback onTap;

  const _FeaturedPlaylistCard({
    required this.playlist,
    required this.iconStyle,
    required this.dense,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final accent =
        Color.lerp(primary, const Color(0xFF2EC4A6), 0.45) ?? primary;
    final cover = playlist == null
        ? ''
        : homePlaylistCover(playlist!, size: 240);

    return _EntrySurface(
      onTap: onTap,
      borderRadius: 20,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withValues(alpha: 0.11), Colors.transparent],
          ),
        ),
        padding: EdgeInsets.all(dense ? 14 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                SizedBox(
                  width: dense ? 38 : 50,
                  height: dense ? 38 : 50,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: cover.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: cover,
                            fit: BoxFit.cover,
                            errorWidget: (context, url, error) =>
                                _CoverFallback(accent: accent),
                          )
                        : _CoverFallback(accent: accent),
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: onSurface.withValues(alpha: 0.35),
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '精选歌单'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: dense ? 14.5 : 19,
                    fontWeight: FontWeight.w800,
                    color: onSurface,
                  ),
                ),
                SizedBox(height: dense ? 3 : 6),
                Text(
                  '送给也喜欢音乐的你'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: dense ? 11 : 13,
                    color: onSurface.withValues(alpha: 0.56),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverFallback extends StatelessWidget {
  final Color accent;

  const _CoverFallback({required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: accent.withValues(alpha: 0.16),
      child: Icon(Icons.queue_music_rounded, color: accent, size: 22),
    );
  }
}

class _EntrySurface extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  final double borderRadius;

  const _EntrySurface({
    required this.child,
    required this.onTap,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(borderRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: onSurface.withValues(alpha: 0.06)),
              borderRadius: BorderRadius.circular(borderRadius),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SoftIconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const _SoftIconBadge({
    required this.icon,
    required this.color,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: color, size: size * 0.54),
    );
  }
}

class _PlayCircleButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onTap;
  final double size;
  final Color backgroundColor;
  final Color iconColor;

  const _PlayCircleButton({
    required this.isLoading,
    required this.onTap,
    required this.size,
    required this.backgroundColor,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: isLoading ? null : onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: isLoading
              ? Padding(
                  padding: EdgeInsets.all(size * 0.3),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation<Color>(iconColor),
                  ),
                )
              : Icon(
                  Icons.play_arrow_rounded,
                  color: iconColor,
                  size: size * 0.62,
                ),
        ),
      ),
    );
  }
}
