import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:system_tray/system_tray.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/tray_menu_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;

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
  final List<Worker> _musicWorkers = [];
  bool _customTrayMenu = false;
  bool _refreshingTrayMenu = false;

  /// 是否最小化到托盘（点击关闭按钮时隐藏而非退出）
  bool _minimizeToTray = true;

  /// Windows 启动时最小化需等待首帧显示后再执行
  bool _startMinimizedPending = false;

  /// 托盘图标：Windows 使用多尺寸 ico，macOS / Linux 使用 png
  String get _trayIconPath => defaultTargetPlatform == TargetPlatform.windows
      ? 'assets/app_icon.ico'
      : 'assets/tray_icon.png';

  /// 初始化窗口样式与托盘。必须在 runApp 之前调用。
  Future<void> init({
    required bool minimizeToTray,
    required bool customTrayMenu,
    bool startMinimized = false,
  }) async {
    if (!isDesktop) return;

    await windowManager.ensureInitialized();

    if (!_windowListenerAdded) {
      windowManager.addListener(this);
      _windowListenerAdded = true;
    }

    _minimizeToTray = minimizeToTray;
    _customTrayMenu = customTrayMenu;
    // 三端桌面统一拦截关闭事件，由 onWindowClose 决定隐藏到托盘还是退出
    await windowManager.setPreventClose(true);

    if (defaultTargetPlatform == TargetPlatform.windows) {
      const options = WindowOptions(
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await windowManager.waitUntilReadyToShow(options, () {});
      // 在首次 show 前居中，避免 Runner 默认创建的 (10, 10) 左上角位置
      await _centerWindow();
      await windowManager.show();
      await windowManager.focus();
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

    // 启动时最小化：托盘可用时直接隐藏到托盘，否则最小化窗口
    if (startMinimized) {
      if (defaultTargetPlatform == TargetPlatform.windows) {
        // Windows Runner 会在首帧后调用 Show()，需延迟到首帧显示后再最小化
        _startMinimizedPending = true;
      } else {
        await _applyStartMinimized();
      }
    }

    // 托盘菜单样式 / 关闭行为变化时实时生效
    final settings = Get.find<SettingsController>();
    _settingsWorker?.dispose();
    _settingsWorker = ever(settings.values, (_) {
      final trayStyle = settings.values['customTrayMenu'] ?? 'native';
      _customTrayMenu = trayStyle == 'custom';
      unawaited(_setupTray(customTrayMenu: _customTrayMenu));
      _minimizeToTray = settings.values['minimizeToTray'] == 'on';
    });
  }

  /// 将主窗口移动到当前显示器可见区域中央（Windows 启动时以鼠标所在显示器为准，
  /// 失败不影响启动）
  Future<void> _centerWindow() async {
    try {
      await windowManager.center();
    } catch (e) {
      debugPrint('窗口居中失败: $e');
    }
  }

  /// 绑定播放状态监听，实时刷新原生托盘菜单中的歌曲信息与播放/暂停文案。
  /// 需在 runApp 后（MusicController 已注册）调用。
  Future<void> attachPlaybackListeners() async {
    if (!isDesktop) return;
    if (!Get.isRegistered<MusicController>()) return;
    final music = Get.find<MusicController>();
    for (final worker in _musicWorkers) {
      worker.dispose();
    }
    _musicWorkers
      ..clear()
      ..add(
        ever(music.audioService.currentSong, (_) => unawaited(_refreshTrayMenu())),
      )
      ..add(
        ever(music.audioService.audioState, (_) => unawaited(_refreshTrayMenu())),
      );
    await _refreshTrayMenu();
  }

  /// 首帧显示后应用「启动时最小化」（Windows 调用）
  Future<void> applyStartMinimizedIfNeeded() async {
    if (!_startMinimizedPending) return;
    _startMinimizedPending = false;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await _applyStartMinimized();
  }

  Future<void> _applyStartMinimized() async {
    try {
      if (_trayReady) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.minimize();
      }
    } catch (e) {
      debugPrint('启动时最小化失败: $e');
    }
  }

  /// 释放监听与设置订阅（应用退出或测试清理时调用）
  Future<void> dispose() async {
    _startMinimizedPending = false;
    _settingsWorker?.dispose();
    _settingsWorker = null;
    for (final worker in _musicWorkers) {
      worker.dispose();
    }
    _musicWorkers.clear();
    if (_windowListenerAdded) {
      windowManager.removeListener(this);
      _windowListenerAdded = false;
    }
    _trayReady = false;
    _minimizeToTray = true;
  }

  // ==================== 托盘 ====================

  Future<bool> _setupTray({required bool customTrayMenu}) async {
    _customTrayMenu = customTrayMenu;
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
            if (_customTrayMenu && Get.isRegistered<TrayMenuService>()) {
              unawaited(Get.find<TrayMenuService>().toggle());
            } else {
              _systemTray.popUpContextMenu();
            }
          }
        });
        _trayReady = true;
      }
      await _systemTray.setContextMenu(_buildTrayMenu(customTrayMenu));
      await _systemTray.setToolTip(_buildTrayTooltip());
      return _trayReady;
    } catch (e) {
      debugPrint('⚠️ 系统托盘初始化失败: $e');
      return false;
    }
  }

  MusicController? get _musicController {
    if (!Get.isRegistered<MusicController>()) return null;
    try {
      return Get.find<MusicController>();
    } catch (_) {
      return null;
    }
  }

  SettingsController? get _settingsController {
    if (!Get.isRegistered<SettingsController>()) return null;
    try {
      return Get.find<SettingsController>();
    } catch (_) {
      return null;
    }
  }

  SongItemStruct? get _currentSong => _musicController?.currentSong;

  bool get _isPlaying => _musicController?.isPlaying ?? false;

  String _buildTrayTooltip() {
    final song = _currentSong;
    if (song == null || song.name.isEmpty) return '酷狗音乐'.tr;
    final author = song.author.isEmpty ? '' : ' - ${song.author}';
    return '${'正在播放'.tr}: ${song.name}$author';
  }

  Future<void> _refreshTrayMenu() async {
    if (!_trayReady || _refreshingTrayMenu) return;
    _refreshingTrayMenu = true;
    try {
      await _systemTray.setContextMenu(_buildTrayMenu(_customTrayMenu));
      await _systemTray.setToolTip(_buildTrayTooltip());
    } catch (e) {
      debugPrint('刷新托盘菜单失败: $e');
    } finally {
      _refreshingTrayMenu = false;
    }
  }

  Future<void> _withMusic(
    Future<void> Function(MusicController music) action,
  ) async {
    final music = _musicController;
    if (music == null) return;
    try {
      await action(music);
    } catch (e) {
      debugPrint('托盘菜单执行播放操作失败: $e');
    }
    await _refreshTrayMenu();
  }

  void _toggleSetting(String key) {
    final settings = _settingsController;
    if (settings == null) return;
    final next = settings.values[key] == 'on' ? 'off' : 'on';
    settings.setValue(key, next);
    unawaited(_refreshTrayMenu());
  }

  List<MenuItemBase> _buildTrayMenu(bool customTrayMenu) {
    final song = _currentSong;
    final settings = _settingsController;
    final desktopLyricsOn = settings?.values['desktopLyrics'] == 'on';
    final desktopLyricsLocked =
        settings?.values['desktopLyricsLocked'] == 'on';
    final miniPlayerOn = settings?.values['miniPlayer'] == 'on';
    final nowPlaying = song == null || song.name.isEmpty
        ? '未在播放'.tr
        : '${'正在播放'.tr}: ${song.name}${song.author.isEmpty ? '' : ' - ${song.author}'}';
    return <MenuItemBase>[
      MenuItem(label: nowPlaying, enabled: false),
      MenuSeparator(),
      MenuItem(label: '显示/隐藏主窗口'.tr, onClicked: toggleMainWindow),
      MenuSeparator(),
      MenuItem(
        label: 'previousTrack'.tr,
        onClicked: () => _withMusic((music) => music.previousSong()),
      ),
      MenuItem(
        label: _isPlaying ? '暂停'.tr : '播放'.tr,
        onClicked: () => _withMusic((music) => music.togglePlayPause()),
      ),
      MenuItem(
        label: 'nextTrack'.tr,
        onClicked: () => _withMusic((music) => music.nextSong()),
      ),
      MenuSeparator(),
      MenuItem(
        label:
            '${'桌面歌词'.tr}（${desktopLyricsOn ? '已开启'.tr : '已关闭'.tr}）',
        onClicked: () => _toggleSetting('desktopLyrics'),
      ),
      MenuItem(
        label:
            '${'锁定桌面歌词位置'.tr}（${desktopLyricsLocked ? '已锁定'.tr : '未锁定'.tr}）',
        onClicked: () => _toggleSetting('desktopLyricsLocked'),
      ),
      MenuItem(
        label:
            '${'小屏播放器'.tr}（${miniPlayerOn ? '已开启'.tr : '已关闭'.tr}）',
        onClicked: () => _toggleSetting('miniPlayer'),
      ),
      MenuSeparator(),
      MenuItem(label: 'exitApp'.tr, onClicked: exitApp),
    ];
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

  /// 显示/隐藏主窗口（全局快捷键使用）
  Future<void> toggleMainWindow() async {
    if (!isDesktop) return;
    try {
      final visible = await windowManager.isVisible();
      final minimized = await windowManager.isMinimized();
      if (visible && !minimized) {
        await windowManager.hide();
      } else {
        await _showMainWindow();
      }
    } catch (_) {
      await _showMainWindow();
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
