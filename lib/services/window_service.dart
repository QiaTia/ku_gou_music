import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:system_tray/system_tray.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';

/// 桌面窗口与系统托盘服务：
/// - Windows / macOS / Linux 统一隐藏原生标题栏；
///   macOS 保留原生红黄绿三按钮，Windows / Linux 隐藏原生按钮并整栏 Flutter 自绘
/// - 关闭窗口时拦截退出并隐藏到托盘（可在设置中关闭），保持后台播放不中断
class WindowService with WindowListener {
  WindowService._();

  static final WindowService instance = WindowService._();

  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// 当前桌面窗口是否处于全屏（静态字段不会触发托盘实例化）。
  static final ValueNotifier<bool> fullScreenNotifier = ValueNotifier<bool>(
    false,
  );

  bool _windowListenerAdded = false;
  final SystemTray _systemTray = SystemTray();
  bool _trayReady = false;
  Worker? _settingsWorker;

  /// 是否最小化到托盘（点击关闭按钮时隐藏而非退出）
  bool _minimizeToTray = true;

  /// 托盘图标：Windows 使用多尺寸 ico，macOS / Linux 使用 png
  String get _trayIconPath => defaultTargetPlatform == TargetPlatform.windows
      ? 'assets/app_icon.ico'
      : 'assets/tray_icon.png';

  /// 初始化窗口样式与托盘。必须在 runApp 之前调用。
  Future<void> init({
    required bool minimizeToTray,
    required bool customTrayMenu,
  }) async {
    if (!isDesktop) return;

    await windowManager.ensureInitialized();

    if (!_windowListenerAdded) {
      windowManager.addListener(this);
      _windowListenerAdded = true;
    }

    _minimizeToTray = minimizeToTray;
    // 三端桌面统一拦截关闭事件，由 onWindowClose 决定隐藏到托盘还是退出
    await windowManager.setPreventClose(true);

    if (defaultTargetPlatform == TargetPlatform.windows) {
      const options = WindowOptions(
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        await windowManager.show();
        await windowManager.focus();
      });
    } else {
      // macOS / Linux 窗口已由 Runner 显示，直接切换为隐藏标题栏。
      // macOS 显示系统原生红黄绿按钮（windowButtonVisibility: true），
      // Linux 与 Windows 一致隐藏原生按钮并使用自绘三圆按钮。
      final isMac = defaultTargetPlatform == TargetPlatform.macOS;
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: isMac,
      );
    }

    await _setupTray(customTrayMenu: customTrayMenu);

    // 托盘菜单样式 / 关闭行为变化时实时生效
    final settings = Get.find<SettingsController>();
    _settingsWorker?.dispose();
    _settingsWorker = ever(settings.values, (_) {
      final trayStyle = settings.values['customTrayMenu'] ?? 'native';
      _setupTray(customTrayMenu: trayStyle == 'custom');
      _minimizeToTray = settings.values['minimizeToTray'] == 'on';
    });
  }

  /// 释放监听与设置订阅（应用退出或测试清理时调用）
  Future<void> dispose() async {
    _settingsWorker?.dispose();
    _settingsWorker = null;
    if (_windowListenerAdded) {
      windowManager.removeListener(this);
      _windowListenerAdded = false;
    }
    _trayReady = false;
    _minimizeToTray = true;
  }

  // ==================== 托盘 ====================

  Future<bool> _setupTray({required bool customTrayMenu}) async {
    try {
      if (!_trayReady) {
        final ok = await _systemTray.initSystemTray(
          // macOS 菜单栏仅显示图标，避免标题文本占用菜单栏空间
          title: defaultTargetPlatform == TargetPlatform.macOS
              ? ''
              : 'KugouMusic',
          iconPath: _trayIconPath,
          toolTip: '酷狗音乐'.tr,
        );
        if (!ok) return false;
        _systemTray.registerSystemTrayEventHandler((eventName) {
          if (eventName == 'leftMouseUp') {
            // 左键单击：唤起主界面
            _showMainWindow();
          } else if (eventName == 'rightMouseUp') {
            _systemTray.popUpContextMenu();
          }
        });
        _trayReady = true;
      }
      await _systemTray.setContextMenu(_buildTrayMenu(customTrayMenu));
      return _trayReady;
    } catch (e) {
      debugPrint('⚠️ 系统托盘初始化失败: $e');
      return false;
    }
  }

  List<MenuItemBase> _buildTrayMenu(bool customTrayMenu) {
    final items = <MenuItemBase>[
      MenuItem(label: 'showMainWindow'.tr, onClicked: _showMainWindow),
    ];
    if (customTrayMenu) {
      // 高级菜单：带播放控制（runApp 前 MusicController 未注册时点击不生效）
      items.addAll([
        MenuSeparator(),
        MenuItem(
          label: 'playPause'.tr,
          onClicked: () async {
            try {
              await Get.find<MusicController>().togglePlayPause();
            } catch (_) {}
          },
        ),
        MenuItem(
          label: 'previousTrack'.tr,
          onClicked: () async {
            try {
              await Get.find<MusicController>().previousSong();
            } catch (_) {}
          },
        ),
        MenuItem(
          label: 'nextTrack'.tr,
          onClicked: () async {
            try {
              await Get.find<MusicController>().nextSong();
            } catch (_) {}
          },
        ),
      ]);
    }
    items.addAll([
      MenuSeparator(),
      MenuItem(label: 'exitApp'.tr, onClicked: exitApp),
    ]);
    return items;
  }

  Future<void> _showMainWindow() async {
    try {
      await windowManager.show();
      if (await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.focus();
    } catch (e) {
      debugPrint('显示主窗口失败: $e');
    }
  }

  // ==================== 全屏 ====================

  Future<bool> setFullScreen(bool fullScreen) async {
    if (!isDesktop) return false;
    try {
      await windowManager.setFullScreen(fullScreen);
      fullScreenNotifier.value = fullScreen;
      return true;
    } catch (e) {
      debugPrint('Failed to set window full screen: $e');
      return false;
    }
  }

  Future<bool> toggleFullScreen() => setFullScreen(!fullScreenNotifier.value);

  @override
  void onWindowEnterFullScreen() {
    fullScreenNotifier.value = true;
  }

  @override
  void onWindowLeaveFullScreen() {
    fullScreenNotifier.value = false;
  }

  /// 退出应用（托盘图标随进程退出自动消失）
  Future<void> exitApp() async {
    await windowManager.destroy();
  }

  // ==================== 窗口事件 ====================

  @override
  void onWindowClose() async {
    // 三端桌面均开启了 preventClose，由这里决定隐藏到托盘还是退出
    if (_minimizeToTray) {
      if (_trayReady) {
        // 隐藏到托盘，播放不中断
        await windowManager.hide();
      } else {
        // 托盘不可用时退化为最小化，保证窗口可恢复且后台播放继续
        await windowManager.minimize();
      }
    } else {
      await exitApp();
    }
  }
}
