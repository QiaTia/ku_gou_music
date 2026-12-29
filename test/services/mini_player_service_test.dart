import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/mini_player_protocol.dart';
import 'package:ku_gou_music/services/mini_player_service.dart';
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
  cover: 'https://example.com/cover.jpg',
);

Future<void> _pumpMicrotasks(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_mp_test_');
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

  group('MiniPlayerService', () {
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
              if (call.method == 'createWindow') return 'mini-1';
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
      settings.values['miniPlayer'] = 'off';
      audio.songList.clear();
      audio.currentSong.value = null;
      audio.position.value = Duration.zero;
      audio.duration.value = Duration.zero;
    });

    tearDown(() async {
      if (Get.isRegistered<MiniPlayerService>()) {
        Get.delete<MiniPlayerService>(force: true);
      }
      settings.values['miniPlayer'] = 'off';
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
                'channel': MiniPlayerProtocol.channelName,
                'method': method,
                'arguments': arguments,
              }),
            ),
            (_) {},
          );
      await _pumpMicrotasks(tester);
    }

    List<Map> invokedOnMiniChannel() => channelCalls
        .where((call) => call.method == 'invokeMethod')
        .map((call) => Map<String, dynamic>.from(call.arguments as Map))
        .where((args) => args['channel'] == MiniPlayerProtocol.channelName)
        .toList();

    testWidgets('开关实时创建/关闭小屏窗口，就绪后同步歌曲与进度', (tester) async {
      final service = MiniPlayerService(supported: true);
      Get.put(service);
      await _pumpMicrotasks(tester);

      audio.currentSong.value = _song('hash_mp_1', '小屏歌曲');
      audio.duration.value = const Duration(milliseconds: 60000);
      audio.position.value = const Duration(milliseconds: 1000);
      settings.values['miniPlayer'] = 'on';
      await _pumpMicrotasks(tester);

      expect(service.isEnabled, isTrue);
      expect(service.windowId, 'mini-1');
      expect(
        windowCalls.any(
          (c) =>
              c.method == 'createWindow' &&
              (c.arguments as Map)['arguments'] ==
                  MiniPlayerProtocol.windowArguments,
        ),
        isTrue,
      );
      // 子窗口未就绪前不推送，避免消息丢失
      expect(invokedOnMiniChannel(), isEmpty);

      await sendFromChild(tester, MiniPlayerProtocol.ready);

      final stateCall = invokedOnMiniChannel().lastWhere(
        (args) => args['method'] == MiniPlayerProtocol.updateState,
      );
      final payload = Map<String, dynamic>.from(stateCall['arguments'] as Map);
      expect(payload['songName'], '小屏歌曲');
      expect(payload['author'], '歌手');
      expect(payload['cover'], 'https://example.com/cover.jpg');
      expect(payload['positionMs'], 1000);
      expect(payload['durationMs'], 60000);

      audio.position.value = const Duration(milliseconds: 6500);
      await _pumpMicrotasks(tester);
      final afterProgress = invokedOnMiniChannel().lastWhere(
        (args) => args['method'] == MiniPlayerProtocol.updateState,
      );
      expect(
        Map<String, dynamic>.from(afterProgress['arguments'] as Map)['positionMs'],
        6500,
      );

      channelCalls.clear();
      settings.values['miniPlayer'] = 'off';
      await _pumpMicrotasks(tester);
      expect(service.isEnabled, isFalse);
      expect(service.windowId, isNull);
      expect(
        invokedOnMiniChannel().any(
          (args) => args['method'] == MiniPlayerProtocol.close,
        ),
        isTrue,
      );
    });

    testWidgets('设置开启时随启动创建窗口，子窗口关闭动作回写设置', (tester) async {
      settings.values['miniPlayer'] = 'on';
      final service = MiniPlayerService(supported: true);
      Get.put(service);
      await _pumpMicrotasks(tester);

      expect(service.isEnabled, isTrue);
      expect(service.windowId, 'mini-1');
      await sendFromChild(tester, MiniPlayerProtocol.ready);
      channelCalls.clear();

      await sendFromChild(
        tester,
        MiniPlayerProtocol.action,
        {'action': MiniPlayerProtocol.actionClose},
      );

      expect(settings.values['miniPlayer'], 'off');
      expect(service.isEnabled, isFalse);
      expect(service.windowId, isNull);
      expect(
        invokedOnMiniChannel().any(
          (args) => args['method'] == MiniPlayerProtocol.close,
        ),
        isTrue,
      );
    });
  });
}
