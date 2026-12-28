import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:ku_gou_music/services/window_service.dart';

/// 桌面自定义标题栏与 HomePage 侧栏折叠状态的桥接。
/// 单窗口应用下避免把窗口栏逻辑塞进全局 GetX 控制器。
class DesktopWindowBridge {
  DesktopWindowBridge._();

  static final ValueNotifier<bool> sidebarCollapsed = ValueNotifier<bool>(
    false,
  );

  /// 当前根路由是否展示主侧栏（进入设置/搜索/登录等独立页面时为 false）
  static final ValueNotifier<bool> sidebarVisible = ValueNotifier<bool>(true);

  /// 当前根路由是否使用沉浸式透明叠加标题栏（桌面播放页 /player，非全屏模式）
  static final ValueNotifier<bool> immersiveTopBar = ValueNotifier<bool>(false);
  static VoidCallback? sidebarOnToggle;
}

/// 监听根 Navigator 路由栈，判断当前页面是否展示主侧栏。
/// 一级壳路由（初始路由 '/'）展示侧栏，push 出来的命名二级路由均不展示。
class DesktopWindowRouteObserver extends NavigatorObserver {
  DesktopWindowRouteObserver();

  static bool _showsMainSidebar(Route<dynamic>? route) {
    final name = route?.settings.name;
    return name == null || name == Navigator.defaultRouteName;
  }

  static bool _usesImmersiveTopBar(Route<dynamic>? route) =>
      WindowService.isDesktop && route?.settings.name == '/player';

  static void _syncFromRoute(Route<dynamic>? route) {
    DesktopWindowBridge.sidebarVisible.value = _showsMainSidebar(route);
    DesktopWindowBridge.immersiveTopBar.value = _usesImmersiveTopBar(route);
  }

  /// 仅页面路由（PageRoute）代表壳层/页面切换；菜单、对话框、底部弹窗等
  /// 弹层路由不改写当前页面状态，否则播放页打开「更多」菜单会被误判为
  /// 回到主壳层，导致顶部退出沉浸并重新露出标题栏与侧栏按钮。
  static bool _isPageRoute(Route<dynamic>? route) => route is PageRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_isPageRoute(route)) return;
    _syncFromRoute(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_isPageRoute(route)) return;
    _syncFromRoute(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (!_isPageRoute(newRoute)) return;
    _syncFromRoute(newRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_isPageRoute(route)) return;
    _syncFromRoute(previousRoute);
  }
}

Duration _motionDuration(BuildContext context, Duration duration) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

/// 桌面窗口框架：在 Navigator 上方统一挂载窗口栏。
///
/// 仅桌面平台挂载（macOS 使用原生红黄绿按钮，Windows/Linux 使用自绘圆按钮），
/// 移动端绝不显示该窗口栏。
/// 注意：该层位于 Navigator 的 Overlay 之外，栏内不要直接使用 Tooltip 等
/// 依赖 Overlay 的组件。
class DesktopWindowFrame extends StatelessWidget {
  final Widget child;

  const DesktopWindowFrame({super.key, required this.child});

