import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/layout.dart';
import 'package:ku_gou_music/views/home/pc/layout/sidebar.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/music/player_screen.dart';
import 'package:ku_gou_music/views/music/playlist_screen.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

SongItemStruct _song(String hash, String name) => SongItemStruct(
  hash: hash,
  audio_id: 1,
  timelen: 266000,
  mvhash: '',
  origin_name: '巫娜 - $name',
  privilege: 0,
  author: '巫娜',
  is_hq: true,
  name: name,
  is_sq: true,
  cover: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_bar_test_');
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

  setUp(() async {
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
    final audio = Get.find<AudioService>();
    audio.songList.assignAll([_song('h_b1', '淡香拂云'), _song('h_b2', '云水禅心')]);
    audio.currentIndex.value = 0;
    audio.currentSong.value = audio.songList.first;
    audio.position.value = const Duration(seconds: 12);
    audio.duration.value = const Duration(minutes: 4, seconds: 26);
    audio.loopMode.value = LoopMode.off;
  });

  tearDown(() {
    Get.find<AudioService>().songList.clear();
    Get.find<AudioService>().currentSong.value = null;
  });

  Future<void> pumpFrames(WidgetTester tester, [int frames = 14]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pumpBar(WidgetTester tester, {String? sourceRowHeroTag}) async {
    tester.view.physicalSize = const Size(1264, 712);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: sourceRowHeroTag == null
                    ? const SizedBox.expand()
                    : Center(
                        child: SizedBox.square(
                          dimension: 44,
                          child: PlayerArtworkHero(
                            tag: sourceRowHeroTag,
                            radius: 8,
                            imageUrl: '',
                          ),
                        ),
                      ),
              ),
              const BottomControl(),
            ],
          ),
        ),
        getPages: [
          GetPage(
            name: '/player',
            page: () {
              final args = Get.arguments;
              return MusicPlayerScreen(
                artworkHeroTag: args is Map
                    ? args['artworkHeroTag']?.toString()
                    : null,
              );
            },
          ),
          GetPage(
            name: '/playlist',
            page: () => const Scaffold(body: Text('队列页占位')),
          ),
        ],
      ),
    );
    await pumpFrames(tester);
    expect(tester.takeException(), isNull);
  }

  group('BottomControl 桌面底栏', () {
    testWidgets('控制按钮与循环模式逻辑正确，核心 tooltip 唯一', (tester) async {
      await pumpBar(tester);

      // 集成测试依赖的四个按钮各恰好 1 个
      expect(find.byTooltip('播放 / 暂停'), findsOneWidget);
      expect(find.byTooltip('上一曲'), findsOneWidget);
      expect(find.byTooltip('下一曲'), findsOneWidget);
      expect(find.byTooltip('随机播放'), findsOneWidget);

      expect(find.text('淡香拂云'), findsOneWidget);
      expect(find.text('00:12'), findsOneWidget);
      expect(find.text('04:26'), findsOneWidget);

      final audio = Get.find<AudioService>();
      // 循环模式图标随状态联动（off/all 用 repeat，one 用 repeat_one）
      expect(find.byIcon(Icons.repeat_one_rounded), findsNothing);

      audio.loopMode.value = LoopMode.one;
      await pumpFrames(tester, 4);
      expect(find.byIcon(Icons.repeat_one_rounded), findsOneWidget);

      audio.loopMode.value = LoopMode.all;
      await pumpFrames(tester, 4);
      expect(find.byIcon(Icons.repeat_one_rounded), findsNothing);
      expect(find.byIcon(Icons.repeat_rounded), findsWidgets);

      audio.loopMode.value = LoopMode.off;
      await pumpFrames(tester, 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets('封面 Hero 与全屏播放页双向过渡不报错', (tester) async {
      await pumpBar(tester);
      expect(find.byType(PlayerArtworkHero), findsOneWidget);

      await tester.tap(find.text('淡香拂云'));
      await pumpFrames(tester, 20);

      expect(find.byType(MusicPlayerScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      Get.back();
      await pumpFrames(tester, 20);
      expect(find.byType(MusicPlayerScreen), findsNothing);
      expect(find.byType(BottomControl), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('歌单行自定义封面 Hero 与底栏 Hero 同屏往返过渡不冲突', (tester) async {
      const rowHeroTag = 'playlist_song_test_hash_0';
      await pumpBar(tester, sourceRowHeroTag: rowHeroTag);
      expect(find.byType(PlayerArtworkHero), findsNWidgets(2));

      Get.toNamed(
        '/player',
        arguments: <String, dynamic>{'artworkHeroTag': rowHeroTag},
      );
      await pumpFrames(tester, 20);

      expect(find.byType(MusicPlayerScreen), findsOneWidget);
      expect(tester.takeException(), isNull);

      Get.back();
      await pumpFrames(tester, 20);
      expect(find.byType(MusicPlayerScreen), findsNothing);
      expect(find.byType(PlayerArtworkHero), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('桌面底部队列按钮弹出悬浮队列并支持队列内搜索与关闭', (tester) async {
      await pumpBar(tester);

      await tester.tap(find.byTooltip('播放列表'));
      await pumpFrames(tester, 8);

      const popupKey = ValueKey('currentPlaylistPopup');
      final popup = find.byKey(popupKey);
      expect(popup, findsOneWidget);
      expect(tester.getRect(popup).top, greaterThan(100));
      expect(find.text('队列页占位'), findsNothing);
      expect(
        find.descendant(of: popup, matching: find.text('淡香拂云')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: popup, matching: find.text('云水禅心')),
        findsOneWidget,
      );

      await tester.enterText(
        find.descendant(of: popup, matching: find.byType(TextField)),
        '云水',
      );
      await pumpFrames(tester, 2);
      expect(
        find.descendant(of: popup, matching: find.text('淡香拂云')),
        findsNothing,
      );
      expect(
        find.descendant(of: popup, matching: find.text('云水禅心')),
        findsOneWidget,
      );

      // 清空为非空较紧凑、空队列进一步收紧，顶部不再贴近窗口上沿
      final nonEmptyTop = tester.getRect(popup).top;
      Get.find<AudioService>().songList.clear();
      await pumpFrames(tester, 8);
      final emptyRect = tester.getRect(popup);
      expect(emptyRect.height, closeTo(300, 1));
      expect(emptyRect.top, greaterThan(nonEmptyTop + 40));

      await tester.tap(find.byTooltip('关闭播放列表'));
      await pumpFrames(tester, 8);
      expect(popup, findsNothing);
      expect(find.text('队列页占位'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未播放歌曲时底栏信息完整且队列页空态/清空同步正常', (tester) async {
      // 空队列 + 有队列分别验证队列页
      await tester.pumpWidget(
        GetMaterialApp(home: const CurrentPlaylistScreen()),
      );
      final audio = Get.find<AudioService>();
      audio.songList.clear();
      await pumpFrames(tester, 4);
      expect(find.text('播放列表为空'), findsOneWidget);
      expect(find.text('选择歌曲开始播放'), findsWidgets);

      // 恢复两首无封面歌曲（验证不再使用 AssetImage('') 报错）
      audio.songList.assignAll([_song('h_b1', '淡香拂云'), _song('h_b2', '云水禅心')]);
      audio.currentSong.value = audio.songList.first;
      await pumpFrames(tester, 4);
      expect(find.text('淡香拂云'), findsOneWidget);
      expect(find.text('云水禅心'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 点击清空按钮：songList 立即清空，UI 切回空态
      await tester.tap(find.byTooltip('清空列表'));
      await pumpFrames(tester, 4);
      expect(audio.songList, isEmpty);
      expect(audio.currentSong.value, isNull);
      expect(find.text('播放列表为空'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 底栏在无歌状态下显示提示而非空白
      await pumpBar(tester);
      expect(find.text('暂无播放'), findsOneWidget);
      expect(find.text('选择歌曲开始播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> pumpShell(
      WidgetTester tester, {
      required Size size,
      double safeBottom = 0,
      double safeLeft = 0,
      double safeTop = 0,
      double safeRight = 0,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      if (!Get.isRegistered<LocalRouterController>()) {
        Get.put(
          LocalRouterController(
            initialRoute: '/home',
            routes: {
              '/home': (_) => const ColoredBox(color: Colors.transparent),
            },
          ),
        );
      }
      addTearDown(() async {
        if (Get.isRegistered<LocalRouterController>()) {
          await Get.delete<LocalRouterController>(force: true);
        }
      });

      await tester.pumpWidget(
        GetMaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(
              padding: EdgeInsets.fromLTRB(
                safeLeft,
                safeTop,
                safeRight,
                safeBottom,
              ),
            ),
            child: DesktopWindowFrame(child: child!),
          ),
          home: const HomePage(),
        ),
      );
      await pumpFrames(tester, 10);
      expect(tester.takeException(), isNull);
    }

    testWidgets('悬浮播放栏避开侧栏并随侧栏折叠同步移动，底部留出安全间距', (tester) async {
      await pumpShell(tester, size: const Size(1440, 900));

      Finder glassBar() => find.byKey(const ValueKey('bottomControlGlassBar'));
      var barRect = tester.getRect(glassBar());
      expect(barRect.left, greaterThanOrEqualTo(Sidebar.width));
      expect(barRect.height, BottomControl.barHeight);
      expect(900 - barRect.bottom, closeTo(20, 0.5));

      // 侧栏底部设置入口下方同样保留安全留白（24px + 系统安全区）
      final settingsTile = find
          .ancestor(of: find.text('设置'), matching: find.byType(InkWell))
          .first;
      expect(900 - tester.getRect(settingsTile).bottom, closeTo(24, 0.5));

      await tester.tap(find.byKey(const ValueKey('sidebarCollapseToggle')));
      await pumpFrames(tester, 8);
      barRect = tester.getRect(glassBar());
      expect(barRect.left, greaterThan(Sidebar.collapsedWidth));
      expect(barRect.left, lessThan(100));
      expect(tester.takeException(), isNull);
    });

    testWidgets('iPad 横屏适配底部安全区与展开/收起侧栏宽度', (tester) async {
      await pumpShell(tester, size: const Size(1024, 768), safeBottom: 20);

      final glassBar = find.byKey(const ValueKey('bottomControlGlassBar'));
      var barRect = tester.getRect(glassBar);
      expect(barRect.left, greaterThan(Sidebar.collapsedWidth));
      expect(768 - barRect.bottom, closeTo(32, 0.5));

      await tester.tap(find.byKey(const ValueKey('sidebarCollapseToggle')));
      await pumpFrames(tester, 8);
      barRect = tester.getRect(glassBar);
      expect(barRect.left, greaterThan(Sidebar.width));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Android 平板横屏侧栏背景延伸、内容避让左侧状态栏', (tester) async {
      const safeLeft = 28.0;
      await pumpShell(
        tester,
        size: const Size(1024, 768),
        safeLeft: safeLeft,
        safeTop: 12,
        safeRight: 16,
        safeBottom: 20,
      );

      // 侧栏背景铺满到屏幕左边缘，不留黑色状态栏条
      final sidebarRect = tester.getRect(find.byType(Sidebar).first);
      expect(sidebarRect.left, closeTo(0, 0.5));
      expect(sidebarRect.width, closeTo(Sidebar.collapsedWidth + safeLeft, 0.5));
      // 导航项内容避开左侧安全区（紧凑模式ListView水平内边距 10）
      final firstNavTile = tester.getRect(find.byType(Tooltip).first);
      expect(firstNavTile.left, greaterThanOrEqualTo(safeLeft + 10 - 0.5));

      // 底部安全区仍由 BottomControl 单独处理，不与 SafeArea 叠加；
      // 右侧安全区由 BottomControl 自身避让
      final barRect = tester.getRect(
        find.byKey(const ValueKey('bottomControlGlassBar')),
      );
      expect(barRect.left, greaterThanOrEqualTo(sidebarRect.right));
      expect(768 - barRect.bottom, closeTo(32, 0.5));
      expect(1024 - barRect.right, greaterThanOrEqualTo(16 + 12 - 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('iPad 横屏（HomePage）不显示桌面自定义窗口栏', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.put(
        LocalRouterController(
          initialRoute: '/home',
          routes: {'/home': (_) => const ColoredBox(color: Colors.transparent)},
        ),
      );
      addTearDown(() async {
        if (Get.isRegistered<LocalRouterController>()) {
          await Get.delete<LocalRouterController>(force: true);
        }
      });

      await tester.pumpWidget(GetMaterialApp(home: const HomePage()));
      await pumpFrames(tester, 10);

      expect(find.byKey(const ValueKey('desktopCustomTitleBar')), findsNothing);
      expect(find.byKey(const ValueKey('sidebarCollapseToggle')), findsNothing);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('紧凑宽度与深色主题下底栏切换精简控制且不溢出', (tester) async {
      tester.view.physicalSize = const Size(640, 480);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        GetMaterialApp(
          theme: ThemeData.dark(),
          home: const Scaffold(body: BottomControl()),
        ),
      );
      await pumpFrames(tester);

      expect(find.byTooltip('播放 / 暂停'), findsOneWidget);
      expect(find.byTooltip('随机播放'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
