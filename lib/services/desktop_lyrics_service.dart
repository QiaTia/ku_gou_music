import 'dart:async';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/desktop_lyrics_protocol.dart';
import 'package:ku_gou_music/services/lyric_cache_service.dart';
import 'package:ku_gou_music/services/status_bar_lyrics_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;

class _LyricsData {
  final String? main;
  final String? translation;
  const _LyricsData({this.main, this.translation});
}

/// 桌面歌词服务（主窗口侧）。
///
/// 负责监听「显示桌面歌词」设置与播放状态，管理独立歌词窗口的生命周期，
/// 并通过 [WindowMethodChannel] 将歌词/进度同步给子窗口，同时接收子窗口的
/// 播放控制与关闭操作。
class DesktopLyricsService extends GetxController {
  DesktopLyricsService({
    SettingsController? settings,
    MusicController? music,
    LyricCacheService? lyricCache,
    bool? supported,
    Future<String?> Function(SongItemStruct song)? lyricLoader,
  }) : _supported =
           supported ??
           (!kIsWeb &&
               (Platform.isWindows || Platform.isMacOS || Platform.isLinux)),
       _injectedSettings = settings,
       _injectedMusic = music,
       _injectedCache = lyricCache,
       _lyricLoader = lyricLoader;

  /// 子窗口标识（同时作为窗口创建参数）
  static const String windowArguments = DesktopLyricsProtocol.windowArguments;

  /// 主/子窗口通信通道名
  static const String channelName = DesktopLyricsProtocol.channelName;

  final WindowMethodChannel _channel = const WindowMethodChannel(
    channelName,
    mode: ChannelMode.bidirectional,
  );

  final bool _supported;
  final SettingsController? _injectedSettings;
  final MusicController? _injectedMusic;
  final LyricCacheService? _injectedCache;
  final Future<String?> Function(SongItemStruct song)? _lyricLoader;

  late final SettingsController _settings;
  late final MusicController _music;
  late final LyricCacheService _cache;

