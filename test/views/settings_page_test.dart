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
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/layout.dart';
import 'package:ku_gou_music/views/home/pc/layout/sidebar.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/settings/settings.dart';
import 'package:layout/layout.dart';

Future<void> _pumpFrames(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_settings_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.just_audio.methods'),
          (MethodCall methodCall) async => null,
        );
    await GetStorage.init();
    await GetStorage.init(SettingsController.boxName);
    await GetStorage.init('lyric_cache');
  });

  setUp(() {
    if (!Get.isRegistered<SettingsController>()) {
      Get.put(SettingsController());
    }
    if (!Get.isRegistered<SongCacheService>()) {
      Get.put(SongCacheService());
    }
    if (!Get.isRegistered<AudioService>()) {
      Get.put(AudioService());
    }
    if (!Get.isRegistered<MusicController>()) {
      Get.put(MusicController());
    }
    final settings = Get.find<SettingsController>();
    settings.values['minimizeToTray'] = 'on';
    settings.values['greetings'] = 'off';
    if (Get.isRegistered<LocalRouterController>()) {
      Get.delete<LocalRouterController>(force: true);
    }
  });

  testWidgets('PC 进入设置页隐藏应用侧栏与底栏全屏展示，返回后恢复', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF5E8A)),
        ),
        home: const Layout(child: HomePage()),
      ),
    );
    await _pumpFrames(tester, 10);

    // 初始侧边栏展开（200px），底栏可见
    final sidebarClip = find
        .ancestor(of: find.byType(Sidebar), matching: find.byType(ClipRect))
        .first;
    expect(tester.getSize(sidebarClip).width, closeTo(200, 0.5));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byType(BottomControl),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      1.0,
    );

    // 点击侧栏底部「设置」入口
    final settingsEntry = find.descendant(
      of: find.byType(Sidebar),
      matching: find.text('设置'),
    );
    expect(settingsEntry, findsOneWidget);
    await tester.tap(settingsEntry);
    await _pumpFrames(tester, 12);

    // 设置页占满整个窗口，应用侧栏宽度归零，底栏隐藏
    final router = Get.find<LocalRouterController>();
    expect(router.currentRoute, '/settings');
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(tester.getSize(find.byType(SettingsPage)), const Size(1280, 800));
    expect(tester.getSize(sidebarClip).width, closeTo(0, 0.5));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byType(BottomControl),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      0.0,
    );

    // 切换分组并点击整张卡片切换开关
    final soundTab = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.text('声音'),
    );
    await tester.tap(soundTab.first);
    await _pumpFrames(tester, 8);
    expect(find.text('音质选择'), findsOneWidget);

    final settings = Get.find<SettingsController>();
    final cardText = find.text('启动问候语');
    expect(cardText, findsOneWidget);
    await tester.tap(cardText);
    await tester.pump(const Duration(milliseconds: 100));
    expect(settings.values['greetings'], 'on');

    // 点击顶栏返回按钮返回上一页，应用侧栏与底栏恢复
    await tester.tap(find.byKey(const ValueKey('settingsBackButton')));
    await _pumpFrames(tester, 12);
    expect(router.currentRoute, '/home');
    expect(tester.getSize(sidebarClip).width, closeTo(200, 0.5));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(
              of: find.byType(BottomControl),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity,
      1.0,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.delete<LocalRouterController>(force: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('侧栏导航高亮与跳转正常', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = LocalRouterController(
      initialRoute: '/home',
      routes: {
        '/home': (_) => const Scaffold(body: Text('stub_home')),
        '/discover': (_) => const Scaffold(body: Text('stub_discover')),
        '/recently': (_) => const Scaffold(body: Text('stub_recently')),
      },
    );
    Get.put(router);

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Sidebar(),
              Expanded(child: LocalRouter()),
            ],
          ),
        ),
      ),
    );
    await _pumpFrames(tester, 4);

    expect(find.text('Music'), findsOneWidget);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    await tester.tap(find.text('发现'));
    await _pumpFrames(tester, 10);
    expect(router.currentRoute, '/discover');
    expect(find.text('stub_discover'), findsOneWidget);

    await tester.tap(find.text('最近播放'));
    await _pumpFrames(tester, 10);
    expect(router.currentRoute, '/recently');
    expect(find.text('stub_recently'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    Get.delete<LocalRouterController>(force: true);
  });

  testWidgets('移动端窄屏设置页使用顶部分组 Tab 且无溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const GetMaterialApp(home: SettingsPage()));
    await _pumpFrames(tester, 6);

    expect(find.byKey(const ValueKey('settingsBackButton')), findsOneWidget);
    expect(find.text('界面'), findsWidgets);
    expect(find.text('语言'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('系统').first);
    await _pumpFrames(tester, 8);
    expect(find.text('开机自启动'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('恢复出厂设置'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('恢复出厂设置'));
    await _pumpFrames(tester, 6);
    expect(find.text('你确认要恢复出厂设置吗？此操作会清空所有本地设置。'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await _pumpFrames(tester, 6);
    expect(tester.takeException(), isNull);
  });
}
