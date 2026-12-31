import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/tray_menu_protocol.dart';
import 'package:ku_gou_music/services/window_service.dart';

/// 高级托盘菜单服务（主窗口侧）。
///
/// 当设置「托盘菜单 = 高级」时，右键托盘图标不再弹出原生菜单，而是由本服务
/// 管理一个独立 Flutter 弹出窗口：展示当前歌曲封面/进度/播放控制，以及
/// 显示隐藏主窗口、桌面歌词、小屏播放器、退出等操作。
class TrayMenuService extends GetxService {
  TrayMenuService({
    SettingsController? settings,
    MusicController? music,
    bool? supported,
  }) : _supported =
           supported ??
           (!kIsWeb &&
               (Platform.isWindows || Platform.isMacOS || Platform.isLinux)),
       _injectedSettings = settings,
       _injectedMusic = music;

  final WindowMethodChannel _channel = const WindowMethodChannel(
    TrayMenuProtocol.channelName,
    mode: ChannelMode.bidirectional,
  );

  final bool _supported;
  final SettingsController? _injectedSettings;
  final MusicController? _injectedMusic;

  late final SettingsController _settings;
  late final MusicController _music;

  bool _initialized = false;
  bool _channelReady = false;
  bool _creatingWindow = false;
  bool _windowReady = false;
  bool _visible = false;
  bool _needsShow = false;
  String? _windowId;
  String _lastStateKey = '';
  final List<Worker> _workers = [];

  bool get isVisible => _visible;

  @visibleForTesting
  String? get windowId => _windowId;

  @override
  void onInit() {
    super.onInit();
    if (!_supported) return;
    try {
      _settings = _injectedSettings ?? Get.find<SettingsController>();
      _music = _injectedMusic ?? Get.find<MusicController>();
    } catch (e) {
      debugPrint('TrayMenuService dependencies unavailable: $e');
      return;
    }
    _initialized = true;

    _workers.add(ever(_settings.values, (_) => _onSettingsChanged()));
    _workers.add(ever(_music.audioService.currentSong, (_) => _pushState(force: true)));
    _workers.add(ever(_music.audioService.position, (_) => _pushState()));
    _workers.add(ever(_music.audioService.duration, (_) => _pushState()));
    _workers.add(
      ever(_music.audioService.audioState, (_) => _pushState(force: true)),
    );

    unawaited(_initChannel());
  }

  Future<void> _initChannel() async {
    if (!_supported) return;
    try {
      await _channel.setMethodCallHandler(_handleChildCall);
      _channelReady = true;
    } catch (e) {
      debugPrint('高级托盘菜单通道注册失败: $e');
    }
  }

  void _onSettingsChanged() {
    if (!_initialized) return;
    if (_settings.values['customTrayMenu'] != 'custom') {
      if (_windowId != null) {
        unawaited(hide(closeWindow: true));
      }
      return;
    }
    if (_visible) _pushState(force: true);
  }

  /// 右键托盘图标时切换高级菜单显示状态
  Future<void> toggle() async {
    if (_visible) {
      await hide();
    } else {
      await show();
    }
  }

  /// 显示高级托盘菜单
  Future<void> show() async {
    if (!_initialized || !_supported) return;
    if (_settings.values['customTrayMenu'] != 'custom') return;
    if (!_channelReady) {
      try {
        await _channel.setMethodCallHandler(_handleChildCall);
        _channelReady = true;
      } catch (e) {
        debugPrint('高级托盘菜单通道不可用: $e');
        return;
      }
    }
    if (_visible) return;
    await _ensureWindow();
    if (_windowId == null) return;
    _visible = true;
    _needsShow = true;
    _pushState(force: true);
  }

  /// 隐藏高级托盘菜单；[closeWindow] 为 true 时销毁子窗口
  Future<void> hide({bool closeWindow = false}) async {
    final id = _windowId;
    _visible = false;
    _needsShow = false;
    _lastStateKey = '';
    if (id == null) return;
    if (closeWindow) {
      _windowId = null;
      _windowReady = false;
      try {
        await _channel.invokeMethod(TrayMenuProtocol.close);
      } catch (_) {}
      try {
        await WindowController.fromWindowId(id).hide();
      } catch (_) {}
      return;
    }
    try {
      await _channel.invokeMethod(TrayMenuProtocol.hide);
    } catch (_) {}
  }

  Future<void> _ensureWindow() async {
    if (_windowId != null || _creatingWindow) return;
    _creatingWindow = true;
    try {
      final controller = await WindowController.create(
        const WindowConfiguration(
          arguments: TrayMenuProtocol.windowArguments,
          hiddenAtLaunch: true,
        ),
      );
      _windowId = controller.windowId;
      _windowReady = false;
    } catch (e) {
      debugPrint('创建高级托盘菜单窗口失败: $e');
      _windowId = null;
    } finally {
      _creatingWindow = false;
    }
  }

  Future<dynamic> _handleChildCall(MethodCall call) async {
    switch (call.method) {
      case TrayMenuProtocol.ready:
      case TrayMenuProtocol.requestState:
        _windowReady = true;
        _pushState(force: true);
        return true;
      case TrayMenuProtocol.action:
        final args = call.arguments;
        final map = args is Map
            ? Map<String, dynamic>.from(args)
            : const <String, dynamic>{};
        final action = args is Map
            ? (map['action']?.toString() ?? '')
            : '$args';
        if (action.isNotEmpty && action != 'null') {
          handleAction(action);
        }
        return true;
      default:
        return null;
    }
  }