  bool _initialized = false;
  bool _channelReady = false;
  bool _enabled = false;
  bool _windowReady = false;
  bool _creatingWindow = false;
  String? _windowId;
  int _loadToken = 0;
  int _retryTicks = 0;
  int _networkRetries = 0;
  Timer? _retryTimer;
  List<StatusBarLyricLine> _lines = const [];
  Map<int, String> _translationByTime = const {};
  bool _lyricsDirty = true;
  String _lastFont = '';
  int _lastAccent = 0;
  bool _lastTranslationEnabled = true;
  bool _lastLocked = false;
  String _lastProgressKey = '';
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
      _cache = _injectedCache ?? LyricCacheService();
    } catch (e) {
      debugPrint('DesktopLyricsService dependencies unavailable: $e');
      return;
    }
    _initialized = true;
    _lastFont = _settings.values['desktopLyricsFont'] ?? '';
    _lastAccent = _settings.primaryColor.toARGB32();
    _lastTranslationEnabled = _settings.values['lyricsTranslation'] != 'off';
    _lastLocked = _settings.values['desktopLyricsLocked'] == 'on';

    _workers.add(ever(_settings.values, (_) => _onSettingsChanged()));
    _workers.add(ever(_music.audioService.currentSong, (_) => _onSongChanged()));
    _workers.add(ever(_music.audioService.position, (_) => _pushState()));
    _workers.add(
      ever(_music.audioService.audioState, (_) => _pushState(force: true)),
    );

    unawaited(_initChannelAndSync());
  }

  bool get _desiredEnabled =>
      _supported && (_settings.values['desktopLyrics'] == 'on');

  Future<void> _initChannelAndSync() async {
    if (_supported) {
      try {
        await _channel.setMethodCallHandler(_handleChildCall);
        _channelReady = true;
      } catch (e) {
        debugPrint('桌面歌词通道注册失败: $e');
      }
    }
    await _applyEnabled(_desiredEnabled);
  }

  void _onSettingsChanged() {
    if (!_initialized) return;
    final next = _desiredEnabled;
    if (next != _enabled) unawaited(_applyEnabled(next));
    if (_enabled) {
      final font = _settings.values['desktopLyricsFont'] ?? '';
      final accent = _settings.primaryColor.toARGB32();
      final translationEnabled =
          _settings.values['lyricsTranslation'] != 'off';
      final locked = _settings.values['desktopLyricsLocked'] == 'on';
      if (font != _lastFont ||
          accent != _lastAccent ||
          translationEnabled != _lastTranslationEnabled ||
          locked != _lastLocked) {
        _lastFont = font;
        _lastAccent = accent;
        _lastTranslationEnabled = translationEnabled;
        _lastLocked = locked;
        _lyricsDirty = true;
        _pushState();
      }
    }
  }

  Future<void> _applyEnabled(bool enabled) async {
    if (!_initialized) return;
    final effective = enabled && _supported && _channelReady;
    final changed = _enabled != effective;
    _enabled = effective;

    if (!effective) {
      _loadToken++;
      _stopRetryTimer();
      _lines = const [];
      _translationByTime = const {};
      _windowReady = false;
      _lastProgressKey = '';
      await _closeWindow();
      return;
    }

    if (changed || _windowId == null) {
      await _ensureWindow();
    }
    _lyricsDirty = true;
    _pushState(force: true);
    if (changed) await _onSongChanged();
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
        // 创建期间设置已被关闭
        await _closeWindow();
      }
    } catch (e) {
      debugPrint('创建桌面歌词窗口失败: $e');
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
      await _channel.invokeMethod(DesktopLyricsProtocol.close);
    } catch (_) {
      // 子窗口可能已销毁
    }
    try {
      await WindowController.fromWindowId(id).hide();
    } catch (_) {}
  }

  Future<dynamic> _handleChildCall(MethodCall call) async {
    switch (call.method) {
      case DesktopLyricsProtocol.ready:
      case DesktopLyricsProtocol.requestState:
        _windowReady = true;
        _lyricsDirty = true;
        _pushState(force: true);
        return true;
      case DesktopLyricsProtocol.action:
        final args = call.arguments;
        final action = args is Map
            ? (args['action']?.toString() ?? '')
            : '$args';
        if (action.isNotEmpty && action != 'null') handleAction(action);
        return true;
      default:
        return null;
    }
  }

  /// 处理子窗口发来的控制动作（同时便于测试直接驱动）
  void handleAction(String action) {
    if (!_initialized) return;
    switch (action) {
      case DesktopLyricsProtocol.actionPrevious:
        unawaited(_music.previousSong());
        break;
      case DesktopLyricsProtocol.actionNext:
        unawaited(_music.nextSong());
        break;
      case DesktopLyricsProtocol.actionPlayPause:
        unawaited(
          _music.togglePlayPause().then((_) => _pushState(force: true)),
        );
        break;
      case DesktopLyricsProtocol.actionToggleLock:
        final next = _settings.values['desktopLyricsLocked'] == 'on'
            ? 'off'
            : 'on';
        _lastLocked = next == 'on';
        _settings.setValue('desktopLyricsLocked', next, force: true);
        _lyricsDirty = true;
        _pushState(force: true);
        break;
      case DesktopLyricsProtocol.actionClose:
        _settings.setValue('desktopLyrics', 'off', force: true);
        break;
    }
  }

  Future<void> _onSongChanged() async {
    if (!_initialized || !_enabled) return;
    _stopRetryTimer();
    final token = ++_loadToken;
    final song = _music.currentSong;
    _lines = const [];
    _translationByTime = const {};
    _lyricsDirty = true;
    _lastProgressKey = '';
    _pushState(force: true);
    if (song == null || song.hash.isEmpty) return;

    final data = await _loadLyrics(song);
    if (!_enabled ||
        token != _loadToken ||
        _music.currentSong?.hash != song.hash) {
      return;
    }
    final parsed = parseStatusBarLyric(data.main ?? '');
    if (parsed.isNotEmpty) {
      _lines = parsed;
      _translationByTime = _parseTranslation(data.translation);
      _lyricsDirty = true;
      _stopRetryTimer();
    } else {
      // 与播放页并发首次取词时，稍后可能写入缓存，定时回填同步
      _scheduleRetryTimer(song.hash);
    }
    _pushState(force: true);
  }

  Map<int, String> _parseTranslation(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    final parsed = parseStatusBarLyric(raw);
    if (parsed.isEmpty) return const {};
    return {for (final line in parsed) line.timeMs: line.text};
  }

  Future<_LyricsData> _loadLyrics(SongItemStruct song) async {
    final loader = _lyricLoader;
    if (loader != null) {
      try {
        return _LyricsData(main: await loader(song));
      } catch (_) {
        return const _LyricsData();
      }
    }
    final bundle = await _cache.loadOrFetchBundle(song.hash);
    return _LyricsData(
      main: bundle?.main,
      translation: bundle?.translation,
    );
  }

  void _scheduleRetryTimer(String hash) {
    if (_lyricLoader != null) return;
    _retryTimer?.cancel();
    _retryTicks = 0;
    _networkRetries = 0;
    final token = _loadToken;
    _retryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_enabled ||
          token != _loadToken ||
          _music.currentSong?.hash != hash) {
        _stopRetryTimer();
        return;
      }
      if (++_retryTicks > 10) {
        _stopRetryTimer();
        return;
      }
      final cached = _cache.getLyric(hash);
      if (cached != null && cached.isNotEmpty) {
        final parsed = parseStatusBarLyric(cached);
        if (parsed.isNotEmpty) {
          _lines = parsed;
          _translationByTime = _parseTranslation(_cache.getTranslation(hash));
          _lyricsDirty = true;
          _stopRetryTimer();
          _pushState(force: true);
          return;
        }
      }
      if (_networkRetries < 3) {
        _networkRetries++;
        _cache
            .loadOrFetchBundle(hash)
            .then((bundle) {
              if (!_enabled ||
                  token != _loadToken ||
                  _music.currentSong?.hash != hash) {
                return;
              }
              final parsed = parseStatusBarLyric(bundle?.main ?? '');
              if (parsed.isNotEmpty) {
                _lines = parsed;
                _translationByTime = _parseTranslation(bundle?.translation);
                _lyricsDirty = true;
                _stopRetryTimer();
                _pushState(force: true);
              }
            })
            .catchError((_) {});
      }
    });
  }

  void _stopRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  void _pushState({bool force = false}) {
    if (!_initialized || !_enabled || !_supported || !_windowReady) return;

    if (_lyricsDirty || force) {
      _lyricsDirty = false;
      unawaited(
        _invokeChild(
          DesktopLyricsProtocol.updateLyrics,
          _buildLyricsPayload(),
        ),
      );
    }

    final progress = _buildProgressPayload();
    final key =
        '${progress['positionMs']}|${progress['durationMs']}|${progress['isPlaying']}';
    if (!force && key == _lastProgressKey) return;
    _lastProgressKey = key;
    unawaited(
      _invokeChild(DesktopLyricsProtocol.updateProgress, progress),
    );
  }

  Map<String, dynamic> _buildLyricsPayload() {
    final song = _music.currentSong;
    final showTranslation = _settings.values['lyricsTranslation'] != 'off';
    return {
      'songName': song?.name ?? '',
      'author': song?.author ?? '',
      'lines': [
        for (final line in _lines)
          [
            line.timeMs,
            line.text,
            if (showTranslation &&
                (_translationByTime[line.timeMs] ?? '').isNotEmpty)
              _translationByTime[line.timeMs],
          ],
      ],
      'fontFamily': _settings.values['desktopLyricsFont'] ?? '',
      'accentColor': _settings.primaryColor.toARGB32(),
      'locked': _settings.values['desktopLyricsLocked'] == 'on',
      'noSongText': '暂无播放'.tr,
      'noLyricText': '暂无歌词'.tr,
    };
  }

  Map<String, dynamic> _buildProgressPayload() {
    return {
      'positionMs': _music.position.inMilliseconds,
      'durationMs': _music.duration.inMilliseconds,
      'isPlaying': _music.isPlaying,
    };
  }

  Future<void> _invokeChild(String method, Map<String, dynamic> args) async {
    try {
      await _channel.invokeMethod(method, args);
    } catch (e) {
      debugPrint('桌面歌词通道不可用: $e');
    }
  }

  @override
  void onClose() {
    _stopRetryTimer();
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
