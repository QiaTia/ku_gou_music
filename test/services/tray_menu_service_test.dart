import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/services/tray_menu_protocol.dart';
import 'package:ku_gou_music/services/tray_menu_service.dart';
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
    final tempDir = await Directory.systemTemp.createTemp('kgm_tray_test_');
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

  group('TrayMenuService', () {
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
              if (call.method == 'createWindow') return 'tray-1';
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
      settings.values['customTrayMenu'] = 'custom';
      settings.values['desktopLyrics'] = 'off';
      settings.values['miniPlayer'] = 'off';
      audio.songList.clear();
      audio.currentSong.value = null;
      audio.position.value = Duration.zero;
      audio.duration.value = Duration.zero;
    });

    tearDown(() async {
      if (Get.isRegistered<TrayMenuService>()) {
        Get.delete<TrayMenuService>(force: true);
      }
      settings.values['customTrayMenu'] = 'native';
      settings.values['desktopLyrics'] = 'off';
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
                'channel': TrayMenuProtocol.channelName,
                'method': method,
                'arguments': arguments,
              }),
            ),
            (_) {},
          );
      await _pumpMicrotasks(tester);
    }

    List<Map<String, dynamic>> invokedOnTrayChannel() => channelCalls
        .where((call) => call.method == 'invokeMethod')
        .map((call) => Map<String, dynamic>.from(call.arguments as Map))
        .where((args) => args['channel'] == TrayMenuProtocol.channelName)
        .toList();

    testWidgets('高级托盘菜单展示歌曲信息并响应切换动作', (tester) async {
      audio.currentSong.value = _song('hash_tray_1', '托盘歌曲');
      audio.duration.value = const Duration(milliseconds: 60000);
      audio.position.value = const Duration(milliseconds: 3000);
      final service = TrayMenuService(supported: true);
      Get.put(service);
      await _pumpMicrotasks(tester);

      await service.show();
      await _pumpMicrotasks(tester);

      expect(service.isVisible, isTrue);
      expect(service.windowId, 'tray-1');
      expect(
        windowCalls.any(
          (c) =>
              c.method == 'createWindow' &&
              (c.arguments as Map)['arguments'] ==
                  TrayMenuProtocol.windowArguments,
        ),
        isTrue,
      );
      expect(invokedOnTrayChannel(), isEmpty);

      await sendFromChild(tester, TrayMenuProtocol.ready);
      final stateCall = invokedOnTrayChannel().lastWhere(
        (args) => args['method'] == TrayMenuProtocol.updateState,
      );
      final payload = Map<String, dynamic>.from(stateCall['arguments'] as Map);
      expect(payload['songName'], '托盘歌曲');
      expect(payload['author'], '歌手');
      expect(payload['positionMs'], 3000);
      expect(payload['durationMs'], 60000);
      expect(payload['show'], isTrue);
      expect(payload['desktopLyricsEnabled'], isFalse);
      expect((payload['labels'] as Map)['showHide'], '显示/隐藏主窗口');

      // 切换桌面歌词
      await sendFromChild(
        tester,
        TrayMenuProtocol.action,
        {'action': TrayMenuProtocol.actionToggleDesktopLyrics},
      );
      expect(settings.values['desktopLyrics'], 'on');
      final toggled = invokedOnTrayChannel().lastWhere(
        (args) => args['method'] == TrayMenuProtocol.updateState,
      );
      expect(
        Map<String, dynamic>.from(toggled['arguments'] as Map)['desktopLyricsEnabled'],
        isTrue,
      );

      // 子窗口失焦隐藏后，再次右键可复用窗口重新弹出
      await sendFromChild(
        tester,
        TrayMenuProtocol.action,
        {'action': TrayMenuProtocol.actionHide},
      );
      expect(service.isVisible, isFalse);
      final createCountBefore = windowCalls
          .where((c) => c.method == 'createWindow')
          .length;
      await service.show();
      await _pumpMicrotasks(tester);
      expect(
        windowCalls.where((c) => c.method == 'createWindow').length,
        createCountBefore,
      );
      final reopened = invokedOnTrayChannel().lastWhere(
        (args) => args['method'] == TrayMenuProtocol.updateState,
      );
      expect(
        Map<String, dynamic>.from(reopened['arguments'] as Map)['show'],
        isTrue,
      );

      // 切换回原生菜单时关闭高级菜单窗口
      channelCalls.clear();
      settings.values['customTrayMenu'] = 'native';
      await _pumpMicrotasks(tester);
      expect(service.windowId, isNull);
      expect(
        invokedOnTrayChannel().any(
          (args) => args['method'] == TrayMenuProtocol.close,
        ),
        isTrue,
      );
    });
  });
}
