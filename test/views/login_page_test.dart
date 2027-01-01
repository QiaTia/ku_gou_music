import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as api;
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/login/login_page.dart';
import 'package:ku_gou_music/views/login/password_login.dart';
import 'package:ku_gou_music/views/login/phone_login.dart';
import 'package:ku_gou_music/views/login/qr_login.dart';

class _FakeLoginHttpAdapter implements HttpClientAdapter {
  static const String _pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk'
      '+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

  String captchaResponse = '{"status":1,"data":{"count":8}}';
  String verifyCodeResponse = '{"status":1,"data":{"status":1}}';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    String body;
    if (path.contains('/v2/qrcode')) {
      body =
          '{"status":1,"data":{"qrcode":"mock-qr","qrcode_img":"data:image/png;base64,$_pngBase64"}}';
    } else if (path.contains('/v7/send_mobile_code')) {
      body = captchaResponse;
    } else if (path.contains('/v7/login_by_verifycode')) {
      body = verifyCodeResponse;
    } else {
      body = '{"status":1,"data":{"status":1}}';
    }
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

class _LoginLauncher extends StatelessWidget {
  const _LoginLauncher();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const ValueKey('openLogin'),
          onPressed: () => Get.to(() => const LoginPage()),
          child: const Text('open login'),
        ),
      ),
    );
  }
}

