import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lyric/flutter_lyric.dart' show LyricView;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/services/window_service.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/music/player_screen.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

class _FakePlaylistAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    Map<String, dynamic> body;
    if (options.path.contains('/v7/get_all_list')) {
      body = {
        'status': 1,
        'data': {
          'info': [
            {
              'name': '我创建的歌单',
              'listid': 11,
              'list_create_userid': 888,
              'count': 3,
              'pic': '',
            },
          ],
        },
      };
    } else if (options.path.contains('/add_song')) {
      body = {'status': 1};
    } else {
      body = {'status': 1, 'data': const <String, dynamic>{}};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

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
    final tempDir = await Directory.systemTemp.createTemp('kgm_player_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (MethodCall methodCall) async => null,
        );
    await GetStorage.init();
    await GetStorage.init(SettingsController.boxName);
    await GetStorage.init('lyric_cache');
    final lyricBox = GetStorage('lyric_cache');
    // 预写歌词缓存，避免测试发起真实网络歌词请求
    await lyricBox.write(
      'lyric_h_p1',
      '[00:00.00] 第一句测试歌词\n[00:05.00] 第二句测试歌词',
    );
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
    final audio = Get.find<AudioService>();
    audio.songList.assignAll([_song('h_p1', '淡香拂云'), _song('h_p2', '云水禅心')]);
    audio.currentIndex.value = 0;
    audio.currentSong.value = audio.songList.first;
    audio.position.value = const Duration(seconds: 2);
    audio.duration.value = const Duration(minutes: 4, seconds: 26);
  });

  tearDown(() {
    WindowService.fullScreenNotifier.value = false;
    DesktopWindowBridge.immersiveTopBar.value = false;
    Get.find<AudioService>().songList.clear();
    Get.find<AudioService>().currentSong.value = null;
  });

  Future<void> pumpPlayerAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const GetMaterialApp(home: MusicPlayerScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  }

  Future<void> pumpFrames(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  group('MusicPlayerScreen 多端布局', () {
    testWidgets('手机竖屏 390x844：封面/歌词滑动切换与队列弹窗', (tester) async {
      await pumpPlayerAt(tester, const Size(390, 844));

      expect(find.text('淡香拂云'), findsOneWidget);
      expect(find.text('巫娜'), findsOneWidget);
      expect(find.text('歌词'), findsOneWidget);

      expect(find.byType(LyricView), findsNothing);

      // 点击歌词入口切换到完整歌词页
      await tester.tap(find.byKey(const ValueKey('phoneLyricEntry')));
      await pumpFrames(tester);
      expect(find.byType(LyricView), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 打开队列底部弹窗
      await tester.tap(find.byTooltip('播放列表'));
      await pumpFrames(tester);
      expect(find.text('云水禅心'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('手机横屏 844x390：左右分栏并支持矮屏滚动，无溢出', (tester) async {
      await pumpPlayerAt(tester, const Size(844, 390));

      expect(find.text('歌词'), findsWidgets);
      expect(find.text('淡香拂云'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('手机端展开播放列表自动定位到当前播放歌曲', (tester) async {
      final audio = Get.find<AudioService>();
      final songs = List.generate(30, (i) => _song('h_q$i', '队列歌曲$i'));
      audio.songList.assignAll(songs);
      audio.currentIndex.value = 20;
      audio.currentSong.value = songs[20];

      await pumpPlayerAt(tester, const Size(390, 844));

      await tester.tap(find.byTooltip('播放列表'));
      await pumpFrames(tester);

      final queueList = find.byType(ListView);
      expect(queueList, findsOneWidget);
      final currentItem = find.descendant(
        of: queueList,
        matching: find.text('队列歌曲20'),
      );
      expect(currentItem, findsOneWidget);
      expect(
        find.descendant(of: queueList, matching: find.text('队列歌曲0')),
        findsNothing,
      );

      // 当前歌曲位于弹窗列表的可视区域内
      final listRect = tester.getRect(queueList);
      final itemRect = tester.getRect(currentItem);
      expect(itemRect.top, greaterThanOrEqualTo(listRect.top));
      expect(itemRect.bottom, lessThanOrEqualTo(listRect.bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('平板竖屏 768x1024：双栏与歌词/队列分段切换', (tester) async {
      await pumpPlayerAt(tester, const Size(768, 1024));

      expect(find.text('淡香拂云'), findsOneWidget);
      expect(find.text('歌词'), findsOneWidget);
      expect(find.text('播放列表'), findsOneWidget);
      expect(find.byType(LyricView), findsOneWidget);

      await tester.tap(find.text('播放列表'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('云水禅心'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('宽屏桌面 1440x900：双栏面板与音量控制', (tester) async {
      await pumpPlayerAt(tester, const Size(1440, 900));

      expect(find.text('淡香拂云'), findsOneWidget);
      expect(find.text('歌词'), findsOneWidget);
      expect(find.byTooltip('静音'), findsOneWidget);
      expect(find.text('SQ'), findsOneWidget);
      expect(find.byType(LyricView), findsOneWidget);

      await tester.tap(find.text('播放列表'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('云水禅心'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切回歌词面板
      await tester.tap(find.text('歌词'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LyricView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('手机小屏矮窗 320x568 不溢出', (tester) async {
      await pumpPlayerAt(tester, const Size(320, 568));
      expect(find.text('淡香拂云'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('桌面播放页更多菜单支持进入全屏、退出全屏与 Esc 退出', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const GetMaterialApp(
          locale: Locale('zh', 'CN'),
          home: MusicPlayerScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('添加到歌单'), findsOneWidget);
      expect(find.text('全屏播放'), findsOneWidget);
      await tester.tap(find.text('全屏播放'));
      await pumpFrames(tester, 6);
      expect(WindowService.fullScreenNotifier.value, isTrue);

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('退出全屏'), findsOneWidget);
      await tester.tap(find.text('退出全屏'));
      await pumpFrames(tester, 6);
      expect(WindowService.fullScreenNotifier.value, isFalse);

      // 再次进入全屏后按 Esc 退出
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('全屏播放'));
      await pumpFrames(tester, 6);
      expect(WindowService.fullScreenNotifier.value, isTrue);

      Focus.of(tester.element(find.byType(Scaffold).first)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await pumpFrames(tester, 6);
      expect(WindowService.fullScreenNotifier.value, isFalse);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('桌面播放页更多菜单可将当前歌曲添加到指定歌单', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final originalAdapter = req.dio.httpClientAdapter;
      final adapter = _FakePlaylistAdapter();
      req.dio.httpClientAdapter = adapter;
      userInstance.clearUser();
      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '测试用户',
        'pic': '',
      });
      try {
        await tester.pumpWidget(
          const GetMaterialApp(home: MusicPlayerScreen()),
        );
        await tester.pump(const Duration(milliseconds: 600));

        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加到歌单'));
        await tester.pumpAndSettle();

        expect(find.byType(AddToPlaylistDialog), findsOneWidget);
        expect(find.text('我创建的歌单'), findsOneWidget);

        await tester.tap(find.text('我创建的歌单'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final addRequests = adapter.requests
            .where((r) => r.path.contains('/add_song'))
            .toList();
        expect(addRequests, hasLength(1));
        // 请求拦截层会把 data 编码成 JSON 字符串再交给 Dio
        final rawData = addRequests.single.data;
        final data = rawData is String
            ? jsonDecode(rawData) as Map<String, dynamic>
            : rawData as Map;
        expect(data['listid'], 11);

        // 等待添加成功 Snackbar 自动消失，避免测试结束时残留动画 Ticker
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      } finally {
        userInstance.clearUser();
        req.dio.httpClientAdapter = originalAdapter;
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('播放页支持使用歌单传入的自定义封面 Hero tag', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const GetMaterialApp(
          home: MusicPlayerScreen(artworkHeroTag: 'playlist_song_custom'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PlayerArtworkHero &&
              widget.tag == 'playlist_song_custom',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('无播放歌曲时手机布局信息完整且歌词入口文字清晰', (tester) async {
      final audio = Get.find<AudioService>();
      audio.songList.clear();
      audio.currentSong.value = null;

      await pumpPlayerAt(tester, const Size(439, 694));
      expect(find.text('暂无播放'), findsOneWidget);
      expect(find.text('选择歌曲开始播放'), findsOneWidget);

      // 歌词入口胶囊中的文字为纯白，不能被白底覆盖
      final labelText = tester.widget<Text>(find.text('歌词'));
      expect(labelText.style?.color, Colors.white);

      // 切到歌词页：无歌时显示空状态提示而非 LyricView
      await tester.tap(find.byKey(const ValueKey('phoneLyricEntry')));
      await pumpFrames(tester);
      expect(find.byType(LyricView), findsNothing);
      expect(find.text('暂无播放'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('桌面播放页沉浸标题栏透明悬浮且不遮挡返回按钮', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      try {
        WindowService.fullScreenNotifier.value = false;
        DesktopWindowBridge.immersiveTopBar.value = true;
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          GetMaterialApp(
            builder: (context, child) =>
                DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
            home: const MusicPlayerScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 700));
        expect(tester.takeException(), isNull);

        // 播放页铺满全窗口，氛围背景一直延伸到窗口顶边
        var playerRect = tester.getRect(find.byType(MusicPlayerScreen));
        expect(playerRect.top, 0);
        expect(playerRect.height, 800);

        // 标题栏透明悬浮在顶部 0~28px 区域
        final barFinder = find.byKey(const ValueKey('desktopCustomTitleBar'));
        final barRect = tester.getRect(barFinder);
        expect(barRect.top, 0);
        expect(barRect.height, DesktopTitleBar.barHeight);
        final barContainer = tester.widget<AnimatedContainer>(barFinder);
        final decoration = barContainer.decoration as BoxDecoration?;
        expect(decoration?.color, Colors.transparent);

        // 返回按钮下移至窗口控制行下方，避免与 macOS 原生按钮重叠
        final backButtonTop = tester
            .getTopLeft(find.byIcon(Icons.arrow_back_rounded))
            .dy;
        expect(backButtonTop, greaterThanOrEqualTo(DesktopTitleBar.barHeight));

        // 退出沉浸状态后恢复普通不透明栏占位，播放页回到栏下方
        DesktopWindowBridge.immersiveTopBar.value = false;
        await tester.pump(); // 启动 AnimatedPadding 动画帧
        await tester.pump(const Duration(milliseconds: 500)); // 推进至动画完成
        playerRect = tester.getRect(find.byType(MusicPlayerScreen));
        expect(playerRect.top, DesktopTitleBar.barHeight);
        expect(tester.takeException(), isNull);
      } finally {
        // testWidgets 结束前会先校验 foundation 调试变量，不能只依赖 addTearDown
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