  static bool hasTopBar(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DesktopTopBarScope>() != null;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: WindowService.fullScreenNotifier,
      builder: (context, isFullScreen, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: DesktopWindowBridge.immersiveTopBar,
          builder: (context, immersive, _) {
            final showBar = !isFullScreen;
            // 普通路由为标题栏让出 28px；沉浸播放页与全屏模式下内容铺满全窗口。
            // Navigator 始终处于同一个 Positioned.fill 槽位，切换时只改顶部 padding，
            // 不会换位或重建路由子树。
            final topInset = (showBar && !immersive)
                ? DesktopTitleBar.barHeight
                : 0.0;

            return _DesktopTopBarScope(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedPadding(
                      duration: isFullScreen
                          ? Duration.zero
                          : _motionDuration(
                              context,
                              const Duration(milliseconds: 280),
                            ),
                      curve: Curves.easeOutCubic,
                      padding: EdgeInsets.only(top: topInset),
                      child: child,
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: DesktopTitleBar.barHeight,
                    child: Offstage(
                      offstage: !showBar,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: _motionDuration(
                          context,
                          const Duration(milliseconds: 480),
                        ),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) => Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, -10 * (1 - t)),
                            child: child,
                          ),
                        ),
                        child: DesktopTitleBar(immersive: immersive),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _DesktopTopBarScope extends InheritedWidget {
  const _DesktopTopBarScope({required super.child});

  @override
  bool updateShouldNotify(covariant _DesktopTopBarScope oldWidget) => false;
}

/// 桌面窗口标题栏（高 28px）。
///
/// - macOS：左侧预留系统原生红黄绿按钮区域，紧挨其右为带动效的侧栏折叠按钮；
/// - Windows / Linux：使用当前自绘的红黄绿三圆按钮（悬停联动显示符号）+ 同一折叠按钮；
/// - 中间及右侧大面积区域可拖拽移动窗口、双击缩放，主题切换平滑过渡。
class DesktopTitleBar extends StatelessWidget {
  /// 沉浸模式（播放页）：背景与底部分隔线透明，让播放页氛围背景透到窗口顶边。
  final bool immersive;

  const DesktopTitleBar({super.key, this.immersive = false});

  static const double barHeight = 28;
  static const double trafficLightSize = 12;
  static const double trafficLightGap = 8;

  /// 自绘红黄绿按钮组左边缘（Windows / Linux）
  static const double trafficLightStart = 10;

  /// macOS 原生红黄绿按钮占位宽度（原生按钮组位于左侧约 8~60px，
  /// 加大到 80 让折叠按钮与原生按钮之间留出充足呼吸间距）
  static const double macNativeButtonInset = 80;

  Future<void> _minimizeWindow() async {
    try {
      await windowManager.minimize();
    } catch (_) {}
  }

  Future<void> _toggleZoomWindow() async {
    try {
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
    } catch (_) {}
  }

  Future<void> _closeWindow() async {
    try {
      await windowManager.close();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final onSurface = theme.colorScheme.onSurface;
    final bgColor = immersive
        ? Colors.transparent
        : theme.scaffoldBackgroundColor;
    final borderColor = immersive
        ? Colors.transparent
        : onSurface.withValues(alpha: 0.06);

    return AnimatedContainer(
      key: const ValueKey('desktopCustomTitleBar'),
      height: barHeight,
      duration: _motionDuration(context, const Duration(milliseconds: 280)),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      child: Material(
        color: Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (isMac)
              const SizedBox(width: macNativeButtonInset)
            else ...[
              const SizedBox(width: trafficLightStart),
              _TrafficLightGroup(
                onClose: _closeWindow,
                onMinimize: _minimizeWindow,
                onZoom: _toggleZoomWindow,
              ),
              const SizedBox(width: 14),
            ],
            // 路由切换到未展示主侧栏的页面时，水平收缩 + 淡出隐藏折叠按钮
            ValueListenableBuilder<bool>(
              valueListenable: DesktopWindowBridge.sidebarVisible,
              builder: (context, visible, _) {
                return AnimatedSwitcher(
                  duration: _motionDuration(
                    context,
                    const Duration(milliseconds: 260),
                  ),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previousChildren, ?currentChild],
                    );
                  },
                  transitionBuilder: (child, animation) {
                    return SizeTransition(
                      sizeFactor: CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                      axis: Axis.horizontal,
                      alignment: Alignment.centerLeft,
                      child: FadeTransition(
                        opacity: CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOut,
                        ),
                        child: child,
                      ),
                    );
                  },
                  child: visible
                      ? const Padding(
                          key: ValueKey('sidebarToggleVisibleSlot'),
                          padding: EdgeInsets.only(right: 4),
                          child: _AnimatedSidebarToggle(),
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('sidebarToggleHiddenSlot'),
                        ),
                );
              },
            ),
            Expanded(child: DragToMoveArea(child: SizedBox.expand())),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// 侧栏折叠按钮：悬停胶囊底色渐入、悬停放大、点击弹性回弹、图标旋转滑动过渡。
class _AnimatedSidebarToggle extends StatefulWidget {
  const _AnimatedSidebarToggle();

  @override
  State<_AnimatedSidebarToggle> createState() => _AnimatedSidebarToggleState();
}

class _AnimatedSidebarToggleState extends State<_AnimatedSidebarToggle>
    with SingleTickerProviderStateMixin {
  bool _hovering = false;
  late final AnimationController _pulseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _pulseScale = TweenSequence<double>(
    [
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.84), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 0.84, end: 1.08), weight: 36),
      TweenSequenceItem(tween: Tween(begin: 1.08, end: 1.0), weight: 34),
    ],
  ).animate(CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut));

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (!MediaQuery.disableAnimationsOf(context)) {
      _pulseController.forward(from: 0);
    }
    DesktopWindowBridge.sidebarOnToggle?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return ValueListenableBuilder<bool>(
      valueListenable: DesktopWindowBridge.sidebarCollapsed,
      builder: (context, collapsed, _) {
        return Semantics(
          button: true,
          label: collapsed ? '展开侧栏' : '收起侧栏',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovering = true),
            onExit: (_) => setState(() => _hovering = false),
            child: GestureDetector(
              onTap: _handleTap,
              child: AnimatedScale(
                scale: _hovering ? 1.1 : 1.0,
                duration: _motionDuration(
                  context,
                  const Duration(milliseconds: 220),
                ),
                curve: Curves.easeOutBack,
                child: ScaleTransition(
                  scale: _pulseScale,
                  child: AnimatedContainer(
                    key: const ValueKey('sidebarCollapseToggle'),
                    width: 28,
                    height: 24,
                    duration: _motionDuration(
                      context,
                      const Duration(milliseconds: 220),
                    ),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: _hovering
                          ? accent.withValues(alpha: 0.14)
                          : Colors.transparent,
                    ),
                    alignment: Alignment.center,
                    child: AnimatedSwitcher(
                      duration: _motionDuration(
                        context,
                        const Duration(milliseconds: 340),
                      ),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (currentChild, previousChildren) {
                        return Stack(
                          alignment: Alignment.center,
                          children: [...previousChildren, ?currentChild],
                        );
                      },
                      transitionBuilder: (child, animation) {
                        final fade = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOut,
                        );
                        final slide =
                            Tween<Offset>(
                              begin: const Offset(0.3, 0),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutCubic,
                              ),
                            );
                        final scale = Tween<double>(begin: 0.72, end: 1.0)
                            .animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutBack,
                              ),
                            );
                        final turns = Tween<double>(begin: -0.2, end: 0)
                            .animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeOutCubic,
                              ),
                            );
                        return FadeTransition(
                          opacity: fade,
                          child: SlideTransition(
                            position: slide,
                            child: ScaleTransition(
                              scale: scale,
                              child: RotationTransition(
                                turns: turns,
                                child: child,
                              ),
                            ),
                          ),
                        );
                      },
                      child: Icon(
                        collapsed
                            ? Icons.menu_rounded
                            : Icons.menu_open_rounded,
                        key: ValueKey<bool>(collapsed),
                        size: 18,
                        color: _hovering
                            ? accent
                            : onSurface.withValues(alpha: 0.74),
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

/// macOS 风格红黄绿三圆按钮组（Windows / Linux 使用）：悬停联动渐入符号。
class _TrafficLightGroup extends StatefulWidget {
  final VoidCallback onClose;
  final VoidCallback onMinimize;
  final VoidCallback onZoom;

  const _TrafficLightGroup({
    required this.onClose,
    required this.onMinimize,
    required this.onZoom,
  });

  @override
  State<_TrafficLightGroup> createState() => _TrafficLightGroupState();
}

class _TrafficLightGroupState extends State<_TrafficLightGroup> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    const size = DesktopTitleBar.trafficLightSize;
    const gap = SizedBox(width: DesktopTitleBar.trafficLightGap);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: SizedBox(
        height: DesktopTitleBar.barHeight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _TrafficLightButton(
              key: const ValueKey('windowCloseButton'),
              color: const Color(0xFFFF5F57),
              symbol: Icons.close_rounded,
              showSymbol: _hovering,
              size: size,
              onTap: widget.onClose,
            ),
            gap,
            _TrafficLightButton(
              key: const ValueKey('windowMinimizeButton'),
              color: const Color(0xFFFEBC2E),
              symbol: Icons.horizontal_rule_rounded,
              showSymbol: _hovering,
              size: size,
              onTap: widget.onMinimize,
            ),
            gap,
            _TrafficLightButton(
              key: const ValueKey('windowZoomButton'),
              color: const Color(0xFF28C840),
              symbol: Icons.add_rounded,
              showSymbol: _hovering,
              size: size,
              onTap: widget.onZoom,
            ),
          ],
        ),
      ),
    );
  }
}

class _TrafficLightButton extends StatelessWidget {
  final Color color;
  final IconData symbol;
  final bool showSymbol;
  final double size;
  final VoidCallback onTap;

  const _TrafficLightButton({
    super.key,
    required this.color,
    required this.symbol,
    required this.showSymbol,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              border: Border.all(
                color: Colors.black.withValues(alpha: 0.12),
                width: 0.8,
              ),
            ),
            alignment: Alignment.center,
            child: AnimatedScale(
              scale: showSymbol ? 1.0 : 0.35,
              duration: _motionDuration(
                context,
                const Duration(milliseconds: 200),
              ),
              curve: Curves.easeOutBack,
              child: AnimatedOpacity(
                opacity: showSymbol ? 1.0 : 0.0,
                duration: _motionDuration(
                  context,
                  const Duration(milliseconds: 150),
                ),
                child: Icon(
                  symbol,
                  size: size * 0.8,
                  color: const Color(0x8A000000),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
