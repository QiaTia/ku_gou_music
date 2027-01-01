import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';

/// 发现页的响应式与共享视觉规范
///
/// 四个板块（歌单 / 榜单 / 新碟 / 新歌）统一使用同一套圆角、间距、筛选胶囊与卡片，
/// 避免出现多个模块各有一套阴影、边框与按钮风格造成的割裂感。
class DiscoverLayout {
  static const double compactBreakpoint = 600;

  /// 移动端悬浮 TabBar 自身高度（MobileLayoutPage 竖屏中为 84）
  static const double mobileTabBarHeight = 84;
  static const double mobileBottomInset = 104;

  /// 手机横屏无底部 TabBar，内容仅保留的呼吸留白
  /// （iOS 横屏 Home Indicator 位于侧边，paddingOf.bottom 恒为 0，属预期）
  static const double phoneLandscapeBottomGap = 24;

  /// 桌面端悬浮底栏播放条高 80 + 底部安全间距 + 呼吸空间
  static const double desktopBottomInset = 116;

  static const double panelRadius = 16;
  static const double cardRadius = 14;

  /// 是否使用紧凑间距：
  /// - 窄宽屏（< 600）沿用原逻辑；
  /// - 手机横屏按移动紧凑样式渲染，避免按桌面宽度展示导致内容被挤压/裁切。
  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < compactBreakpoint ||
      AppLayout.isPhoneLandscape(context);

  /// 内容底部留白：按实际壳层与方向计算，避免被底部 TabBar/播放栏遮挡
  static double bottomInset(BuildContext context) {
    if (AppLayout.useMobileShell(context)) {
      if (AppLayout.isPhoneLandscape(context)) {
        return phoneLandscapeBottomGap + MediaQuery.paddingOf(context).bottom;
      }
      return mobileBottomInset;
    }
    return isCompact(context)
        ? mobileBottomInset
        : BottomControl.reservedBottomHeight(context) + 12;
  }

  static EdgeInsets contentPadding(BuildContext context) => isCompact(context)
      ? const EdgeInsets.fromLTRB(14, 10, 14, 12)
      : const EdgeInsets.fromLTRB(24, 12, 24, 20);

  static double gridMaxExtent(BuildContext context) =>
      isCompact(context) ? 190 : 198;

  static double gridSpacing(BuildContext context) =>
      isCompact(context) ? 12 : 16;

  static double gridAspectRatio(BuildContext context) =>
      isCompact(context) ? 0.67 : 0.73;

  static Color panelColor(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: isDark ? 0.05 : 0.025),
      Color.alphaBlend(
        theme.colorScheme.onSurface.withValues(alpha: isDark ? 0.035 : 0.018),
        theme.colorScheme.surface,
      ),
    );
  }

  static BorderSide panelBorder(BuildContext context) => BorderSide(
    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.065),
  );

  static SliverGridDelegate gridDelegate(BuildContext context) =>
      SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: gridMaxExtent(context),
        mainAxisSpacing: gridSpacing(context),
        crossAxisSpacing: gridSpacing(context),
        childAspectRatio: gridAspectRatio(context),
      );
}

/// 统一的筛选/控制面板：无厚重投影，细描边 + 极浅主题色底
class DiscoverFilterPanel extends StatelessWidget {
  final Widget child;

  const DiscoverFilterPanel({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: DiscoverLayout.panelColor(context),
        borderRadius: BorderRadius.circular(DiscoverLayout.panelRadius),
        border: Border.fromBorderSide(DiscoverLayout.panelBorder(context)),
      ),
      child: Padding(
        padding: EdgeInsets.all(DiscoverLayout.isCompact(context) ? 10 : 12),
        child: child,
      ),
    );
  }
}

/// 筛选行小标题 + 右侧状态/操作
class DiscoverFilterLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;

  const DiscoverFilterLabel({
    super.key,
    required this.icon,
    required this.label,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 15, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.68),
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

/// 统一的筛选胶囊：所有板块共用同一选中/未选中样式
class DiscoverFilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool showCheck;

  const DiscoverFilterChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.showCheck = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final fg = active
        ? primary
        : theme.colorScheme.onSurface.withValues(alpha: 0.72);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? primary.withValues(alpha: isDark ? 0.2 : 0.12)
                : theme.colorScheme.onSurface.withValues(
                    alpha: isDark ? 0.055 : 0.04,
                  ),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? primary.withValues(alpha: 0.26)
                  : theme.colorScheme.onSurface.withValues(alpha: 0.05),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (active && showCheck) ...[
                Icon(Icons.check_rounded, size: 13, color: fg),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 加载细进度线（占位高度固定，显隐不引发布局跳动）
class DiscoverLoadingLine extends StatelessWidget {
  final bool active;

  const DiscoverLoadingLine({super.key, required this.active});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 2,
      child: active
          ? ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 2,
                backgroundColor: Colors.transparent,
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: 0.7),
              ),
            )
          : const SizedBox.expand(),
    );
  }
}

/// 统一封面加载与占位
class DiscoverCoverImage extends StatelessWidget {
  final String imageUrl;
  final IconData icon;
  final double radius;

  const DiscoverCoverImage({
    super.key,
    required this.imageUrl,
    this.icon = Icons.music_note_rounded,
    this.radius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final placeholder = _CoverPlaceholder(primary: primary, icon: icon);
    if (imageUrl.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: placeholder,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        fit: BoxFit.cover,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => placeholder,
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  final Color primary;
  final IconData icon;

  const _CoverPlaceholder({required this.primary, required this.icon});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            primary.withValues(alpha: 0.2),
            primary.withValues(alpha: 0.07),
          ],
        ),
      ),
      child: Center(
        child: Icon(icon, color: primary.withValues(alpha: 0.55), size: 28),
      ),
    );
  }
}

