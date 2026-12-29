import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_output_service.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';

class _FakeAudioService extends AudioService {
  int pauseCount = 0;

  @override
  Future<void> pause() async {
    pauseCount++;
    audioState.value = AudioState.paused;
  }
}

Future<void> _pumpMicrotasks(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_ao_test_');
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
  });

  group('AudioOutputService', () {
    late SettingsController settings;
    late _FakeAudioService audio;
    late List<Map<String, dynamic>> mockDevices;
    late bool setDeviceResult;
    late List<String> setDeviceCalls;

    setUp(() async {
      mockDevices = [
        {'id': 'dev-1', 'name': '扬声器', 'isDefault': true},
        {'id': 'dev-2', 'name': '耳机', 'isDefault': false},
      ];
      setDeviceResult = true;
      setDeviceCalls = [];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('ku_gou_music/audio_output'),
            (MethodCall call) async {
              if (call.method == 'getAudioOutputDevices') {
                return mockDevices
                    .map((e) => Map<String, dynamic>.from(e))
                    .toList();
              }
              if (call.method == 'setAudioOutputDevice') {
                final args = Map<String, dynamic>.from(call.arguments as Map);
                setDeviceCalls.add(args['id']?.toString() ?? '');
                return setDeviceResult;
              }
              if (call.method == 'getDefaultAudioOutputDeviceId') {
                final def = mockDevices.firstWhere(
                  (e) => e['isDefault'] == true,
                  orElse: () => mockDevices.first,
                );
                return def['id'];
              }
              return null;
            },
          );

      if (!Get.isRegistered<SettingsController>()) {
        Get.put(SettingsController());
      }
      if (!Get.isRegistered<SongCacheService>()) {
        Get.put(SongCacheService());
      }
      settings = Get.find<SettingsController>();
      audio = _FakeAudioService();
      settings.values['audioOutputDevice'] = 'default';
      settings.values['pauseOnAudioOutputChange'] = 'off';
    });

    tearDown(() async {
      if (Get.isRegistered<AudioOutputService>()) {
        Get.delete<AudioOutputService>(force: true);
      }
      settings.values['audioOutputDevice'] = 'default';
      settings.values['pauseOnAudioOutputChange'] = 'off';
      await Future<void>.delayed(Duration.zero);
    });

    testWidgets('启动加载设备并应用已保存设备，设置变化实时切换', (tester) async {
      settings.values['audioOutputDevice'] = 'dev-2';
      final service = AudioOutputService(
        isWindows: true,
        settings: settings,
        audio: audio,
      );
      Get.put<AudioOutputService>(service);
      await _pumpMicrotasks(tester);

      expect(service.switchingSupported.value, isTrue);
      expect(service.devices.map((e) => e.id), ['dev-1', 'dev-2']);
      expect(service.deviceNameOf('dev-2'), '耳机');
      expect(service.selectedDeviceId.value, 'dev-2');
      expect(setDeviceCalls, ['dev-2']);

      settings.values['audioOutputDevice'] = 'dev-1';
      await _pumpMicrotasks(tester);
      expect(service.selectedDeviceId.value, 'dev-1');
      expect(setDeviceCalls.last, 'dev-1');

      // 切换失败时恢复原设备
      setDeviceResult = false;
      final ok = await service.selectDevice('dev-2');
      expect(ok, isFalse);
      expect(service.selectedDeviceId.value, 'dev-1');
    });

    testWidgets('输出设备变化自动暂停，关闭设置后不再暂停', (tester) async {
      settings.values['pauseOnAudioOutputChange'] = 'on';
      final service = AudioOutputService(
        isWindows: true,
        settings: settings,
        audio: audio,
      );
      Get.put<AudioOutputService>(service);
      await _pumpMicrotasks(tester);

      audio.audioState.value = AudioState.playing;
      await service.pollOutputDevicesForTest();
      await _pumpMicrotasks(tester);
      expect(audio.pauseCount, 0);

      // 新增一个输出设备，视为输出设备变化
      mockDevices.add({'id': 'dev-3', 'name': '蓝牙耳机', 'isDefault': false});
      await service.pollOutputDevicesForTest();
      await _pumpMicrotasks(tester);
      expect(audio.pauseCount, 1);
      expect(audio.audioState.value, AudioState.paused);

      // 设备未变化时不重复暂停
      audio.audioState.value = AudioState.playing;
      await service.pollOutputDevicesForTest();
      await _pumpMicrotasks(tester);
      expect(audio.pauseCount, 1);

      // 关闭自动暂停后设备变化不再触发暂停
      settings.values['pauseOnAudioOutputChange'] = 'off';
      await _pumpMicrotasks(tester);
      audio.audioState.value = AudioState.playing;
      mockDevices.removeLast();
      await service.pollOutputDevicesForTest();
      await _pumpMicrotasks(tester);
      expect(audio.pauseCount, 1);
    });
  });
}
