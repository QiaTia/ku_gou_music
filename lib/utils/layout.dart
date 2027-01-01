import 'package:flutter/widgets.dart';
import 'package:ku_gou_music/services/window_service.dart';

/// 当前界面使用的顶层导航壳层
enum AppShellMode { mobile, desktop }

/// 统一的移动端 / 桌面端布局判定。
///
/// 壳层选择不再仅依赖 `width < height`：
/// - 桌面平台：始终使用 PC 壳层；
/// - 平板横屏（最短边 >= 600dp 且宽 > 高）：使用 PC 壳层，与 iPad 现有一致；
/// - 手机竖屏 / 手机横屏 / 平板竖屏：使用移动壳层。
class AppLayout {
  AppLayout._();

  /// 平板判定阈值（对齐 Android sw600dp，覆盖主流 7~13 寸平板）
  static const double tabletShortestSide = 600;

  /// 手机横屏下歌单 / 歌手页头部（SliverAppBar expandedHeight）的统一高度，
  /// 避免按竖屏比例（如 width * 0.86）撑满有限的横屏高度
  static const double phoneLandscapeHeaderHeight = 172;

  /// 当前应使用的顶层壳层
  static AppShellMode shellMode(BuildContext context) {
    if (WindowService.isDesktop) return AppShellMode.desktop;
    final size = MediaQuery.sizeOf(context);
    if (size.width > size.height && size.shortestSide >= tabletShortestSide) {
      return AppShellMode.desktop;
    }
    return AppShellMode.mobile;
  }

  static bool useMobileShell(BuildContext context) =>
      shellMode(context) == AppShellMode.mobile;

  /// 是否为移动壳层下的横屏（手机横屏）
  static bool isPhoneLandscape(BuildContext context) {
    if (!useMobileShell(context)) return false;
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  /// 是否采用宽版（PC/平板横屏）页面布局：
  /// 手机横屏即使宽度超过 [minWidth] 也保持移动布局。
  static bool useWideLayout(BuildContext context, {double minWidth = 800}) =>
      MediaQuery.sizeOf(context).width >= minWidth &&
      !isPhoneLandscape(context);
}
