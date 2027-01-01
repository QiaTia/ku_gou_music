import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/utils/layout.dart';

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  Future<BuildContext> pumpContext(
    WidgetTester tester,
    Size size,
    TargetPlatform platform,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late BuildContext captured;
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size),
        child: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return captured;
  }

  testWidgets('手机竖屏/横屏与平板竖屏使用移动壳层，手机横屏标记为 isPhoneLandscape', (tester) async {
    try {
      // 手机竖屏
      final portrait = await pumpContext(
        tester,
        const Size(390, 844),
        TargetPlatform.android,
      );
      expect(AppLayout.useMobileShell(portrait), isTrue);
      expect(AppLayout.isPhoneLandscape(portrait), isFalse);

      // 手机横屏
      final landscape = await pumpContext(
        tester,
        const Size(844, 390),
        TargetPlatform.android,
      );
      expect(AppLayout.useMobileShell(landscape), isTrue);
      expect(AppLayout.isPhoneLandscape(landscape), isTrue);
      expect(AppLayout.useWideLayout(landscape, minWidth: 800), isFalse);

      // 平板竖屏
      final tabletPortrait = await pumpContext(
        tester,
        const Size(768, 1024),
        TargetPlatform.iOS,
      );
      expect(AppLayout.useMobileShell(tabletPortrait), isTrue);
      expect(AppLayout.isPhoneLandscape(tabletPortrait), isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('平板横屏与桌面保持 PC 壳层和宽版布局', (tester) async {
    try {
      final ipad = await pumpContext(
        tester,
        const Size(1024, 768),
        TargetPlatform.iOS,
      );
      expect(AppLayout.useMobileShell(ipad), isFalse);
      expect(AppLayout.isPhoneLandscape(ipad), isFalse);
      expect(AppLayout.useWideLayout(ipad, minWidth: 800), isTrue);

      final androidTablet = await pumpContext(
        tester,
        const Size(1024, 768),
        TargetPlatform.android,
      );
      expect(AppLayout.useMobileShell(androidTablet), isFalse);
      expect(AppLayout.useWideLayout(androidTablet, minWidth: 800), isTrue);

      // 桌面端即使窗口窄高也保持 PC 壳层
      final desktop = await pumpContext(
        tester,
        const Size(800, 600),
        TargetPlatform.windows,
      );
      expect(AppLayout.useMobileShell(desktop), isFalse);
      expect(AppLayout.isPhoneLandscape(desktop), isFalse);
      expect(AppLayout.useWideLayout(desktop, minWidth: 800), isTrue);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
