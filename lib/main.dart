import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/login/register_dev.dart';
import 'package:ku_gou_music/config/config.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/views/home/mobile/layout.dart';
import 'package:ku_gou_music/views/home/pc/router/config.dart' as router_config;
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';
import 'package:layout/layout.dart';
import 'bindings/music_binding.dart';
import 'i18n/app_translations.dart';
import 'services/window_service.dart';
import 'widgets/desktop_title_bar.dart';
import 'views/home/pc/layout/layout.dart';
import 'store/user.dart';
import 'utils/layout.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'services/app_log_service.dart';
import 'services/app_update_service.dart';
import 'services/audio_output_service.dart';
import 'services/audio_service.dart';
import 'services/desktop_lyrics_protocol.dart';
import 'services/global_shortcut_service.dart';
import 'services/mini_player_protocol.dart';
import 'services/song_cache_service.dart';
import 'services/system_settings_service.dart';
import 'services/tray_menu_protocol.dart';
import 'services/tray_menu_service.dart';
import 'views/desktop_lyrics/desktop_lyrics_window.dart';
import 'views/mini_player/mini_player_window.dart';
import 'views/settings/update_dialog.dart';
import 'views/tray_menu/tray_menu_window.dart';

class DesktopScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  };
}

/// 移动端系统栏透明化：让侧栏背景自然延伸到状态栏/导航栏底下，
/// 避免 Android 横屏平板出现一条纯黑的状态栏边条；图标明暗跟随主题。
void _applyMobileSystemUi(SettingsController settings) {
  if (defaultTargetPlatform != TargetPlatform.android &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    return;
  }
  final brightness = settings.themeMode == ThemeMode.dark
      ? Brightness.dark
      : settings.themeMode == ThemeMode.light
          ? Brightness.light
          : WidgetsBinding.instance.platformDispatcher.platformBrightness;
  final dark = brightness == Brightness.dark;
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // 桌面歌词子窗口：独立 Flutter 引擎入口，只运行歌词窗口
  if (args.isNotEmpty &&
      args.first == 'multi_window' &&
      args.length >= 3 &&
      args[2] == DesktopLyricsProtocol.windowArguments) {
    await runDesktopLyricsWindow();
    return;
  }

  // 小屏播放器子窗口：独立 Flutter 引擎入口，只运行紧凑播放条
  if (args.isNotEmpty &&
      args.first == 'multi_window' &&
      args.length >= 3 &&
      args[2] == MiniPlayerProtocol.windowArguments) {
    await runMiniPlayerWindow();
    return;
  }

  // 高级托盘菜单子窗口：独立 Flutter 引擎入口，只运行托盘弹出菜单
  if (args.isNotEmpty &&
      args.first == 'multi_window' &&
      args.length >= 3 &&
      args[2] == TrayMenuProtocol.windowArguments) {
    await runTrayMenuWindow();
    return;
  }

  // 运行日志：接管 debugPrint / FlutterError，供设置页打开目录与脱敏导出
  await AppLogService.init();

  // video_player 官方插件不支持 Windows 桌面，仅 Windows 接入 media_kit 后端
  // Android / iOS / macOS 使用 video_player 官方实现（无需 libmpv.so，
  // 否则会在 runApp 前因缺少 media_kit 原生库导致启动中断、卡在首屏）
  VideoPlayerMediaKit.ensureInitialized(windows: true);

  // 1. 初始化后台播放 (必须在 runApp 之前)
  await JustAudioBackground.init(
    androidNotificationChannelId: 'cn.tia.ku_gou_music.channel.audio',
    androidNotificationChannelName: 'Music Playback',
    androidNotificationOngoing: true, // 通知栏是否常驻
    androidStopForegroundOnPause: true, // 暂停时是否停止前台服务(省电)
    // 可选：预加载下一首
    preloadArtwork: false,
    // 可选：通知栏图标 (Android 必须提供一个单色图标，否则可能崩溃或不显示)
    // androidNotificationIcon: 'mipmap/ic_launcher',
  );

  await GetStorage.init();
  await GetStorage.init(SettingsController.boxName);
  await GetStorage.init('lyric_cache');
  await GetStorage.init(AppUpdateService.boxName);

  // 注册翻译（托盘菜单在 runApp 前构建也需要 .tr）
  // JSON 词典覆盖基础词典；zh_CN 无词典，key 即中文原文
  Get.addTranslations(await loadAppTranslations());

  // 语言设置：空值跟随系统语言
  final settingsBox = GetStorage(SettingsController.boxName);
  final appLocale = SettingsController.localeFromLanguage(
    settingsBox.read<String>('language') ?? '',
  );

  // 桌面窗口与托盘（隐藏原生标题栏 + 自定义窗口栏 / 最小化到托盘 / 托盘菜单）
  // SettingsController 需先注册（WindowService 内监听设置变化）
  Get.put(SettingsController());
  _applyMobileSystemUi(Get.find<SettingsController>());
  // 应用更新服务：读取当前版本/平台能力，供设置页检查更新与启动延迟自动检查
  final updateService = Get.put(AppUpdateService());
  await updateService.init();
  await WindowService.instance.init(
    minimizeToTray:
        (settingsBox.read<String>('minimizeToTray') ?? 'on') == 'on',
    customTrayMenu:
        (settingsBox.read<String>('customTrayMenu') ?? 'native') == 'custom',
    startMinimized:
        (settingsBox.read<String>('startMinimized') ?? 'off') == 'on',
  );

  // 初始化歌曲缓存服务（必须在 runApp 之前，AudioService 依赖它）
  await Get.putAsync<SongCacheService>(() => SongCacheService().init());
  userInstance.init();
  // 恢复上次关闭前的播放队列（当前歌曲资源后台准备，不自动播放）
  Get.put(AudioService());
  unawaited(Get.find<AudioService>().restoreSavedQueue());
  if (userInstance.dfid.isEmpty) {
    registerDevice()
        .then((result) {
          userInstance.setDfid(result['body']['data']['dfid'] ?? '-');
        })
        .catchError((error) {
          debugPrint('Device registration failed: $error');
        });
  }
  runApp(MyApp(appLocale: appLocale));

  // 引擎启动后插件才完成注册，首帧后再初始化音频输出设备与系统服务
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(WindowService.instance.applyStartMinimizedIfNeeded());
    if (!Get.isRegistered<AudioOutputService>()) {
      Get.put(AudioOutputService());
    }
    if (WindowService.isDesktop) {
      if (!Get.isRegistered<SystemSettingsService>()) {
        Get.put(SystemSettingsService());
      }
      if (!Get.isRegistered<GlobalShortcutService>()) {
        Get.put(GlobalShortcutService());
      }
      if (!Get.isRegistered<TrayMenuService>()) {
        Get.put(TrayMenuService());
      }
      unawaited(WindowService.instance.attachPlaybackListeners());
    }
    _scheduleAutoUpdateCheck();
  });
}

