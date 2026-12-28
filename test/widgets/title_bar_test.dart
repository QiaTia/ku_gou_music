import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/services/window_service.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/widgets/desktop_title_bar.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  setUpAll(() {
    // 注册 LocalRouterController
    Get.put(
      LocalRouterController(
        initialRoute: '/',
        routes: {'/': (context) => const SizedBox.shrink()},
      ),
    );
  });

  group('TitleBar Widget Tests', () {
    testWidgets('应该显示标题', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(appBar: TitleBar(title: '测试标题')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('测试标题'), findsOneWidget);
    });

    testWidgets('应该显示搜索框', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            appBar: TitleBar(searchField: TitleSearchField(hintText: '搜索')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TitleSearchField), findsOneWidget);
    });

    testWidgets('应该显示自定义actions', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            appBar: TitleBar(
              title: '测试',
              actions: [
                IconButton(onPressed: null, icon: Icon(Icons.favorite)),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.favorite), findsOneWidget);
    });

    testWidgets('没有actions时应该显示默认设置按钮', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(appBar: TitleBar(title: '测试')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    });

    testWidgets('有actions时不应该显示默认设置按钮', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            appBar: TitleBar(
              title: '测试',
              actions: [IconButton(onPressed: null, icon: Icon(Icons.edit))],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.settings_outlined), findsNothing);
      expect(find.byIcon(Icons.edit), findsOneWidget);
    });

    testWidgets('应该实现PreferredSizeWidget', (WidgetTester tester) async {
      final titleBar = TitleBar(title: '测试');
      expect(titleBar.preferredSize, isNotNull);
    });
  });

  group('TitleSearchField Widget Tests', () {
    testWidgets('应该显示提示文字', (WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(body: TitleSearchField(hintText: '搜索歌曲')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('搜索歌曲'), findsOneWidget);
    });
  });

  group('DesktopTitleBar Widget Tests', () {
    setUp(() {
      WindowService.fullScreenNotifier.value = false;
      DesktopWindowBridge.sidebarCollapsed.value = false;
      DesktopWindowBridge.sidebarVisible.value = true;
      DesktopWindowBridge.immersiveTopBar.value = false;
      DesktopWindowBridge.sidebarOnToggle = null;
    });

    tearDown(() {
      WindowService.fullScreenNotifier.value = false;
      debugDefaultTargetPlatformOverride = null;
      DesktopWindowBridge.sidebarCollapsed.value = false;
      DesktopWindowBridge.sidebarVisible.value = true;
      DesktopWindowBridge.immersiveTopBar.value = false;
      DesktopWindowBridge.sidebarOnToggle = null;
    });

    testWidgets('macOS 使用原生按钮（不自绘）且折叠按钮在右侧同行带动效', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      var toggleCount = 0;
      DesktopWindowBridge.sidebarOnToggle = () => toggleCount++;

      await tester.pumpWidget(
        MaterialApp(
          // 复现真实 MyApp.builder 挂载位置（无 Overlay 祖先），不得抛异常
          builder: (context, child) =>
              const DesktopWindowFrame(child: SizedBox.expand()),
          home: const Scaffold(body: Text('home-content')),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // macOS 不自绘三圆按钮（由系统绘制原生按钮）
      expect(find.byKey(const ValueKey('windowCloseButton')), findsNothing);
      expect(find.byKey(const ValueKey('windowMinimizeButton')), findsNothing);
      expect(find.byKey(const ValueKey('windowZoomButton')), findsNothing);

      final toggleFinder = find.byKey(const ValueKey('sidebarCollapseToggle'));
      expect(toggleFinder, findsOneWidget);
      final toggleRect = tester.getRect(toggleFinder);
      expect(toggleRect.top, greaterThanOrEqualTo(0));
      expect(toggleRect.bottom, lessThanOrEqualTo(DesktopTitleBar.barHeight));
      expect(
        toggleRect.left,
        greaterThanOrEqualTo(DesktopTitleBar.macNativeButtonInset),
      );
      expect(toggleRect.left, lessThan(100));
      expect(find.byType(DragToMoveArea), findsWidgets);

      await tester.tap(toggleFinder);
      await tester.pump(const Duration(milliseconds: 500));
      expect(toggleCount, 1);

      DesktopWindowBridge.sidebarCollapsed.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Windows 保留自绘红黄绿三圆按钮且折叠按钮在其右侧同行', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) =>
              const DesktopWindowFrame(child: SizedBox.expand()),
          home: const Scaffold(body: Text('home-content')),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final closeRect = tester.getRect(
        find.byKey(const ValueKey('windowCloseButton')),
      );
      final zoomRect = tester.getRect(
        find.byKey(const ValueKey('windowZoomButton')),
      );
      final toggleRect = tester.getRect(
        find.byKey(const ValueKey('sidebarCollapseToggle')),
      );

      expect(closeRect.left, DesktopTitleBar.trafficLightStart);
      expect(closeRect.top, greaterThanOrEqualTo(0));
      expect(closeRect.bottom, lessThanOrEqualTo(DesktopTitleBar.barHeight));
      expect(closeRect.center.dy, closeTo(toggleRect.center.dy, 0.5));
      expect(zoomRect.right, lessThan(toggleRect.left));
      expect(toggleRect.left, lessThan(100));
      expect(find.byType(DragToMoveArea), findsWidgets);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('桌面窗口进入全屏时收起自绘标题栏并在退出后恢复', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => const DesktopWindowFrame(
            child: SizedBox.expand(key: ValueKey('frameContent')),
          ),
          home: const SizedBox.shrink(),
        ),
      );
      await tester.pumpAndSettle();

      const titleBarKey = ValueKey('desktopCustomTitleBar');
      const contentKey = ValueKey('frameContent');
      expect(find.byKey(titleBarKey), findsOneWidget);
      expect(tester.getRect(find.byKey(contentKey)).top, closeTo(28, 0.5));

      WindowService.fullScreenNotifier.value = true;
      await tester.pump();
      expect(find.byKey(titleBarKey), findsNothing);
      expect(tester.getRect(find.byKey(contentKey)).top, 0);
      expect(tester.getRect(find.byKey(contentKey)).height, 600);

      WindowService.fullScreenNotifier.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(titleBarKey), findsOneWidget);
      expect(tester.getRect(find.byKey(contentKey)).top, closeTo(28, 0.5));
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('切换到未展示主侧栏的路由时隐藏折叠按钮，返回后恢复显示', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [DesktopWindowRouteObserver()],
          builder: (context, child) =>
              DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
          routes: {
            '/settings': (_) => const Scaffold(body: Text('settings-page')),
            '/player': (_) => const Scaffold(body: Text('player-page')),
          },
          home: const Scaffold(body: Text('shell-page')),
        ),
      );
      await tester.pumpAndSettle();

      final toggleFinder = find.byKey(const ValueKey('sidebarCollapseToggle'));
      expect(toggleFinder, findsOneWidget);
      expect(tester.getRect(toggleFinder).left, greaterThanOrEqualTo(80));

      Navigator.of(
        tester.element(find.text('shell-page')),
      ).pushNamed('/settings');
      await tester.pumpAndSettle();

      // 窗口栏保留，但侧栏折叠按钮平滑隐藏
      expect(
        find.byKey(const ValueKey('desktopCustomTitleBar')),
        findsOneWidget,
      );
      expect(find.text('settings-page'), findsOneWidget);
      expect(toggleFinder, findsNothing);
      expect(tester.takeException(), isNull);

      Navigator.of(tester.element(find.text('settings-page'))).pop();
      await tester.pumpAndSettle();
      expect(toggleFinder, findsOneWidget);
      expect(DesktopWindowBridge.immersiveTopBar.value, isFalse);

      // 进入播放页：折叠按钮隐藏，窗口栏切换为沉浸式透明背景
      Navigator.of(
        tester.element(find.text('shell-page')),
      ).pushNamed('/player');
      await tester.pumpAndSettle();
      expect(DesktopWindowBridge.immersiveTopBar.value, isTrue);
      expect(toggleFinder, findsNothing);
      final barContainer = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey('desktopCustomTitleBar')),
      );
      expect(
        (barContainer.decoration as BoxDecoration?)?.color,
        Colors.transparent,
      );

      Navigator.of(tester.element(find.text('player-page'))).pop();
      await tester.pumpAndSettle();
      expect(DesktopWindowBridge.immersiveTopBar.value, isFalse);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('播放页打开「更多」弹层菜单不退出沉浸，也不显示侧栏折叠按钮', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [DesktopWindowRouteObserver()],
          builder: (context, child) =>
              DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
          routes: {
            '/player': (_) => Scaffold(
              body: Center(
                child: PopupMenuButton<String>(
                  tooltip: '更多',
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'fullscreen', child: Text('全屏播放')),
                  ],
                  onSelected: (_) {},
                ),
              ),
            ),
          },
          home: const Scaffold(body: Text('shell-page')),
        ),
      );
      await tester.pumpAndSettle();

      Navigator.of(
        tester.element(find.text('shell-page')),
      ).pushNamed('/player');
      await tester.pumpAndSettle();
      expect(DesktopWindowBridge.immersiveTopBar.value, isTrue);
      expect(DesktopWindowBridge.sidebarVisible.value, isFalse);

      final toggleFinder = find.byKey(
        const ValueKey('sidebarCollapseToggle'),
      );
      expect(toggleFinder, findsNothing);

      // 打开「更多」菜单（PopupRoute）不应被误判为回到主壳层
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.text('全屏播放'), findsOneWidget);
      expect(DesktopWindowBridge.immersiveTopBar.value, isTrue);
      expect(DesktopWindowBridge.sidebarVisible.value, isFalse);
      expect(toggleFinder, findsNothing);

      final barFinder = find.byKey(const ValueKey('desktopCustomTitleBar'));
      final barContainer = tester.widget<AnimatedContainer>(barFinder);
      expect(
        (barContainer.decoration as BoxDecoration?)?.color,
        Colors.transparent,
      );

      // 关闭菜单后仍保持沉浸状态
      await tester.tap(find.text('全屏播放'));
      await tester.pumpAndSettle();
      expect(DesktopWindowBridge.immersiveTopBar.value, isTrue);
      expect(DesktopWindowBridge.sidebarVisible.value, isFalse);
      expect(toggleFinder, findsNothing);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('二级页面打开对话框不恢复侧栏折叠按钮', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [DesktopWindowRouteObserver()],
          builder: (context, child) =>
              DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
          routes: {
            '/settings': (_) => Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => const AlertDialog(content: Text('确认弹窗')),
                    ),
                    child: const Text('打开弹窗'),
                  ),
                ),
              ),
            ),
          },
          home: const Scaffold(body: Text('shell-page')),
        ),
      );
      await tester.pumpAndSettle();

      Navigator.of(
        tester.element(find.text('shell-page')),
      ).pushNamed('/settings');
      await tester.pumpAndSettle();
      expect(DesktopWindowBridge.sidebarVisible.value, isFalse);

      final toggleFinder = find.byKey(
        const ValueKey('sidebarCollapseToggle'),
      );
      expect(toggleFinder, findsNothing);

      await tester.tap(find.text('打开弹窗'));
      await tester.pumpAndSettle();
      expect(find.text('确认弹窗'), findsOneWidget);
      expect(DesktopWindowBridge.sidebarVisible.value, isFalse);
      expect(toggleFinder, findsNothing);
      expect(tester.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
