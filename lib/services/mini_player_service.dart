import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/mini_player_protocol.dart';

/// 小屏播放器服务（主窗口侧）。
///
/// 监听「小屏播放器（随启动打开）」设置与播放状态，管理独立小窗的生命周期，
/// 并通过 [WindowMethodChannel] 同步歌曲信息、封面、进度与播放状态，
/// 同时接收子窗口的上一首/播放暂停/下一首/拖动进度/关闭操作。
class MiniPlayerService extends GetxController {
  MiniPlayerService({
    SettingsController? settings,
    MusicController? music,
    bool? supported,
  }) : _supported =
           supported ??
           (!kIsWeb &&
               (Platform.isWindows || Platform.isMacOS || Platform.isLinux)),
       _injectedSettings = settings,
       _injectedMusic = music;

  /// 子窗口标识（同时作为窗口创建参数）
  static const String windowArguments = MiniPlayerProtocol.windowArguments;

  /// 主/子窗口通信通道名
  static const String channelName = MiniPlayerProtocol.channelName;

  final WindowMethodChannel _channel = const WindowMethodChannel(
    channelName,
    mode: ChannelMode.bidirectional,
  );

  final bool _supported;
  final SettingsController? _injectedSettings;
  final MusicController? _injectedMusic;

  late final SettingsController _settings;
  late final MusicController _music;

  bool _initialized = false;
  bool _channelReady = false;
  bool _enabled = false;
  bool _windowReady = false;
  bool _creatingWindow = false;
  String? _windowId;
  String _lastStateKey = '';
  final List<Worker> _workers = [];

  bool get isEnabled => _enabled;

  @visibleForTesting
  String? get windowId => _windowId;

  @override
  void onInit() {
    super.onInit();
    try {
      _settings = _injectedSettings ?? Get.find<SettingsController>();
      _music = _injectedMusic ?? Get.find<MusicController>();
    } catch (e) {
      debugPrint('MiniPlayerService dependencies unavailable: $e');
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

    unawaited(_initChannelAndSync());
  }

  bool get _desiredEnabled =>
      _supported && (_settings.values['miniPlayer'] == 'on');

  Future<void> _initChannelAndSync() async {
    if (_supported) {
      try {
        await _channel.setMethodCallHandler(_handleChildCall);
        _channelReady = true;
      } catch (e) {
        debugPrint('小屏播放器通道注册失败: $e');
      }
    }
    await _applyEnabled(_desiredEnabled);
  }

  void _onSettingsChanged() {
    if (!_initialized) return;
    final next = _desiredEnabled;
    if (next != _enabled) {
      unawaited(_applyEnabled(next));
    } else if (_enabled) {
      _pushState();
    }
  }

  Future<void> _applyEnabled(bool enabled) async {
    if (!_initialized) return;
    final effective = enabled && _supported && _channelReady;
    final changed = _enabled != effective;
    _enabled = effective;

    if (!effective) {
      _windowReady = false;
      _lastStateKey = '';
      await _closeWindow();
      return;
    }

    if (changed || _windowId == null) {
      await _ensureWindow();
    }
    _pushState(force: true);
  }

  Future<void> _ensureWindow() async {
    if (_windowId != null || _creatingWindow) return;
    _creatingWindow = true;
    try {
      final controller = await WindowController.create(
        const WindowConfiguration(
          arguments: windowArguments,
          hiddenAtLaunch: true,
        ),
      );
      _windowId = controller.windowId;
      _windowReady = false;
      if (!_enabled) {
        await _closeWindow();
      }
    } catch (e) {
      debugPrint('创建小屏播放器窗口失败: $e');
      _windowId = null;
    } finally {
      _creatingWindow = false;
    }
  }

  Future<void> _closeWindow() async {
    final id = _windowId;
    _windowId = null;
    _windowReady = false;
    if (id == null) return;
    try {
      await _channel.invokeMethod(MiniPlayerProtocol.close);
    } catch (_) {
      // 子窗口可能已销毁
    }
    try {
      await WindowController.fromWindowId(id).hide();
    } catch (_) {}
  }

  Future<dynamic> _handleChildCall(MethodCall call) async {
    switch (call.method) {
      case MiniPlayerProtocol.ready:
      case MiniPlayerProtocol.requestState:
        _windowReady = true;
        _pushState(force: true);
        return true;
      case MiniPlayerProtocol.action:
        final args = call.arguments;
        final map = args is Map
            ? Map<String, dynamic>.from(args)
            : const <String, dynamic>{};
        final action = args is Map
            ? (map['action']?.toString() ?? '')
            : '$args';
        if (action.isNotEmpty && action != 'null') {
          final rawPosition = map['positionMs'];
          final positionMs = rawPosition is num
              ? rawPosition.toInt()
              : int.tryParse('${rawPosition ?? ''}');
          handleAction(action, positionMs: positionMs);
        }
        return true;
      default:
        return null;
    }
  }

  /// 处理子窗口发来的控制动作（同时便于测试直接驱动）
  void handleAction(String action, {int? positionMs}) {
    if (!_initialized) return;
    switch (action) {
      case MiniPlayerProtocol.actionPrevious:
        unawaited(_music.previousSong());
        break;
      case MiniPlayerProtocol.actionNext:
        unawaited(_music.nextSong());
        break;
      case MiniPlayerProtocol.actionPlayPause:
        unawaited(
          _music.togglePlayPause().then((_) => _pushState(force: true)),
        );
        break;
      case MiniPlayerProtocol.actionSeek:
        if (positionMs != null && positionMs >= 0) {
          unawaited(
            _music.audioService.seek(Duration(milliseconds: positionMs)),
          );
        }
        break;
      case MiniPlayerProtocol.actionClose:
        _settings.setValue('miniPlayer', 'off', force: true);
        break;
    }
  }

  void _pushState({bool force = false}) {
    if (!_initialized || !_enabled || !_supported || !_windowReady) return;
    final payload = _buildStatePayload();
    final key =
        '${payload['songName']}|${payload['author']}|${payload['cover']}|'
        '${payload['positionMs']}|${payload['durationMs']}|'
        '${payload['isPlaying']}|${payload['isBuffering']}|'
        '${payload['accentColor']}|${payload['isDark']}|'
        '${payload['fontFamily']}';
    if (!force && key == _lastStateKey) return;
    _lastStateKey = key;
    unawaited(_invokeChild(MiniPlayerProtocol.updateState, payload));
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
      'noSongText': '暂无播放'.tr,
      'unknownArtistText': '未知艺术家'.tr,
    };
  }

  Future<void> _invokeChild(String method, Map<String, dynamic> args) async {
    try {
      await _channel.invokeMethod(method, args);
    } catch (e) {
      debugPrint('小屏播放器通道不可用: $e');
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
    _initialized = false;
    super.onClose();
  }
}