/// 启动后延迟自动检查更新；仅在 release 构建、设置开启且未被忽略时弹出更新弹窗
void _scheduleAutoUpdateCheck() {
  Future<void>.delayed(const Duration(seconds: 4), () async {
    try {
      final service = Get.find<AppUpdateService>();
      // 上次桌面端更新失败（助手已回滚并重启旧版）时提示用户，本次不再消耗检查节流
      final failure = await service.consumeUpdateFailure();
      if (failure != null) {
        debugPrint('[Update] previous update failed: $failure');
        Get.snackbar(
          '更新未完成'.tr,
          '上次更新未能完成，已恢复原版本，请前往发布页手动下载'.tr,
          duration: const Duration(seconds: 6),
        );
        return;
      }
      // 已有弹窗时不发起自动检查，避免白白写入 lastCheckAt 消耗当天节流
      if (Get.isDialogOpen == true) return;
      if (!await service.shouldAutoPrompt()) return;
      if (Get.isDialogOpen == true) return;
      await showUpdateDialog(service: service, manual: false);
    } catch (e) {
      debugPrint('[Update] auto check failed: $e');
    }
  });
}

class MyApp extends StatelessWidget {
  final Locale? appLocale;

  const MyApp({super.key, this.appLocale});

  ThemeData _buildTheme(SettingsController settings, Brightness brightness) {
    final primary = settings.primaryColor;
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: brightness,
      ).copyWith(primary: primary),
      fontFamily: settings.fontFamily,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();

    return Layout(
      child: Obx(
        // 读取主题相关 obs，主题切换时整体重建
        () {
          settings.values['theme'];
          settings.values['themeColor'];
          settings.values['font'];
          settings.values['highDpi'];
          settings.values['dpiScale'];
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _applyMobileSystemUi(settings);
          });
          return GetMaterialApp(
            debugShowCheckedModeBanner: false,
            scrollBehavior: DesktopScrollBehavior(),
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            fallbackLocale: const Locale('zh', 'CN'),
            supportedLocales: const [
              Locale('zh', 'CN'),
              Locale('zh', 'TW'),
              Locale('en', 'US'),
            ],
            locale: appLocale, // null 时跟随系统语言
            themeMode: settings.themeMode,
            theme: _buildTheme(settings, Brightness.light),
            darkTheme: _buildTheme(settings, Brightness.dark),
            initialBinding: MusicBinding(),
            // 桌面平台统一挂载自定义窗口标题栏（拖拽 + 窗口按钮 + 侧栏折叠按钮）
            builder: (context, child) {
              final content = child ?? const SizedBox.shrink();
              if (!WindowService.isDesktop) return content;
              Widget wrapped = DesktopWindowFrame(child: content);
              // 适配高 DPI：按设置中的缩放系数对整个界面做实时缩放
              final highDpi = settings.values['highDpi'] == 'on';
              final rawScale = double.tryParse(
                settings.values['dpiScale']?.toString() ?? '',
              );
              final scale = highDpi
                  ? (rawScale ?? 1.0).clamp(0.5, 2.0).toDouble()
                  : 1.0;
              if (scale != 1.0) {
                final mq = MediaQuery.of(context);
                final scaledSize = Size(
                  mq.size.width / scale,
                  mq.size.height / scale,
                );
                wrapped = ClipRect(
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: scaledSize.width,
                        height: scaledSize.height,
                        child: MediaQuery(
                          data: mq.copyWith(
                            size: scaledSize,
                            devicePixelRatio: mq.devicePixelRatio * scale,
                          ),
                          child: wrapped,
                        ),
                      ),
                    ),
                  ),
                );
              }
              return wrapped;
            },
            // 在 MaterialApp 内读取 MediaQuery，窗口缩放/旋转时可正确重建壳层
            // 手机横屏、平板竖屏使用移动壳层；桌面与平板横屏使用 PC 壳层
            home: Builder(
              builder: (context) {
                return AppLayout.useMobileShell(context)
                    ? const MobileLayoutPage()
                    : const HomePage();
              },
            ),
            navigatorObservers: [
              routeObserver,
              DesktopWindowRouteObserver(),
              ShellOverlayRouteObserver(),
            ],
            routes: router_config.appRoutes,
          );
        },
      ),
    );
  }
}
