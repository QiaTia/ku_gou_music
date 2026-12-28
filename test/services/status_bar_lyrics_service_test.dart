import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/lyric_cache_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/services/status_bar_lyrics_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';

SongItemStruct _song(String hash, String name) => SongItemStruct(
  hash: hash,
  audio_id: 1,
  timelen: 60000,
  mvhash: '',
  origin_name: '歌手 - $name',
  privilege: 0,
  author: '歌手',
  is_hq: false,
  name: name,
  is_sq: false,
  cover: '',
);

Future<void> _pumpMicrotasks(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_sbl_test_');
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

  test('LyricCacheService.loadOrFetch 并发合并同一请求并复用缓存', () async {
    final cache = LyricCacheService();
    final hash = 'hash_dedup_${DateTime.now().microsecondsSinceEpoch}';
    var calls = 0;
    cache.downloaderForTest = (h) async {
      calls++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return '[00:00.00]共享歌词';
    };
    try {
      final results = await Future.wait([
        cache.loadOrFetch(hash),
        cache.loadOrFetch(hash),
        cache.loadOrFetch(hash),
      ]);
      expect(calls, 1);
      expect(results, everyElement('[00:00.00]共享歌词'));

      // 后续直接命中缓存，不再调用下载器
      expect(await cache.loadOrFetch(hash), '[00:00.00]共享歌词');
      expect(calls, 1);
    } finally {
      cache.downloaderForTest = null;
    }
  });

  test('LRC 解析兼容多时间标签、小数位补齐并按时间排序', () {
    final lines = parseStatusBarLyric('''
[ti:标题]
[00:05.5]后一句
[00:01.20][00:08.00]重复歌词
[00:00.00] 前一句
[00:03.000]<01:02,100>增强标签
''');
    expect(lines.map((e) => e.timeMs), [0, 1200, 3000, 5500, 8000]);
    expect(lines.map((e) => e.text), ['前一句', '重复歌词', '增强标签', '后一句', '重复歌词']);
  });

  test('状态栏歌词最大字符常量与原生端保持同步', () {
    expect(statusBarNotchMaxTitleChars, 20);
  });

  group('StatusBarLyricsService', () {
    late SettingsController settings;
    late AudioService audio;
    late List<MethodCall> nativeCalls;

    setUp(() async {
      nativeCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('ku_gou_music/status_bar_lyrics'),
            (MethodCall call) async {
              nativeCalls.add(call);
              return true;
            },
          );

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
      settings = Get.find<SettingsController>();
      audio = Get.find<AudioService>();
      settings.values['statusBarLyrics'] = 'off';
      audio.songList.clear();
      audio.currentSong.value = null;
      audio.position.value = Duration.zero;
    });

    tearDown(() async {
      if (Get.isRegistered<StatusBarLyricsService>()) {
        Get.delete<StatusBarLyricsService>(force: true);
      }
      settings.values['statusBarLyrics'] = 'off';
      audio.songList.clear();
      audio.currentSong.value = null;
      await Future<void>.delayed(Duration.zero);
    });

    testWidgets('开关实时同步原生通道、按播放进度更新歌词且支持菜单关闭', (tester) async {
      var loaderCount = 0;
      final service = StatusBarLyricsService(
        supported: true,
        lyricLoader: (song) async {
          loaderCount++;
          return '[00:00.00]第一句\n[00:05.00]第二句\n[00:25.00]第三句';
        },
      );
      Get.put(service);

      audio.currentSong.value = _song('hash_sbl_1', '测试歌曲');
      audio.position.value = const Duration(milliseconds: 1000);
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      expect(service.isEnabled, isTrue);
      expect(settings.refreshHints.contains('statusBarLyrics'), isFalse);
      expect(loaderCount, 1);
      expect(service.computeDisplayText(), '第一句');
      expect(
        nativeCalls.any(
          (c) =>
              c.method == 'setEnabled' &&
              (c.arguments as Map)['enabled'] == true,
        ),
        isTrue,
      );
      final updateCalls = nativeCalls.where((c) => c.method == 'updateLyric');
      expect(updateCalls, isNotEmpty);
      expect(((updateCalls.last.arguments as Map)['text']) as String, '第一句');

      // 进入下一句
      audio.position.value = const Duration(milliseconds: 6500);
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '第二句');

      // 长间奏占位
      audio.position.value = const Duration(milliseconds: 13000);
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '♩ ♩ ♩');

      // 原生菜单关闭歌词 -> 同步回写设置并移除原生项
      nativeCalls.clear();
      service.handleMenuAction('disable');
      await _pumpMicrotasks(tester);
      expect(settings.values['statusBarLyrics'], 'off');
      expect(service.isEnabled, isFalse);
      expect(
        nativeCalls.any(
          (c) =>
              c.method == 'setEnabled' &&
              (c.arguments as Map)['enabled'] == false,
        ),
        isTrue,
      );
    });

    testWidgets('超长歌词下发完整文本与行内进度供原生平滑滚动', (tester) async {
      const longLine = 'abcdefghijklmnopqrstuvwxyz0123456789ABCD';
      final service = StatusBarLyricsService(
        supported: true,
        lyricLoader: (song) async => '[00:00.00]$longLine\n[00:10.00]第二句',
      );
      Get.put(service);

      audio.currentSong.value = _song('hash_long_line', '长歌词歌曲');
      audio.position.value = Duration.zero;
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      expect(service.computeDisplayText(), longLine);
      var state = service.computeDisplayState();
      expect(state.text, longLine);
      expect(state.lineProgress, 0.0);
      expect(state.lineIndex, 0);
      var lastUpdate = nativeCalls.lastWhere((c) => c.method == 'updateLyric');
      expect((lastUpdate.arguments as Map)['text'], longLine);
      expect((lastUpdate.arguments as Map)['lineProgress'], 0.0);
      expect((lastUpdate.arguments as Map)['lineIndex'], 0);

      // 行内播放到 50% 时，滚动进度已提前到 2/3
      audio.position.value = const Duration(milliseconds: 5000);
      await _pumpMicrotasks(tester);
      state = service.computeDisplayState();
      expect(state.lineProgress, closeTo(2 / 3, 0.001));
      lastUpdate = nativeCalls.lastWhere((c) => c.method == 'updateLyric');
      expect((lastUpdate.arguments as Map)['text'], longLine);
      expect(
        (lastUpdate.arguments as Map)['lineProgress'],
        closeTo(2 / 3, 0.001),
      );

      // 行内 75% 前就应完成最后一段滚动，留出时间阅读后半句
      audio.position.value = const Duration(milliseconds: 7500);
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayState().lineProgress, 1.0);
      lastUpdate = nativeCalls.lastWhere((c) => c.method == 'updateLyric');
      expect((lastUpdate.arguments as Map)['lineProgress'], 1.0);

      // 短歌词不需要滚动，进度变化不再触发高频原生调用
      audio.position.value = const Duration(milliseconds: 12000);
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '第二句');
      expect(
        service.computeDisplayState().lineProgress,
        closeTo(0.04 / 0.75, 0.001),
      );
      lastUpdate = nativeCalls.lastWhere((c) => c.method == 'updateLyric');
      expect((lastUpdate.arguments as Map)['text'], '第二句');
      expect((lastUpdate.arguments as Map)['lineProgress'], isNull);
      expect((lastUpdate.arguments as Map)['lineIndex'], 1);

      final callsBefore = nativeCalls.length;
      audio.position.value = const Duration(milliseconds: 13000);
      await _pumpMicrotasks(tester);
      expect(nativeCalls.length, callsBefore);
    });

    testWidgets('最后一句歌词按歌曲时长估算行内进度', (tester) async {
      const lastLine = '只是最后一句比较长的歌词内容用来验证滚动进度估算';
      final service = StatusBarLyricsService(
        supported: true,
        lyricLoader: (song) async => '[00:10.00]$lastLine',
      );
      Get.put(service);

      // _song 的 timelen 为 60000ms，最后一句从 10000ms 开始，中点 35000ms
      audio.currentSong.value = _song('hash_last_long', '尾句歌曲');
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);
      audio.position.value = const Duration(milliseconds: 35000);
      await _pumpMicrotasks(tester);

      final state = service.computeDisplayState();
      expect(state.text, lastLine);
      expect(state.lineProgress, closeTo(2 / 3, 0.001));
      final lastUpdate = nativeCalls.lastWhere((c) => c.method == 'updateLyric');
      expect((lastUpdate.arguments as Map)['text'], lastLine);
      expect(
        (lastUpdate.arguments as Map)['lineProgress'],
        closeTo(2 / 3, 0.001),
      );
    });

    testWidgets('首次取词失败后能从播放页写入的缓存自动恢复歌词同步', (tester) async {
      final cache = LyricCacheService();
      final hash =
          'hash_cache_recover_${DateTime.now().microsecondsSinceEpoch}';
      var downloadCalls = 0;
      cache.downloaderForTest = (h) async {
        downloadCalls++;
        return null; // 模拟状态栏首次网络取词失败
      };
      addTearDown(() => cache.downloaderForTest = null);

      final service = StatusBarLyricsService(supported: true);
      Get.put(service);
      audio.currentSong.value = _song(hash, '并发取词歌曲');
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      expect(downloadCalls, 1);
      expect(service.computeDisplayText(), '并发取词歌曲 - 歌手');

      // 模拟播放页稍后成功下载并写入缓存，状态栏重试计时器应自动吃到缓存。
      await cache.saveLyric(hash, '[00:00.00]第一句缓存歌词\n[00:10.00]第二句缓存歌词');
      audio.position.value = const Duration(milliseconds: 12000);
      await tester.pump(const Duration(seconds: 2));
      await _pumpMicrotasks(tester);

      expect(service.computeDisplayText(), '第二句缓存歌词');
      final callsAfterRecovery = downloadCalls;
      await tester.pump(const Duration(seconds: 3));
      expect(downloadCalls, callsAfterRecovery);
    });

    testWidgets('快速切歌时丢弃旧歌词请求结果，无歌词时回退歌名展示', (tester) async {
      final gate = Completer<String?>();
      final service = StatusBarLyricsService(
        supported: true,
        lyricLoader: (song) {
          if (song.hash == 'hash_slow') return gate.future;
          if (song.hash == 'hash_empty') return Future.value(null);
          return Future.value('[00:00.00]新歌歌词');
        },
      );
      Get.put(service);

      audio.currentSong.value = _song('hash_slow', '慢请求歌曲');
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      audio.currentSong.value = _song('hash_fast', '快请求歌曲');
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '新歌歌词');

      gate.complete('[00:00.00]迟到的旧歌词');
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '新歌歌词');

      // 无歌词内容时回退歌名
      audio.currentSong.value = _song('hash_empty', '无词歌');
      await _pumpMicrotasks(tester);
      expect(service.computeDisplayText(), '无词歌 - 歌手');
    });

    testWidgets('原生 menuAction 回调只下发一次禁用指令', (tester) async {
      final service = StatusBarLyricsService(supported: true);
      Get.put(service);
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      nativeCalls.clear();
      final codec = const StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'ku_gou_music/status_bar_lyrics',
            codec.encodeMethodCall(
              const MethodCall('menuAction', {'action': 'disable'}),
            ),
            (_) {},
          );
      await _pumpMicrotasks(tester);

      expect(settings.values['statusBarLyrics'], 'off');
      expect(service.isEnabled, isFalse);
      final disableCalls = nativeCalls.where((c) => c.method == 'setEnabled');
      expect(disableCalls.length, 1);
      expect((disableCalls.single.arguments as Map)['enabled'], isFalse);
    });

    testWidgets('切换语言时即使歌词文本未变也强制下发新 labels', (tester) async {
      addTearDown(() => settings.values['language'] = '');
      final service = StatusBarLyricsService(supported: true);
      Get.put(service);
      settings.values['statusBarLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      nativeCalls.clear();
      // 直接写 RxMap 触发 ever，避免 setValue 内的 Get.updateLocale 在测试调度阶段重排整树
      settings.values['language'] = 'en';
      await _pumpMicrotasks(tester);

      final updateCalls = nativeCalls.where((c) => c.method == 'updateLyric');
      expect(updateCalls, isNotEmpty);
      expect(
        (updateCalls.last.arguments as Map)['labels'],
        isA<Map>(),
      );
    });
  });
}