Future<void> _pumpFrames(WidgetTester tester, [int frames = 10]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeLoginHttpAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_login_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    await GetStorage.init();
    originalAdapter = api.dio.httpClientAdapter;
  });

  tearDownAll(() {
    api.dio.httpClientAdapter = originalAdapter;
  });

  setUp(() {
    Get.reset();
    userInstance.clearUser();
    adapter = _FakeLoginHttpAdapter();
    api.dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    userInstance.clearUser();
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

  testWidgets('宽屏双栏登录页展示三种登录方式、手机号表单校验、多账号选择与切换', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('让好音乐陪伴每一刻'), findsOneWidget);
    // 默认手机号验证码登录，三种登录方式 Tab 均存在
    expect(find.byType(PhoneLogin), findsOneWidget);
    expect(find.byKey(const ValueKey('loginTabPhone')), findsOneWidget);
    expect(find.byKey(const ValueKey('loginTabPassword')), findsOneWidget);
    expect(find.byKey(const ValueKey('loginTabQr')), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // 空手机号与验证码点击登录给出校验错误
    await tester.tap(find.byKey(const ValueKey('loginPhoneSubmitButton')));
    await _pumpFrames(tester, 5);
    expect(find.text('请输入手机号码'), findsOneWidget);
    // 验证码输入框占位符与空校验文案一致，因此存在两处「请输入验证码」
    expect(find.text('请输入验证码'), findsNWidgets(2));

    // 手机号格式错误
    await tester.enterText(find.byType(TextField).first, '123');
    await _pumpFrames(tester, 2);
    await tester.tap(find.byKey(const ValueKey('loginSendCodeButton')));
    await _pumpFrames(tester, 5);
    expect(find.text('手机号格式错误'), findsOneWidget);

    // 发送验证码成功并开始倒计时
    await tester.enterText(find.byType(TextField).first, '13800138000');
    await _pumpFrames(tester, 3);
    await tester.tap(find.byKey(const ValueKey('loginSendCodeButton')));
    await _pumpFrames(tester, 8);
    expect(find.text('验证码已发送'), findsOneWidget);
    expect(find.text('60s'), findsOneWidget);
    // 等待 Snackbar 展示、关闭动画与 GetQueue 间隔定时器结束
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pump(const Duration(seconds: 2));
    await _pumpFrames(tester, 8);

    // 同一手机号绑定多个账号：登录失败时展示账号选择列表
    adapter.verifyCodeResponse =
        '{"status":0,"data":{"info_list":['
        '{"userid":1001,"nickname":"测试账号","pic":"","p_grade":5},'
        '{"userid":1002,"nickname":"","pic":"","p_grade":2}'
        ']}}';
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.byKey(const ValueKey('loginPhoneSubmitButton')));
    await _pumpFrames(tester, 8);
    expect(find.text('该手机绑定多个账号，请选择要登录的账号'), findsOneWidget);
    expect(find.text('测试账号'), findsOneWidget);
    expect(find.text('未命名用户'), findsOneWidget);
    expect(find.text('Lv 5'), findsOneWidget);

    // 返回登录表单
    await tester.tap(find.byKey(const ValueKey('loginBackToFormButton')));
    await _pumpFrames(tester, 5);
    expect(find.text('该手机绑定多个账号，请选择要登录的账号'), findsNothing);
    expect(find.byType(TextField), findsNWidgets(2));

    // 切换到密码登录
    await tester.tap(find.byKey(const ValueKey('loginTabPassword')));
    await _pumpFrames(tester, 10);
    expect(find.byType(PasswordLogin), findsOneWidget);
    expect(find.byType(PhoneLogin), findsNothing);
    expect(find.byType(TextField), findsNWidgets(2));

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
    // 等待 Snackbar 展示、关闭动画与 GetQueue 间隔定时器结束
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pump(const Duration(seconds: 2));
    await _pumpFrames(tester, 10);

    // 切换到扫码登录
    await tester.tap(find.byKey(const ValueKey('loginTabQr')));
    await _pumpFrames(tester, 12);
    expect(find.byType(QrLogin), findsOneWidget);
    expect(find.text('使用酷狗音乐 App 扫码'), findsOneWidget);

    // 切回手机号登录，确保扫码轮询定时器销毁
    await tester.tap(find.byKey(const ValueKey('loginTabPhone')));
    await _pumpFrames(tester, 10);
    expect(find.byType(QrLogin), findsNothing);
    expect(find.byType(PhoneLogin), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机号验证码登录成功写入用户态并返回上一页', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    adapter.verifyCodeResponse =
        '{"status":1,"data":{"token":"mock-token","userid":1001,'
        '"nickname":"测试用户","pic":"","t1":"mock-t1",'
        '"vip_type":0,"vip_token":""}}';

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF5E8A)),
        ),
        home: const _LoginLauncher(),
      ),
    );
    await _pumpFrames(tester);

    await tester.tap(find.byKey(const ValueKey('openLogin')));
    await _pumpFrames(tester, 12);
    expect(find.byType(LoginPage), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '13800138000');
    await tester.enterText(find.byType(TextField).last, '123456');
    await tester.tap(find.byKey(const ValueKey('loginPhoneSubmitButton')));
    await _pumpFrames(tester, 12);

    expect(userInstance.token, 'mock-token');
    expect(userInstance.userid, 1001);
    expect(userInstance.nickname, '测试用户');
    expect(find.byType(LoginPage), findsNothing);
    expect(find.text('登录成功'), findsOneWidget);

    // 等待 Snackbar 展示、关闭动画与 GetQueue 间隔定时器结束
    await tester.pump(const Duration(milliseconds: 3500));
    await tester.pump(const Duration(seconds: 2));
    await _pumpFrames(tester, 8);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端深色模式单卡片无溢出，切换三种登录方式正常', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp(dark: true));
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('让好音乐陪伴每一刻'), findsNothing);
    expect(find.byType(PhoneLogin), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('loginTabPassword')));
    await _pumpFrames(tester, 10);
    expect(find.byType(PasswordLogin), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('loginTabQr')));
    await _pumpFrames(tester, 12);
    expect(find.text('使用酷狗音乐 App 扫码'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('loginTabPhone')));
    await _pumpFrames(tester, 10);
    expect(find.byType(PhoneLogin), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机横屏 915x412 保持单卡片移动布局且无溢出', (tester) async {
    tester.view.physicalSize = const Size(915, 412);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await _pumpFrames(tester);

    // 手机横屏即使宽度 >= 860 也不使用双栏宽版
    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('让好音乐陪伴每一刻'), findsNothing);
    expect(find.byType(PhoneLogin), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
  });

  testWidgets('窄桌面窗口 800x600 回退单卡片布局且品牌名唯一', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(buildApp());
    await _pumpFrames(tester);

    expect(find.text('KuGou Music'), findsOneWidget);
    expect(find.byType(PhoneLogin), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpFrames(tester, 5);
  });
}
