import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/system_settings_service.dart';

Future<void> _pumpMicrotasks(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_sys_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    await GetStorage.init();
    await GetStorage.init(SettingsController.boxName);
  });

  testWidgets('阻止系统休眠与禁用后台节流随设置实时生效', (tester) async {
    final calls = <bool>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('ku_gou_music/system'),
          (MethodCall call) async {
            if (call.method == 'setPreventSleep') {
              calls.add(call.arguments == true);
              return true;
            }
            return null;
          },
        );

    if (!Get.isRegistered<SettingsController>()) {
      Get.put(SettingsController());
    }
    final settings = Get.find<SettingsController>();
    settings.values['preventAppSuspension'] = 'on';
    settings.values['backgroundThrottling'] = 'on';

    final service = SystemSettingsService(
      settings: settings,
      isDesktop: true,
      isWindows: true,
    );
    Get.put<SystemSettingsService>(service);
    await _pumpMicrotasks(tester);

    expect(service.preventSleepEnabled, isTrue);
    expect(service.backgroundThrottlingDisabled, isTrue);
    expect(service.keepAliveActive, isTrue);
    expect(calls, [true]);

    // 关闭阻止休眠
    settings.values['preventAppSuspension'] = 'off';
    await _pumpMicrotasks(tester);
    expect(service.preventSleepEnabled, isFalse);
    expect(calls, [true, false]);

    // 关闭禁用后台节流
    settings.values['backgroundThrottling'] = 'off';
    await _pumpMicrotasks(tester);
    expect(service.backgroundThrottlingDisabled, isFalse);
    expect(service.keepAliveActive, isFalse);

    // 重新开启后在服务销毁时释放系统休眠锁
    settings.values['preventAppSuspension'] = 'on';
    settings.values['backgroundThrottling'] = 'on';
    await _pumpMicrotasks(tester);
    expect(calls, [true, false, true]);
    expect(service.keepAliveActive, isTrue);

    Get.delete<SystemSettingsService>(force: true);
    await _pumpMicrotasks(tester);
    expect(calls, [true, false, true, false]);

    settings.values['preventAppSuspension'] = 'off';
    settings.values['backgroundThrottling'] = 'off';
    // 等待设置控制器的启动问候语定时器结束，避免测试结束时报 pending timer
    await tester.pump(const Duration(seconds: 2));
  });
}
