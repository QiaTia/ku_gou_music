import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/request/request.dart' as api;
import 'package:ku_gou_music/views/login/login_page.dart';
import 'package:ku_gou_music/views/login/password_login.dart';
import 'package:ku_gou_music/views/login/qr_login.dart';

class _FakeLoginHttpAdapter implements HttpClientAdapter {
  static const String _pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
      '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = options.path.contains('/v2/qrcode')
        ? '{"status":1,"data":{"qrcode":"mock-qr","qrcode_img":"data:image/png;base64,$_pngBase64"}}'
        : '{"status":1,"data":{"status":1}}';
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _pumpFrames(WidgetTester tester, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late HttpClientAdapter originalAdapter;

  setUpAll(() {
    originalAdapter = api.dio.httpClientAdapter;
    api.dio.httpClientAdapter = _FakeLoginHttpAdapter();
  });

  tearDownAll(() {
    api.dio.httpClientAdapter = originalAdapter;
  });

  setUp(() {
    Get.reset();
  });

  tearDown(() {
    Get.reset();
  });

  Widget buildApp({bool dark = false}) {
    return GetMaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF5E8A),
          brightness: dark ? Brightness.dark : Brightness.light,
        ),
      ),
      home: const LoginPage(),
    );
  }

  testWidgets('宽屏双栏登录页展示品牌区、密码表单校验与扫码切换', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('让好音乐陪伴每一刻'), findsOneWidget);
    expect(find.byType(PasswordLogin), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // 切换密码可见性
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await _pumpFrames(tester, 3);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).obscureText,
      isFalse,
    );

    // 空账号密码点击登录给出提示
    await tester.tap(find.widgetWithText(FilledButton, '登录'));
    await _pumpFrames(tester, 5);
    expect(find.text('请输入账号和密码'), findsOneWidget);
    // 等待 Snackbar 展示与 GetQueue 间隔定时器结束
    await tester.pump(const Duration(milliseconds: 3500));
    await _pumpFrames(tester, 10);

    // 切换到扫码登录
    await tester.tap(find.byKey(const ValueKey('loginTabQr')));
    await _pumpFrames(tester, 12);
    expect(find.byType(QrLogin), findsOneWidget);
    expect(find.text('使用酷狗音乐 App 扫码'), findsOneWidget);

    // 切回密码登录，确保扫码轮询定时器销毁
    await tester.tap(find.byKey(const ValueKey('loginTabPassword')));
    await _pumpFrames(tester, 10);
    expect(find.byType(QrLogin), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端深色模式单卡片无溢出，切换扫码正常', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp(dark: true));
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('让好音乐陪伴每一刻'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('loginTabQr')));
    await _pumpFrames(tester, 12);
    expect(find.text('使用酷狗音乐 App 扫码'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('loginTabPassword')));
    await _pumpFrames(tester, 10);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄桌面窗口 800x600 回退单卡片布局且品牌名唯一', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.byType(PasswordLogin), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
  });
}
