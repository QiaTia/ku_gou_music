import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/views/home/mobile/widgets/liquid_glass_bottom_bar.dart';
import 'package:ku_gou_music/views/home/pc/router/config.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

class MobileLayoutPage extends StatefulWidget {
  const MobileLayoutPage({super.key});

  @override
  State<MobileLayoutPage> createState() => _MobileLayoutPageState();
}

class _MobileLayoutPageState extends State<MobileLayoutPage> {
  static const _tabPaths = ['/home', '/discover', '/recently', '/my'];

  DateTime? currentBackPressTime;
  late final MusicController musicController;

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
    musicController = Get.find<MusicController>();
  }

  bool closeOnConfirm() {
    final now = DateTime.now();
    if (currentBackPressTime == null ||
        now.difference(currentBackPressTime!) > const Duration(seconds: 4)) {
      currentBackPressTime = now;
      Get.showSnackbar(
        GetSnackBar(
          message: 'conirmExitApp'.tr,
          duration: const Duration(seconds: 4),
        ),
      );
      return false;
    }
    currentBackPressTime = null;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final routerController = Get.find<LocalRouterController>();
    final isLandscape = AppLayout.isPhoneLandscape(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final rootNavigator = Navigator.of(context, rootNavigator: true);
        // 正常情况下根路由（搜索/设置/详情等）位于最上层时会直接由框架 pop；
        // 这里兜底确保内层返回绝不会误触发退出确认。
        if (rootNavigator.canPop()) {
          rootNavigator.pop();
          return;
        }
        // 已在首页之外的 Tab：先回到首页 Tab，而不是直接退出应用。
        if (routerController.currentRoute != initialRoute) {
          routerController.navigateTo(initialRoute);
          return;
        }
        if (closeOnConfirm()) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        // 横屏时使用左侧导航栏，内容区不再延伸到导航栏下方
        extendBody: !isLandscape,
        body: isLandscape
            ? Row(
                children: [
                  _buildLandscapeRail(context, routerController),
                  const Expanded(child: LocalRouter()),
                ],
              )
            : const LocalRouter(),
        bottomNavigationBar: isLandscape
            ? null
            : _buildBottomSheet(context, routerController),
      ),
    );
  }

  void _handleTabTap(int tapIndex, LocalRouterController routerController) {
    // 我的（末位 Tab）需要登录态
    if (tapIndex == 3 && userInstance.token.isEmpty) {
      Get.toNamed('/login');
      return;
    }
    routerController.navigateTo(_tabPaths[tapIndex]);
  }

  /// 手机横屏左侧导航栏（替代底部 TabBar，释放垂直空间）
  Widget _buildLandscapeRail(
    BuildContext context,
    LocalRouterController routerController,
  ) {
    return SafeArea(
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
        child: Obx(() {
          final index = _tabPaths.indexOf(routerController.currentRoute);
          final currentIndex = index < 0 ? 0 : index;
          return LiquidGlassNavigationRail(
            currentIndex: currentIndex,
            musicController: musicController,
            onTap: (tapIndex) => _handleTabTap(tapIndex, routerController),
          );
        }),
      ),
    );
  }

  /// 底部悬浮液态玻璃 TabBar（移动端不需要播放信息条，仅保留 TabBar）
  Widget _buildBottomSheet(
    BuildContext context,
    LocalRouterController routerController,
  ) {
    return SafeArea(
      top: false,
      child: Container(
        height: 84,
        padding: const EdgeInsets.only(bottom: 10),
        alignment: Alignment.bottomCenter,
        child: Obx(() {
          final index = _tabPaths.indexOf(routerController.currentRoute);
          final currentIndex = index < 0 ? 0 : index;
          return LiquidGlassBottomBar(
            currentIndex: currentIndex,
            musicController: musicController,
            onTap: (tapIndex) => _handleTabTap(tapIndex, routerController),
          );
        }),
      ),
    );
  }
}