/// 歌单与新碟共用的媒体卡片：大图圆角封面 + 悬停缩放 + 标题/副文案
class DiscoverMediaCard extends StatefulWidget {
  final String imageUrl;
  final String title;
  final String subtitle;
  final String? badgeText;
  final IconData? badgeIcon;
  final String? heroTag;
  final IconData icon;
  final VoidCallback? onTap;

  const DiscoverMediaCard({
    super.key,
    required this.imageUrl,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeText,
    this.badgeIcon = Icons.play_arrow_rounded,
    this.heroTag,
    this.icon = Icons.music_note_rounded,
  });

  @override
  State<DiscoverMediaCard> createState() => _DiscoverMediaCardState();
}

class _DiscoverMediaCardState extends State<DiscoverMediaCard> {
  bool _hovering = false;

  Widget _wrapHero(Widget child) {
    final tag = widget.heroTag;
    return tag != null && tag.isNotEmpty ? Hero(tag: tag, child: child) : child;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(DiscoverLayout.cardRadius + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _wrapHero(
              AspectRatio(
                aspectRatio: 1,
                child: MouseRegion(
                  onEnter: (_) => setState(() => _hovering = true),
                  onExit: (_) => setState(() => _hovering = false),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedScale(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        scale: _hovering ? 1.035 : 1,
                        child: DiscoverCoverImage(
                          imageUrl: widget.imageUrl,
                          icon: widget.icon,
                          radius: DiscoverLayout.cardRadius,
                        ),
                      ),
                      if (widget.badgeText != null &&
                          widget.badgeText!.isNotEmpty)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.badgeIcon != null) ...[
                                  Icon(
                                    widget.badgeIcon,
                                    color: Colors.white,
                                    size: 11,
                                  ),
                                  const SizedBox(width: 2),
                                ],
                                Text(
                                  widget.badgeText!,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 180),
                          scale: _hovering ? 1.08 : 1,
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: primary,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: onSurface.withValues(alpha: 0.9),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Text(
                  widget.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: onSurface.withValues(alpha: 0.54),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 统一的空态 / 错误态
class DiscoverStateView extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData actionIcon;

  const DiscoverStateView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.actionIcon = Icons.refresh_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 30, color: primary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: onSurface.withValues(alpha: 0.86),
                    ),
                  ),
                  if (message != null && message!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: onSurface.withValues(alpha: 0.52),
                      ),
                    ),
                  ],
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: 16),
                    FilledButton.tonalIcon(
                      onPressed: onAction,
                      icon: Icon(actionIcon, size: 17),
                      label: Text(actionLabel!),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 页头右侧圆形操作按钮（与发现页头部按钮一致）
class DiscoverHeaderActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Key? buttonKey;
  final double size;
  final double iconSize;

  const DiscoverHeaderActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.buttonKey,
    this.size = 38,
    this.iconSize = 19,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onTap,
        iconSize: iconSize,
        // style 的 min/max 同时锁死为 size，不混用 constraints 以免被相互覆盖
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: EdgeInsets.zero,
          minimumSize: Size(size, size),
          maximumSize: Size(size, size),
          backgroundColor: active
              ? theme.colorScheme.primary.withValues(alpha: 0.14)
              : theme.colorScheme.onSurface.withValues(
                  alpha: isDark ? 0.06 : 0.04,
                ),
        ),
        icon: Icon(
          icon,
          color: active
              ? theme.colorScheme.primary
              : theme.colorScheme.onSurface.withValues(alpha: 0.72),
        ),
      ),
    );
  }
}

/// 通用分段 Tab 胶囊（与发现页吸顶分段 Tab 同一视觉规范）
class DiscoverSegmentedTabs extends StatelessWidget {
  final List<(String label, IconData icon)> tabs;
  final int activeIndex;
  final ValueChanged<int> onSelect;
  final double height;
  final String itemKeyPrefix;

  const DiscoverSegmentedTabs({
    super.key,
    required this.tabs,
    required this.activeIndex,
    required this.onSelect,
    this.height = 46,
    this.itemKeyPrefix = 'segmentTab_',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final clampedIndex = activeIndex.clamp(0, tabs.length - 1);

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(
          alpha: isDark ? 0.06 : 0.045,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.05),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (tabs.isEmpty) return const SizedBox.shrink();
          final itemWidth = constraints.maxWidth / tabs.length;
          final itemHeight = constraints.maxHeight;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                left: clampedIndex * itemWidth,
                top: 0,
                child: SizedBox(
                  width: itemWidth,
                  height: itemHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF2B2E36)
                            : theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.22 : 0.06,
                            ),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (index, item) in tabs.indexed)
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: ValueKey<String>('$itemKeyPrefix$index'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onSelect(index),
                          child: SizedBox(
                            height: itemHeight,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  item.$2,
                                  size: 15,
                                  color: index == clampedIndex
                                      ? primary
                                      : theme.colorScheme.onSurface.withValues(
                                          alpha: 0.52,
                                        ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    item.$1,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: index == clampedIndex
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: index == clampedIndex
                                          ? primary
                                          : theme.colorScheme.onSurface
                                                .withValues(alpha: 0.62),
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
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 骨架块基础色（静态色块，不启用无限动画，测试与低端设备更友好）
Color discoverSkeletonColor(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Theme.of(
    context,
  ).colorScheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.065);
}