  /// 处理高级菜单动作
  void handleAction(String action) {
    if (!_initialized) return;
    switch (action) {
      case TrayMenuProtocol.actionPrevious:
        unawaited(_music.previousSong());
        break;
      case TrayMenuProtocol.actionNext:
        unawaited(_music.nextSong());
        break;
      case TrayMenuProtocol.actionPlayPause:
        unawaited(
          _music.togglePlayPause().then((_) => _pushState(force: true)),
        );
        break;
      case TrayMenuProtocol.actionToggleShow:
        unawaited(_toggleMainWindow());
        break;
      case TrayMenuProtocol.actionToggleDesktopLyrics:
        final next = _settings.values['desktopLyrics'] == 'on' ? 'off' : 'on';
        _settings.setValue('desktopLyrics', next);
        _pushState(force: true);
        break;
      case TrayMenuProtocol.actionToggleDesktopLyricsLock:
        final next = _settings.values['desktopLyricsLocked'] == 'on'
            ? 'off'
            : 'on';
        _settings.setValue('desktopLyricsLocked', next);
        _pushState(force: true);
        break;
      case TrayMenuProtocol.actionToggleMiniPlayer:
        final next = _settings.values['miniPlayer'] == 'on' ? 'off' : 'on';
        _settings.setValue('miniPlayer', next);
        _pushState(force: true);
        break;
      case TrayMenuProtocol.actionQuit:
        unawaited(WindowService.instance.exitApp());
        break;
      case TrayMenuProtocol.actionHide:
        _visible = false;
        _needsShow = false;
        _lastStateKey = '';
        break;
    }
  }

  Future<void> _toggleMainWindow() async {
    await WindowService.instance.toggleMainWindow();
    await hide();
  }

  void _pushState({bool force = false}) {
    if (!_initialized || !_supported || !_visible || !_windowReady) return;
    final payload = _buildStatePayload();
    final show = _needsShow;
    _needsShow = false;
    final key = '${show ? 'S' : ''}|${_stateKey(payload)}';
    if (!force && key == _lastStateKey) return;
    _lastStateKey = key;
    unawaited(
      _invokeChild(TrayMenuProtocol.updateState, {
        ...payload,
        'show': show,
      }),
    );
  }

  String _stateKey(Map<String, dynamic> payload) {
    final labels = payload['labels'] as Map;
    final shortcuts = payload['shortcuts'] as Map;
    return [
      payload['songName'],
      payload['author'],
      payload['cover'],
      payload['positionMs'],
      payload['durationMs'],
      payload['isPlaying'],
      payload['isBuffering'],
      payload['accentColor'],
      payload['isDark'],
      payload['fontFamily'],
      payload['desktopLyricsEnabled'],
      payload['desktopLyricsLocked'],
      payload['miniPlayerEnabled'],
      labels['play'],
      labels['pause'],
      shortcuts['showHide'],
      shortcuts['prev'],
      shortcuts['play'],
      shortcuts['next'],
      shortcuts['quit'],
    ].join('|');
  }

  bool _resolveDark() {
    switch (_settings.themeMode) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        return PlatformDispatcher.instance.platformBrightness ==
            Brightness.dark;
    }
  }

  Map<String, dynamic> _buildStatePayload() {
    final song = _music.currentSong;
    final durationMs = _music.duration.inMilliseconds > 0
        ? _music.duration.inMilliseconds
        : (song?.timelen ?? 0);
    return {
      'songName': song?.name ?? '',
      'author': song?.author ?? '',
      'cover': song?.cover ?? '',
      'positionMs': _music.position.inMilliseconds,
      'durationMs': durationMs,
      'isPlaying': _music.isPlaying,
      'isBuffering': _music.isBuffering,
      'accentColor': _settings.primaryColor.toARGB32(),
      'isDark': _resolveDark(),
      'fontFamily': _settings.fontFamily ?? '',
      'desktopLyricsEnabled': _settings.values['desktopLyrics'] == 'on',
      'desktopLyricsLocked': _settings.values['desktopLyricsLocked'] == 'on',
      'miniPlayerEnabled': _settings.values['miniPlayer'] == 'on',
      'labels': {
        'noSong': '未在播放'.tr,
        'unknownArtist': '未知艺术家'.tr,
        'showHide': '显示/隐藏主窗口'.tr,
        'prev': 'previousTrack'.tr,
        'play': '播放'.tr,
        'pause': '暂停'.tr,
        'next': 'nextTrack'.tr,
        'desktopLyrics': '桌面歌词'.tr,
        'desktopLyricsLock': '锁定桌面歌词位置'.tr,
        'miniPlayer': '小屏播放器'.tr,
        'quit': 'exitApp'.tr,
        'playing': '正在播放'.tr,
      },
      'shortcuts': {
        'showHide': _settings.shortcuts['mainWindow'] ?? '',
        'prev': _settings.shortcuts['prevTrack'] ?? '',
        'play': _settings.shortcuts['playPause'] ?? '',
        'next': _settings.shortcuts['nextTrack'] ?? '',
        'quit': _settings.shortcuts['quitApp'] ?? '',
      },
    };
  }

  Future<void> _invokeChild(String method, Map<String, dynamic> args) async {
    try {
      await _channel.invokeMethod(method, args);
    } catch (e) {
      debugPrint('高级托盘菜单通道不可用: $e');
    }
  }

  @override
  void onClose() {
    for (final worker in _workers) {
      worker.dispose();
    }
    _workers.clear();
    if (_channelReady) {
      unawaited(_channel.setMethodCallHandler(null));
      _channelReady = false;
    }
    final id = _windowId;
    _windowId = null;
    if (id != null) {
      unawaited(
        _channel
            .invokeMethod(TrayMenuProtocol.close)
            .catchError((_) => null),
      );
    }
    _initialized = false;
    super.onClose();
  }
}
