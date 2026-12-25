import 'dart:io';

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
import 'package:ku_gou_music/views/music/player_screen.dart';
import 'package:ku_gou_music/views/music/playlist_screen.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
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

  Future<void> pumpBar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1264, 712);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Expanded(child: SizedBox.expand()),
              const BottomControl(),
            ],
          ),
        ),
        getPages: [
          GetPage(name: '/player', page: () => const MusicPlayerScreen()),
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
  });
}
