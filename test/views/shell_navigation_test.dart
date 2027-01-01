import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/home/mobile/layout.dart';
import 'package:ku_gou_music/views/home/mobile/widgets/liquid_glass_bottom_bar.dart';
import 'package:ku_gou_music/views/home/pc/router/config.dart' as router_config;
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/search/search.dart';
import 'package:ku_gou_music/views/settings/settings.dart';

Future<void> _pumpFrames(WidgetTester tester, [int count = 16]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final systemCalls = <MethodCall>[];

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_shell_nav_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (call) async => null,
    );
    await GetStorage.init();
    await GetStorage.init(SettingsController.boxName);
    await GetStorage.init('lyric_cache');
  });

  setUp(() async {
    Get.reset();
    systemCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          systemCalls.add(call);
          return null;
        });

    Get.put(SettingsController());
    Get.find<SettingsController>().values['greetings'] = 'off';
    Get.put(SongCacheService());
    Get.put(AudioService());
    Get.put(MusicController());

    // 预置轻量 Tab 页面，避免壳层测试触发首页/发现页真实网络请求
    Get.put(
      LocalRouterController(
        initialRoute: '/home',
        routes: {
          '/home': (_) => const Scaffold(body: Text('mobile-home-tab')),
          '/discover': (_) => const Scaffold(body: Text('mobile-discover-tab')),
          '/recently': (_) => const Scaffold(body: Text('mobile-recent-tab')),
          '/my': (_) => const Scaffold(body: Text('mobile-my-tab')),
        },
      ),
    );
  });

  tearDown(() async {
    Get.closeAllSnackbars();
    Get.reset();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  testWidgets('移动端搜索页与设置页有独立根路由，系统返回键回到壳层而非退出应用', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(
      GetMaterialApp(
        routes: router_config.appRoutes,
        home: const MobileLayoutPage(),
      ),
    );
    await _pumpFrames(tester);

    expect(find.text('mobile-home-tab'), findsOneWidget);
    final router = Get.find<LocalRouterController>();

    // 1. 独立搜索路由 + 系统返回
    Get.toNamed('/search', arguments: {'initialKeyword': ''});
    await _pumpFrames(tester);
    expect(find.byType(SearchPage), findsOneWidget);
    expect(Get.currentRoute, '/search');
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await _pumpFrames(tester, 20);
    expect(find.byType(SearchPage), findsNothing);
    expect(find.text('mobile-home-tab'), findsOneWidget);
    expect(router.currentRoute, '/home');
    expect(Get.isSnackbarOpen, isFalse);
    expect(
      systemCalls.where((c) => c.method == 'SystemNavigator.pop'),
      isEmpty,
    );

    // 2. 独立设置路由 + 系统返回
    Get.toNamed('/settings');
    await _pumpFrames(tester);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(Get.currentRoute, '/settings');
    expect(tester.getSize(find.byType(SettingsPage)), const Size(390, 844));

    expect(await tester.binding.handlePopRoute(), isTrue);
    await _pumpFrames(tester, 20);
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.text('mobile-home-tab'), findsOneWidget);
    expect(Get.isSnackbarOpen, isFalse);
    expect(
      systemCalls.where((c) => c.method == 'SystemNavigator.pop'),
      isEmpty,
    );

    // 3. 非首页 Tab 上按返回先回首页 Tab；在首页才进入双击退出确认
    await tester.tap(find.text('发现'));
    await _pumpFrames(tester);
    expect(router.currentRoute, '/discover');

    await tester.binding.handlePopRoute();
    await _pumpFrames(tester);
    expect(router.currentRoute, '/home');
    expect(find.text('mobile-home-tab'), findsOneWidget);
    expect(Get.isSnackbarOpen, isFalse);

    await tester.binding.handlePopRoute();
    await _pumpFrames(tester, 4);
    expect(Get.isSnackbarOpen, isTrue);
    expect(
      systemCalls.where((c) => c.method == 'SystemNavigator.pop'),
      isEmpty,
    );

    Get.closeAllSnackbars();
    await _pumpFrames(tester, 10);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机横屏使用移动壳层：左侧导航栏替代底部 TabBar，内容不被遮挡', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        routes: router_config.appRoutes,
        home: const MobileLayoutPage(),
      ),
    );
    await _pumpFrames(tester);

    expect(find.text('mobile-home-tab'), findsOneWidget);
    expect(find.byType(LiquidGlassNavigationRail), findsOneWidget);
    expect(find.byType(LiquidGlassBottomBar), findsNothing);

    // 内容区位于左侧导航栏右侧
    final railRect = tester.getRect(find.byType(LiquidGlassNavigationRail));
    final contentRect = tester.getRect(find.text('mobile-home-tab'));
    expect(railRect.width, LiquidGlassNavigationRail.railWidth);
    expect(railRect.top, greaterThanOrEqualTo(0));
    expect(contentRect.left, greaterThanOrEqualTo(railRect.right));

    // 点击左侧导航可切换 Tab
    await tester.tap(find.text('发现'));
    await _pumpFrames(tester);
    expect(Get.find<LocalRouterController>().currentRoute, '/discover');
    expect(find.text('mobile-discover-tab'), findsOneWidget);

    // 旋转回竖屏后恢复底部 TabBar，并保留当前 Tab
    tester.view.physicalSize = const Size(390, 844);
    await _pumpFrames(tester);
    expect(find.byType(LiquidGlassBottomBar), findsOneWidget);
    expect(find.byType(LiquidGlassNavigationRail), findsNothing);
    expect(find.text('mobile-discover-tab'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
