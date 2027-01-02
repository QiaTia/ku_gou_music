import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/settings/settings_model.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_output_service.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/layout/layout.dart';
import 'package:ku_gou_music/views/home/pc/layout/sidebar.dart';
import 'package:ku_gou_music/views/home/pc/router/config.dart' as router_config;
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/settings/settings.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'package:layout/layout.dart';

Future<void> _pumpFrames(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_settings_test_');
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
    final settings = Get.find<SettingsController>();
    settings.values['minimizeToTray'] = 'on';
    settings.values['greetings'] = 'off';
    if (Get.isRegistered<LocalRouterController>()) {
      Get.delete<LocalRouterController>(force: true);
    }
  });

  testWidgets('设置页作为根路由全屏覆盖壳层，返回后壳层与侧栏状态保持原状', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF5E8A)),
        ),
        routes: router_config.appRoutes,
        home: const Layout(child: HomePage()),
      ),
    );
    await _pumpFrames(tester, 10);

    final sidebarClip = find
        .ancestor(of: find.byType(Sidebar), matching: find.byType(ClipRect))
        .first;
    expect(tester.getSize(sidebarClip).width, closeTo(200, 0.5));
    expect(find.byType(BottomControl), findsOneWidget);

    final settingsEntry = find.descendant(
      of: find.byType(Sidebar),
      matching: find.text('设置'),
    );
    await tester.tap(settingsEntry);
    await _pumpFrames(tester, 12);

    // 根路由设置页全屏覆盖整个窗口（侧栏/底栏保留在下方 Offstage 中）
    final router = Get.find<LocalRouterController>();
    expect(Get.currentRoute, '/settings');
    expect(router.currentRoute, '/home');
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(tester.getSize(find.byType(SettingsPage)), const Size(1280, 800));
    expect(find.byType(Sidebar), findsNothing);
    final sidebarBehindRoute = find
        .byType(Sidebar, skipOffstage: false)
        .evaluate()
        .single;
    final sidebarBox = sidebarBehindRoute.renderObject as RenderBox;
    expect(sidebarBox.size.width, closeTo(200, 0.5));
    expect(find.byType(BottomControl), findsNothing);
    final settingsRoute = ModalRoute.of(
      tester.element(find.byType(SettingsPage)),
    );
    expect(settingsRoute, isA<PageRoute<dynamic>>());
    expect(settingsRoute?.settings.name, '/settings');

    // 切换分组并点击整张卡片切换开关
    final soundTab = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.text('声音'),
    );
    await tester.tap(soundTab.first);
    await _pumpFrames(tester, 8);
    expect(find.text('音质选择'), findsOneWidget);

    final settings = Get.find<SettingsController>();
    final cardText = find.text('平衡音频响度');
    expect(cardText, findsOneWidget);
    final beforeToggle = settings.values['loudnessNormalization'];
    await tester.tap(cardText);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      settings.values['loudnessNormalization'],
      beforeToggle == 'on' ? 'off' : 'on',
    );

    // 点击顶栏返回按钮 pop 根路由，壳层原样恢复
    await tester.tap(find.byKey(const ValueKey('settingsBackButton')));
    await _pumpFrames(tester, 12);
    expect(Get.currentRoute, isNot('/settings'));
    expect(find.byType(SettingsPage), findsNothing);
    expect(router.currentRoute, '/home');
    expect(tester.getSize(sidebarClip).width, closeTo(200, 0.5));
    expect(find.byType(BottomControl), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    Get.delete<LocalRouterController>(force: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('侧栏导航高亮与跳转正常', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = LocalRouterController(
      initialRoute: '/home',
      routes: {
        '/home': (_) => const Scaffold(body: Text('stub_home')),
        '/discover': (_) => const Scaffold(body: Text('stub_discover')),
        '/recently': (_) => const Scaffold(body: Text('stub_recently')),
      },
    );
    Get.put(router);

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const Sidebar(),
              Expanded(child: LocalRouter()),
            ],
          ),
        ),
      ),
    );
    await _pumpFrames(tester, 4);

    expect(find.text('Music'), findsOneWidget);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('发现'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    await tester.tap(find.text('发现'));
    await _pumpFrames(tester, 10);
    expect(router.currentRoute, '/discover');
    expect(find.text('stub_discover'), findsOneWidget);

    await tester.tap(find.text('最近播放'));
    await _pumpFrames(tester, 10);
    expect(router.currentRoute, '/recently');
    expect(find.text('stub_recently'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    Get.delete<LocalRouterController>(force: true);
  });

  testWidgets('移动端窄屏设置页使用顶部分组 Tab 且无溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const GetMaterialApp(home: SettingsPage()));
    await _pumpFrames(tester, 6);

    expect(find.byKey(const ValueKey('settingsBackButton')), findsOneWidget);
    expect(find.text('界面'), findsWidgets);
    expect(find.text('语言'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('系统').first);
    await _pumpFrames(tester, 8);
    expect(find.text('禁用GPU加速(重启生效)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('恢复出厂设置'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('恢复出厂设置'));
    await _pumpFrames(tester, 6);
    expect(find.text('你确认要恢复出厂设置吗？此操作会清空所有本地设置。'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await _pumpFrames(tester, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机横屏 844x390 设置页保持移动端顶部分组 Tab 且无溢出', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const GetMaterialApp(home: SettingsPage()));
    await _pumpFrames(tester, 6);

    expect(find.byKey(const ValueKey('settingsBackButton')), findsOneWidget);
    expect(find.text('界面'), findsWidgets);
    expect(find.text('语言'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('系统').first);
    await _pumpFrames(tester, 8);
    expect(find.text('禁用GPU加速(重启生效)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏自动收起侧栏为图标栏，支持手动展开与跨断点自动恢复', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Get.put(
      LocalRouterController(
        initialRoute: '/home',
        routes: {
          '/home': (_) => const Scaffold(body: Text('home-stub')),
          '/discover': (_) => const Scaffold(body: Text('discover-stub')),
        },
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        routes: router_config.appRoutes,
        home: const DesktopWindowFrame(child: Layout(child: HomePage())),
      ),
    );
    await _pumpFrames(tester, 10);

    final sidebarFinder = find.byType(Sidebar);
    expect(
      tester.getSize(sidebarFinder).width,
      closeTo(Sidebar.collapsedWidth, 0.5),
    );
    expect(find.text('首页'), findsNothing);
    expect(find.text('home-stub'), findsOneWidget);

    // 手动展开
    await tester.tap(find.byKey(const ValueKey('sidebarCollapseToggle')));
    await _pumpFrames(tester, 10);
    expect(tester.getSize(sidebarFinder).width, closeTo(Sidebar.width, 0.5));
    expect(find.text('首页'), findsOneWidget);

    // 手动收起
    await tester.tap(find.byKey(const ValueKey('sidebarCollapseToggle')));
    await _pumpFrames(tester, 10);
    expect(
      tester.getSize(sidebarFinder).width,
      closeTo(Sidebar.collapsedWidth, 0.5),
    );

    // 拉宽跨过断点后回到自动展开，再缩小自动收起
    tester.view.physicalSize = const Size(1280, 800);
    await _pumpFrames(tester, 10);
    expect(tester.getSize(sidebarFinder).width, closeTo(Sidebar.width, 0.5));

    tester.view.physicalSize = const Size(880, 700);
    await _pumpFrames(tester, 10);
    expect(
      tester.getSize(sidebarFinder).width,
      closeTo(Sidebar.collapsedWidth, 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('一级 Tab 切换不压入 Navigator 栈且保留已访问页面状态', (tester) async {
    final router = Get.put(
      LocalRouterController(
        initialRoute: '/home',
        routes: {
          '/home': (_) => const _CounterTab(),
          '/discover': (_) => const Scaffold(body: Text('tab-discover')),
          '/recently': (_) => const Scaffold(body: Text('tab-recently')),
        },
      ),
    );

    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: LocalRouter())),
    );
    await _pumpFrames(tester, 4);

    await tester.tap(find.text('count:0'));
    await _pumpFrames(tester, 2);
    expect(find.text('count:1'), findsOneWidget);

    for (var i = 0; i < 4; i++) {
      router.navigateTo('/discover');
      await _pumpFrames(tester, 2);
      expect(find.text('tab-discover'), findsOneWidget);
      expect(find.text('count:1'), findsNothing);

      router.navigateTo('/recently');
      await _pumpFrames(tester, 2);
      expect(find.text('tab-recently'), findsOneWidget);

      router.navigateTo('/home');
      await _pumpFrames(tester, 2);
      expect(find.text('count:1'), findsOneWidget);
    }

    final context = tester.element(find.byType(LocalRouter));
    expect(Navigator.of(context).canPop(), isFalse);
    expect(router.canBack.value, isFalse);
    expect(router.openRouteList, hasLength(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('状态栏歌词模型完善：Mac 即时切换无重启提示，非 Mac 隐藏并拒绝写入', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = Get.find<SettingsController>();
    settings.values['statusBarLyrics'] = 'off';
    settings.refreshHints.remove('statusBarLyrics');
    GetStorage(SettingsController.boxName).write('statusBarLyrics', 'off');
    final item = settings.getItem('statusBarLyrics')!;
    expect(item.availability, SettingAvailability.darwin);
    expect(item.type, SettingItemType.toggle);
    expect(item.defaultValue, 'off');
    expect(item.showRefreshHint, isFalse);
    expect(item.unavailableText, isNotEmpty);
    expect(item.options.map((e) => e.value), ['on', 'off']);

    await tester.pumpWidget(
      const GetMaterialApp(locale: Locale('zh', 'CN'), home: SettingsPage()),
    );
    await _pumpFrames(tester, 8);
    await tester.tap(find.text('歌词').first);
    await _pumpFrames(tester, 8);

    if (Platform.isMacOS) {
      expect(settings.isItemVisible(item), isTrue);
      expect(find.text('状态栏歌词'), findsOneWidget);
      await tester.tap(find.text('状态栏歌词'));
      await _pumpFrames(tester, 4);
      expect(settings.values['statusBarLyrics'], 'on');
      expect(settings.refreshHints.contains('statusBarLyrics'), isFalse);
      expect(find.text('重启后生效'), findsNothing);
      expect(settings.toggle(item), isTrue);
      expect(settings.values['statusBarLyrics'], 'off');
    } else {
      expect(settings.isItemVisible(item), isFalse);
      expect(find.text('状态栏歌词'), findsNothing);
      expect(settings.toggle(item), isFalse);
      expect(settings.setValue('statusBarLyrics', 'on'), isFalse);
      expect(settings.values['statusBarLyrics'], 'off');
      expect(settings.unavailableTextOf(item), isNotEmpty);
    }

    GetStorage(SettingsController.boxName).write('statusBarLyrics', 'off');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('声音设置：启动问候语可切换，音频输出设备列表可切换并处理失败', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = Get.find<SettingsController>();
    settings.values['greetings'] = 'off';
    settings.values['audioOutputDevice'] = 'default';
    settings.values['pauseOnAudioOutputChange'] = 'off';
    settings.values['loudnessNormalization'] = 'off';

    var setDeviceResult = true;
    final setDeviceCalls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('ku_gou_music/audio_output'),
          (MethodCall call) async {
            if (call.method == 'getAudioOutputDevices') {
              return [
                {'id': 'dev-1', 'name': '扬声器', 'isDefault': true},
                {'id': 'dev-2', 'name': '耳机', 'isDefault': false},
              ];
            }
            if (call.method == 'setAudioOutputDevice') {
              final args = Map<String, dynamic>.from(call.arguments as Map);
              setDeviceCalls.add(args['id']?.toString() ?? '');
              return setDeviceResult;
            }
            return null;
          },
        );
    if (Get.isRegistered<AudioOutputService>()) {
      Get.delete<AudioOutputService>(force: true);
    }
    final audioOutput = AudioOutputService(
      isWindows: true,
      settings: settings,
      audio: Get.find<AudioService>(),
    );
    Get.put<AudioOutputService>(audioOutput);

    await tester.pumpWidget(
      const GetMaterialApp(locale: Locale('zh', 'CN'), home: SettingsPage()),
    );
    await _pumpFrames(tester, 10);
    await tester.tap(find.text('声音').first);
    await _pumpFrames(tester, 8);

    // 启动问候语开关
    expect(find.text('启动问候语'), findsOneWidget);
    await tester.tap(find.text('启动问候语'));
    await _pumpFrames(tester, 4);
    expect(settings.values['greetings'], 'on');
    await tester.tap(find.text('启动问候语'));
    await _pumpFrames(tester, 4);
    expect(settings.values['greetings'], 'off');

    // 打开音频输出设备列表并切换
    await tester.tap(find.text('音频输出设备'));
    await _pumpFrames(tester, 8);
    expect(find.text('耳机'), findsOneWidget);
    await tester.tap(find.text('耳机'));
    await _pumpFrames(tester, 8);
    expect(setDeviceCalls.last, 'dev-2');
    expect(settings.values['audioOutputDevice'], 'dev-2');
    expect(find.text('耳机'), findsOneWidget);

    // 切换失败时提示且不写入设置
    setDeviceResult = false;
    await tester.tap(find.text('音频输出设备'));
    await _pumpFrames(tester, 8);
    await tester.tap(find.textContaining('扬声器'));
    await _pumpFrames(tester, 8);
    expect(find.text('切换音频输出设备失败'), findsOneWidget);
    expect(settings.values['audioOutputDevice'], 'dev-2');

    settings.values['audioOutputDevice'] = 'default';
    Get.delete<AudioOutputService>(force: true);
    Get.closeAllSnackbars();
    await _pumpFrames(tester, 20);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端隐藏没有任何可见设置项的分组 Tab', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Get.delete<SettingsController>(force: true);
    Get.put<SettingsController>(_MobileSettingsController());

    await tester.pumpWidget(
      const GetMaterialApp(locale: Locale('zh', 'CN'), home: SettingsPage()),
    );
    await _pumpFrames(tester, 8);

    expect(find.text('系统'), findsNothing);
    expect(find.text('界面'), findsWidgets);
    expect(find.text('声音'), findsWidgets);
    expect(find.text('歌词'), findsWidgets);

    await tester.tap(find.text('歌词').first);
    await _pumpFrames(tester, 8);
    expect(find.text('歌词翻译'), findsOneWidget);
    // 等待启动问候语延迟定时器完成，避免测试结束时仍有挂起定时器
    await tester.pump(const Duration(milliseconds: 1600));
    expect(tester.takeException(), isNull);
  });
}

class _MobileSettingsController extends SettingsController {
  @override
  bool isItemVisible(SettingItem item) {
    if (item.availability == SettingAvailability.desktop ||
        item.availability == SettingAvailability.darwin ||
        item.availability == SettingAvailability.appUpdate) {
      return false;
    }
    return super.isItemVisible(item);
  }
}

class _CounterTab extends StatefulWidget {
  const _CounterTab();

  @override
  State<_CounterTab> createState() => _CounterTabState();
}

class _CounterTabState extends State<_CounterTab> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => setState(() => _count++),
      child: Text('count:$_count'),
    );
  }
}
