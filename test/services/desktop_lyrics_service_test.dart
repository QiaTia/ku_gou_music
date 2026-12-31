import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/desktop_lyrics_protocol.dart';
import 'package:ku_gou_music/services/desktop_lyrics_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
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
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_dl_test_');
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

  group('DesktopLyricsService', () {
    late SettingsController settings;
    late AudioService audio;
    late List<MethodCall> windowCalls;
    late List<MethodCall> channelCalls;

    setUp(() async {
      windowCalls = [];
      channelCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('mixin.one/desktop_multi_window'),
            (MethodCall call) async {
              windowCalls.add(call);
              if (call.method == 'createWindow') return 'lyrics-1';
              return null;
            },
          );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('mixin.one/desktop_multi_window/channels'),
            (MethodCall call) async {
              channelCalls.add(call);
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
      settings.values['desktopLyrics'] = 'off';
      settings.values['desktopLyricsFont'] = '';
      audio.songList.clear();
      audio.currentSong.value = null;
      audio.position.value = Duration.zero;
    });

    tearDown(() async {
      if (Get.isRegistered<DesktopLyricsService>()) {
        Get.delete<DesktopLyricsService>(force: true);
      }
      settings.values['desktopLyrics'] = 'off';
      audio.songList.clear();
      audio.currentSong.value = null;
      await Future<void>.delayed(Duration.zero);
    });

    Future<void> sendFromChild(
      WidgetTester tester,
      String method, [
      dynamic arguments,
    ]) async {
      final codec = const StandardMethodCodec();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'mixin.one/desktop_multi_window/channels',
            codec.encodeMethodCall(
              MethodCall('methodCall', {
                'channel': DesktopLyricsProtocol.channelName,
                'method': method,
                'arguments': arguments,
              }),
            ),
            (_) {},
          );
      await _pumpMicrotasks(tester);
    }

    List<Map> invokedOnLyricsChannel() => channelCalls
        .where((call) => call.method == 'invokeMethod')
        .map((call) => Map<String, dynamic>.from(call.arguments as Map))
        .where((args) => args['channel'] == DesktopLyricsProtocol.channelName)
        .toList();

    testWidgets('开关实时创建/关闭歌词窗口，就绪后同步歌词、进度与字体', (tester) async {
      var loaderCount = 0;
      final service = DesktopLyricsService(
        supported: true,
        lyricLoader: (song) async {
          loaderCount++;
          return '[00:00.00]第一句\n[00:05.00]第二句\n[00:25.00]第三句';
        },
      );
      Get.put(service);
      await _pumpMicrotasks(tester);

      audio.currentSong.value = _song('hash_dl_1', '桌面歌词歌曲');
      audio.position.value = const Duration(milliseconds: 1000);
      settings.values['desktopLyrics'] = 'on';
      await _pumpMicrotasks(tester);

      expect(service.isEnabled, isTrue);
      expect(service.windowId, 'lyrics-1');
      expect(loaderCount, 1);
      expect(
        windowCalls.any(
          (c) =>
              c.method == 'createWindow' &&
              (c.arguments as Map)['arguments'] ==
                  DesktopLyricsProtocol.windowArguments,
        ),
        isTrue,
      );
      // 子窗口未就绪前不推送，避免消息丢失
      expect(invokedOnLyricsChannel(), isEmpty);

      await sendFromChild(tester, DesktopLyricsProtocol.ready);

      final invoked = invokedOnLyricsChannel();
      final lyricsCall = invoked.firstWhere(
        (args) => args['method'] == DesktopLyricsProtocol.updateLyrics,
      );
      final lyricsPayload =
          Map<String, dynamic>.from(lyricsCall['arguments'] as Map);
      expect(lyricsPayload['songName'], '桌面歌词歌曲');
      expect((lyricsPayload['lines'] as List).length, 3);
      expect((lyricsPayload['lines'] as List).first, [0, '第一句']);

      final progressCall = invoked.lastWhere(
        (args) => args['method'] == DesktopLyricsProtocol.updateProgress,
      );
      final progressPayload =
          Map<String, dynamic>.from(progressCall['arguments'] as Map);
      expect(progressPayload['positionMs'], 1000);

      // 进度变化只推送进度，不重复推送歌词
      final lyricsCountBefore = invokedOnLyricsChannel()
          .where((args) => args['method'] == DesktopLyricsProtocol.updateLyrics)
          .length;
      audio.position.value = const Duration(milliseconds: 6500);
      await _pumpMicrotasks(tester);
      final afterProgress = invokedOnLyricsChannel();
      expect(
        afterProgress
            .where((args) => args['method'] == DesktopLyricsProtocol.updateLyrics)
            .length,
        lyricsCountBefore,
      );
      expect(
        Map<String, dynamic>.from(afterProgress.last['arguments'] as Map)['positionMs'],
        6500,
      );

      // 字体设置变化实时同步到子窗口
      settings.values['desktopLyricsFont'] = 'Microsoft YaHei';
      await _pumpMicrotasks(tester);
      final fontCalls = invokedOnLyricsChannel()
          .where((args) => args['method'] == DesktopLyricsProtocol.updateLyrics)
          .toList();
      expect(
        Map<String, dynamic>.from(fontCalls.last['arguments'] as Map)['fontFamily'],
        'Microsoft YaHei',
      );

      // 关闭开关 -> 通知子窗口关闭并清理窗口状态
      channelCalls.clear();
      settings.values['desktopLyrics'] = 'off';
      await _pumpMicrotasks(tester);
      expect(service.isEnabled, isFalse);
      expect(service.windowId, isNull);
      expect(
        invokedOnLyricsChannel().any(
          (args) => args['method'] == DesktopLyricsProtocol.close,
        ),
        isTrue,
      );
    });

    testWidgets('子窗口关闭动作回写设置并关闭歌词窗口', (tester) async {
      final service = DesktopLyricsService(
        supported: true,
        lyricLoader: (song) async => '[00:00.00]歌词',
      );
      Get.put(service);
      settings.values['desktopLyrics'] = 'on';
      await _pumpMicrotasks(tester);
      await sendFromChild(tester, DesktopLyricsProtocol.ready);
      channelCalls.clear();

      await sendFromChild(
        tester,
        DesktopLyricsProtocol.action,
        {'action': DesktopLyricsProtocol.actionClose},
      );

      expect(settings.values['desktopLyrics'], 'off');
      expect(service.isEnabled, isFalse);
      expect(service.windowId, isNull);
      expect(
        invokedOnLyricsChannel().any(
          (args) => args['method'] == DesktopLyricsProtocol.close,
        ),
        isTrue,
      );
    });

    testWidgets('锁定位置状态实时同步，并支持子窗口切换锁定', (tester) async {
      final service = DesktopLyricsService(
        supported: true,
        lyricLoader: (song) async => '[00:00.00]歌词',
      );
      Get.put(service);
      settings.values['desktopLyrics'] = 'on';
      await _pumpMicrotasks(tester);
      await sendFromChild(tester, DesktopLyricsProtocol.ready);

      Map<String, dynamic> lastLyricsPayload() {
        final call = invokedOnLyricsChannel().lastWhere(
          (args) => args['method'] == DesktopLyricsProtocol.updateLyrics,
        );
        return Map<String, dynamic>.from(call['arguments'] as Map);
      }

      expect(lastLyricsPayload()['locked'], isFalse);

      settings.values['desktopLyricsLocked'] = 'on';
      await _pumpMicrotasks(tester);
      expect(lastLyricsPayload()['locked'], isTrue);

      channelCalls.clear();
      service.handleAction(DesktopLyricsProtocol.actionToggleLock);
      await _pumpMicrotasks(tester);
      expect(settings.values['desktopLyricsLocked'], 'off');
      expect(lastLyricsPayload()['locked'], isFalse);
    });

    testWidgets('快速切歌丢弃旧歌词结果，无歌词时同步空列表', (tester) async {
      final gate = Completer<String?>();
      final service = DesktopLyricsService(
        supported: true,
        lyricLoader: (song) {
          if (song.hash == 'hash_slow') return gate.future;
          return Future.value(null);
        },
      );
      Get.put(service);
      audio.currentSong.value = _song('hash_slow', '慢请求歌曲');
      settings.values['desktopLyrics'] = 'on';
      await _pumpMicrotasks(tester);
      await sendFromChild(tester, DesktopLyricsProtocol.ready);

      audio.currentSong.value = _song('hash_empty', '无词歌曲');
      await _pumpMicrotasks(tester);
      gate.complete('[00:00.00]迟到的旧歌词');
      await _pumpMicrotasks(tester);

      final lyricsCalls = invokedOnLyricsChannel()
          .where((args) => args['method'] == DesktopLyricsProtocol.updateLyrics)
          .toList();
      final payload = Map<String, dynamic>.from(
        lyricsCalls.last['arguments'] as Map,
      );
      expect(payload['songName'], '无词歌曲');
      expect(payload['lines'], isEmpty);
    });
  });
}
