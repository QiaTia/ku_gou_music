import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/services/window_service.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'bottom_control.dart';
import 'sidebar.dart';
import '../router/router.dart';
import '../router/config.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool? _manualCollapsed;
  bool _lastAutoCompact = false;

  @override
  void initState() {
    super.initState();
    if (!Get.isRegistered<LocalRouterController>()) {
      Get.put(
        LocalRouterController(initialRoute: initialRoute, routes: routes),
      );
    }
    if (!Get.isRegistered<MusicController>()) {
      Get.put(MusicController());
    }
    DesktopWindowBridge.sidebarOnToggle = _toggleSidebar;
  }

  @override
  void dispose() {
    if (DesktopWindowBridge.sidebarOnToggle == _toggleSidebar) {
      DesktopWindowBridge.sidebarOnToggle = null;
    }
    super.dispose();
  }

  void _toggleSidebar() {
    final current = _manualCollapsed ?? _lastAutoCompact;
    final next = !current;
    setState(() => _manualCollapsed = next);
    DesktopWindowBridge.sidebarCollapsed.value = next;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final autoCompact =
            constraints.maxWidth < Sidebar.autoCollapseBreakpoint;
        // 跨越断点时回到「自动模式」；同一断点内尊重用户手动折叠选择。
        if (autoCompact != _lastAutoCompact) {
          _lastAutoCompact = autoCompact;
          _manualCollapsed = null;
        }
        final collapsed = _manualCollapsed ?? autoCompact;

        // 自动断点变化时同步顶部窗口栏中的折叠按钮图标（延后到帧末，避免构建期触发通知）
        if (DesktopWindowBridge.sidebarCollapsed.value != collapsed) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                DesktopWindowBridge.sidebarCollapsed.value != collapsed) {
              DesktopWindowBridge.sidebarCollapsed.value = collapsed;
            }
          });
        }

        final scaffold = Scaffold(
          body: Stack(
            children: [
              // 内容区延伸到底栏下方，为液态玻璃底栏提供模糊背景
              Positioned.fill(
                child: Row(
                  children: [
                    ClipRect(child: Sidebar(collapsed: collapsed)),
                    // 内容区只避让上/右安全区；左侧由侧栏背景延伸，底部由播放栏与页面自行处理
                    Expanded(
                      child: SafeArea(
                        left: false,
                        top: true,
                        right: true,
                        bottom: false,
                        child: LocalRouter(),
                      ),
                    ),
                  ],
                ),
              ),
              // 悬浮播放栏只覆盖右侧内容区，与侧栏宽度动画保持同步；
              // 搜索、设置等二级页面在根 Navigator 上覆盖整个壳层，返回后壳层原样保留
              AnimatedPositioned(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                left: (collapsed ? Sidebar.collapsedWidth : Sidebar.width) +
                    Sidebar.safeLeft(context),
                right: 0,
                bottom: 0,
                child: const BottomControl(),
              ),
            ],
          ),
        );

        // 正常桌面应用由 DesktopWindowFrame 统一挂载顶部窗口栏；
        // 单独挂载 HomePage（如测试）且确为桌面平台时才自带一份。
        // 移动端 / iPad 横屏（也使用 HomePage）绝不渲染该窗口栏。
        if (!WindowService.isDesktop || DesktopWindowFrame.hasTopBar(context)) {
          return scaffold;
        }
        return Column(
          children: [
            const DesktopTitleBar(),
            Expanded(child: scaffold),
          ],
        );
      },
    );
  }
}
