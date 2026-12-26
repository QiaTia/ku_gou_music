import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// 全屏播放页与底部控制栏之间共享的封面 Hero tag
const String kPlayerArtworkHeroTag = 'playerArtwork';

/// 跨页面飞行的专辑封面
///
/// 使用纯静态图像作为 Hero 子树（内部不含旋转或无限动画），自定义 shuttle
/// 只做圆角插值且与两端点渲染结构完全一致，避免默认 Hero 的交叉淡入闪烁、
/// 阴影灰框以及旋转封面在飞行中角度跳变的问题。
class PlayerArtworkHero extends StatelessWidget {
  final double radius;
  final String imageUrl;
  final String tag;

  const PlayerArtworkHero({
    super.key,
    required this.radius,
    required this.imageUrl,
    this.tag = kPlayerArtworkHeroTag,
  });

  static Widget _artworkContent(String imageUrl) {
    if (imageUrl.isEmpty) return const _ArtworkFallback();
    return CachedNetworkImage(
      imageUrl: imageUrl,
      fit: BoxFit.cover,
      placeholder: (_, _) => const _ArtworkFallback(),
      errorWidget: (_, _, _) => const _ArtworkFallback(),
    );
  }

  static Widget _shuttleBuilder(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection flightDirection,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final fromHero = (fromHeroContext.widget as Hero).child;
    final toHero = (toHeroContext.widget as Hero).child;
    final fromMarker = fromHero is _ArtworkMarker ? fromHero : null;
    final toMarker = toHero is _ArtworkMarker ? toHero : null;
    if (fromMarker == null || toMarker == null) {
      return (flightDirection == HeroFlightDirection.push ? toHero : fromHero);
    }

    final imageUrl = fromMarker.imageUrl.isNotEmpty
        ? fromMarker.imageUrl
        : toMarker.imageUrl;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final radius = lerpDouble(
          fromMarker.radius,
          toMarker.radius,
          animation.value,
        )!;
        return Material(
          type: MaterialType.transparency,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: _artworkContent(imageUrl),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: tag,
      flightShuttleBuilder: _shuttleBuilder,
      child: _ArtworkMarker(radius: radius, imageUrl: imageUrl),
    );
  }
}

class _ArtworkMarker extends StatelessWidget {
  final double radius;
  final String imageUrl;

  const _ArtworkMarker({required this.radius, required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF232838),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: PlayerArtworkHero._artworkContent(imageUrl),
      ),
    );
  }
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortest = constraints.biggest.shortestSide;
        final iconSize = shortest.isFinite
            ? (shortest * 0.42).clamp(16.0, 120.0)
            : 28.0;
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2D3345), Color(0xFF1A1E2A)],
            ),
          ),
          child: Center(
            child: Icon(
              Icons.album_rounded,
              size: iconSize,
              color: Colors.white.withValues(alpha: 0.32),
            ),
          ),
        );
      },
    );
  }
}
