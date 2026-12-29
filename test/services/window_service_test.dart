import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/window_service.dart';

/// 仅提供设置值，跳过真实存储与启动问候语定时器
class _FakeSettingsController extends SettingsController {
  // 跳过真实存储与启动问候语定时器，仅提供测试所需设置值
  @override
  // ignore: must_call_super
  void onInit() {
    values['minimizeToTray'] = 'on';
    values['customTrayMenu'] = 'native';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final windowCalls = <MethodCall>[];
  final trayCalls = <MethodCall>[];

  setUpAll(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('window_manager'), (
      call,
    ) async {
      windowCalls.add(call);
      // windowManager.show() 内部会先查询 isMinimized
      if (call.method == 'isMinimized') return false;
      return true;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('flutter/system_tray'),
      (call) async {
        trayCalls.add(call);
        return true;
      },
    );
  });

  setUp(() {
    windowCalls.clear();
    trayCalls.clear();
  });

  tearDown(() async {
    await WindowService.instance.dispose();
    Get.reset();
    debugDefaultTargetPlatformOverride = null;
  });

  tearDownAll(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('关闭窗口默认隐藏到托盘保活，关闭该设置后关闭则退出', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    final settings = Get.put<SettingsController>(_FakeSettingsController());

    await WindowService.instance.init(
      minimizeToTray: true,
      customTrayMenu: false,
    );

    expect(
      windowCalls.any(
        (c) =>
            c.method == 'setPreventClose' &&
            (c.arguments as Map)['isPreventClose'] == true,
      ),
      isTrue,
    );
    expect(trayCalls.any((c) => c.method == 'InitSystemTray'), isTrue);

    // 点击关闭：隐藏到托盘而不是退出，播放得以继续
    WindowService.instance.onWindowClose();
    await _flushMicrotasks();
    expect(windowCalls.where((c) => c.method == 'hide'), hasLength(1));
    expect(windowCalls.where((c) => c.method == 'destroy'), isEmpty);

    // 设置中关闭「最小化到托盘」后，点击关闭应退出应用
    settings.values['minimizeToTray'] = 'off';
    WindowService.instance.onWindowClose();
    await _flushMicrotasks();
    expect(windowCalls.where((c) => c.method == 'destroy'), hasLength(1));
    expect(windowCalls.where((c) => c.method == 'hide'), hasLength(1));
  });

  test('启动时最小化：托盘可用时隐藏主窗口', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    Get.put<SettingsController>(_FakeSettingsController());

    await WindowService.instance.init(
      minimizeToTray: true,
      customTrayMenu: false,
      startMinimized: true,
    );

    expect(windowCalls.where((c) => c.method == 'hide'), hasLength(1));
  });
}

Future<void> _flushMicrotasks() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}
