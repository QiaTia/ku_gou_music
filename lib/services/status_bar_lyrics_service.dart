import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/lyric_cache_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;

/// 单条 LRC 歌词（毫秒时间戳 + 纯文本）
class StatusBarLyricLine {
  final int timeMs;
  final String text;
  const StatusBarLyricLine(this.timeMs, this.text);
}

final RegExp _lrcTimeTag = RegExp(r'\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]');
final RegExp _inlineTag = RegExp(r'<[^>]*>');

/// 带刘海屏幕（笔记本内建屏）上状态栏歌词的最大字符数，需与 macOS 原生端
/// `StatusBarLyricTickerView.notchedMaxCharacters` 保持一致。
/// 独立显示器由原生端按完整内容展示，不套用该上限。
const int statusBarNotchMaxTitleChars = 20;

/// 状态栏超长歌词的滚动提前量：在当前行播放到 75% 时就滚完整行，
/// 让后半句歌词在下一句到来前提前展示，留出阅读时间。
const double statusBarScrollLeadRatio = 0.25;

/// 状态栏一次展示所需的完整文本、行内播放进度及歌词行索引。
///
/// 超长歌词的裁剪、滚动与过渡动画统一由 macOS 原生端按屏幕情况处理。
class StatusBarDisplayState {
  final String text;
  final double? lineProgress;
  final int? lineIndex;
  const StatusBarDisplayState(this.text, this.lineProgress, this.lineIndex);
}

/// 解析 LRC 文本为按时间升序的歌词行，兼容一行多个时间标签。
List<StatusBarLyricLine> parseStatusBarLyric(String raw) {
  final lines = <StatusBarLyricLine>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    final matches = _lrcTimeTag.allMatches(rawLine).toList();
    if (matches.isEmpty) continue;
    final text = rawLine
        .substring(matches.last.end)
        .replaceAll(_inlineTag, '')
        .trim();
    if (text.isEmpty) continue;
    for (final match in matches) {
      final minutes = int.tryParse(match.group(1) ?? '') ?? 0;
      final seconds = int.tryParse(match.group(2) ?? '') ?? 0;
      final fraction = match.group(3) ?? '0';
      final millis = fraction.length == 1
          ? int.parse(fraction) * 100
          : fraction.length == 2
          ? int.parse(fraction) * 10
          : int.parse(fraction);
      lines.add(
        StatusBarLyricLine(minutes * 60000 + seconds * 1000 + millis, text),
      );
    }
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

/// macOS 状态栏歌词服务。
///
/// 与桌面歌词、播放页歌词面板完全解耦：即使未打开播放页，开启设置后也会独立
/// 读取/加载歌词并按播放进度同步到原生 NSStatusItem。
class StatusBarLyricsService extends GetxController {
  StatusBarLyricsService({
    MethodChannel? channel,
    bool? supported,
    SettingsController? settings,
    MusicController? musicController,
    LyricCacheService? lyricCache,
    Future<String?> Function(SongItemStruct song)? lyricLoader,
  }) : _channel =
           channel ?? const MethodChannel('ku_gou_music/status_bar_lyrics'),
       _supported = supported ?? (!kIsWeb && Platform.isMacOS),
       _injectedSettings = settings,
       _injectedMusic = musicController,
       _injectedCache = lyricCache,
       _lyricLoader = lyricLoader;

  final MethodChannel _channel;
  final bool _supported;
  final SettingsController? _injectedSettings;
  final MusicController? _injectedMusic;
  final LyricCacheService? _injectedCache;
  final Future<String?> Function(SongItemStruct song)? _lyricLoader;

  late final SettingsController _settings;
  late final MusicController _music;
  late final LyricCacheService _cache;

  bool _initialized = false;
  bool _enabled = false;
  int _loadToken = 0;
  List<StatusBarLyricLine> _lines = const [];
  Timer? _retryTimer;
  int _retryTicks = 0;
  int _networkRetries = 0;
  /// 当前在网络重试中的歌词加载代次；null 表示无在途重试
  int? _retryFetchToken;
  String? _lastLanguage;

  String _lastSentText = '';
  double? _lastSentProgress;
  int? _lastSentLineIndex;
  String _lastSentTooltip = '';
  bool? _lastSentIsPlaying;

  final List<Worker> _workers = [];

  bool get isEnabled => _enabled;

  @override
  void onInit() {
    super.onInit();
    try {
      _settings = _injectedSettings ?? Get.find<SettingsController>();
      _music = _injectedMusic ?? Get.find<MusicController>();
      _cache = _injectedCache ?? LyricCacheService();
    } catch (e) {
      debugPrint('StatusBarLyricsService dependencies unavailable: $e');
      return;
    }
    _initialized = true;

    if (_supported) {
      _channel.setMethodCallHandler(_handleNativeCall);
    }

    _lastLanguage = _settings.values['language'];
    _workers.add(ever(_settings.values, (_) {
      final language = _settings.values['language'];
      final languageChanged = language != _lastLanguage;
      _lastLanguage = language;
      _syncEnabledFromSettings();
      // 语言切换时强制下发新 labels，避免菜单仍显示旧语言
      if (languageChanged && _enabled && _supported) {
        _pushUpdate(force: true);
      }
    }));
    _workers.add(
      ever(_music.audioService.currentSong, (_) => _onSongChanged()),
    );
    _workers.add(ever(_music.audioService.position, (_) => _pushUpdate()));
    _workers.add(
      ever(_music.audioService.audioState, (_) => _pushUpdate(force: true)),
    );

    unawaited(_applyEnabled(_desiredEnabled));
  }

  bool get _desiredEnabled =>
      _supported && (_settings.values['statusBarLyrics'] == 'on');

  void _syncEnabledFromSettings() {
    final next = _desiredEnabled;
    if (next != _enabled) unawaited(_applyEnabled(next));
  }

  /// 立即启用/停用状态栏歌词（无需重启）。
  @visibleForTesting
  Future<void> setEnabledForTest(bool enabled) => _applyEnabled(enabled);

  Future<void> _applyEnabled(bool enabled) async {
    if (!_initialized) return;
    final effective = enabled && _supported;
    final changed = _enabled != effective;
    _enabled = effective;

    if (!effective) {
      _loadToken++;
      _retryFetchToken = null;
      _stopRetryTimer();
      _lines = const [];
      _lastSentText = '';
      _lastSentProgress = null;
      _lastSentLineIndex = null;
      _lastSentTooltip = '';
      _lastSentIsPlaying = null;
      if (changed || _supported) {
        await _invoke('setEnabled', {'enabled': false, 'labels': _labels});
      }
      return;
    }

    await _invoke('setEnabled', {'enabled': true, 'labels': _labels});
    _pushUpdate(force: true);
    if (changed) await _onSongChanged();
  }

  Map<String, String> get _labels => {
    'previous': 'previousTrack'.tr,
    'playPause': 'playPause'.tr,
    'next': 'nextTrack'.tr,
    'showApp': 'showMainWindow'.tr,
    'disable': '关闭状态栏歌词'.tr,
  };

  Future<void> _onSongChanged() async {
    if (!_initialized || !_enabled) return;
    _stopRetryTimer();
    final token = ++_loadToken;
    final song = _music.currentSong;
    _lines = const [];
    _pushUpdate(force: true);
    if (song == null || song.hash.isEmpty) return;

    final raw = await _loadLyric(song);
    if (!_enabled ||
        token != _loadToken ||
        _music.currentSong?.hash != song.hash) {
      return;
    }
    final parsed = parseStatusBarLyric(raw ?? '');
    if (parsed.isNotEmpty) {
      _lines = parsed;
      _stopRetryTimer();
    } else {
      // 与播放页并发首次取词时，播放页可能稍后先写入缓存；继续回填同步。
      _scheduleRetryTimer(song.hash);
    }
    _pushUpdate(force: true);
  }

  Future<String?> _loadLyric(SongItemStruct song) async {
    final loader = _lyricLoader;
    if (loader != null) {
      try {
        return await loader(song);
      } catch (_) {
        return null;
      }
    }
    return _cache.loadOrFetch(song.hash);
  }

  void _scheduleRetryTimer(String hash) {
    if (_lyricLoader != null) return;
    _retryTimer?.cancel();
    _retryTicks = 0;
    _networkRetries = 0;
    _retryFetchToken = null;
    final token = _loadToken;
    _retryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_enabled || token != _loadToken || _music.currentSong?.hash != hash) {
        _stopRetryTimer();
        return;
      }
      // 纯器乐/确实无歌词时最多检查 20 秒，避免空转常驻计时器。
      if (++_retryTicks > 10) {
        _stopRetryTimer();
        return;
      }
      final cached = _cache.getLyric(hash);
      if (cached != null && cached.isNotEmpty) {
        final parsed = parseStatusBarLyric(cached);
        if (parsed.isNotEmpty) {
          _lines = parsed;
          _stopRetryTimer();
          _pushUpdate(force: true);
          return;
        }
      }
      // 缓存仍为空时有限次数重新触发共享加载，避免偶发网络失败卡整首歌。
      if (_networkRetries < 3 && _retryFetchToken != token) {
        _networkRetries++;
        _retryFetchToken = token;
        _cache
            .loadOrFetch(hash)
            .then((raw) {
              if (!_enabled ||
                  token != _loadToken ||
                  _music.currentSong?.hash != hash) {
                return;
              }
              final parsed = parseStatusBarLyric(raw ?? '');
              if (parsed.isNotEmpty) {
                _lines = parsed;
                _stopRetryTimer();
                _pushUpdate(force: true);
              }
            })
            .whenComplete(() {
              if (_retryFetchToken == token) _retryFetchToken = null;
            });
      }
    });
  }

  void _stopRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryFetchToken = null;
  }

  void _pushUpdate({bool force = false}) {
    if (!_initialized || !_enabled || !_supported) return;
    final song = _music.currentSong;
    final display = _computeDisplay();
    final text = display.text;
    // 短文本在刘海屏 20 字符上限内不会被裁剪，无需随进度高频同步；
    // 仅对可能触发滚动的超长文本下发行内进度。
    final progress = text.runes.length > statusBarNotchMaxTitleChars
        ? display.lineProgress
        : null;
    final lineIndex = display.lineIndex;
    final tooltip = song == null
        ? ''
        : [song.name, if (song.author.isNotEmpty) song.author].join(' · ');
    final isPlaying = _music.isPlaying;

    if (!force &&
        text == _lastSentText &&
        progress == _lastSentProgress &&
        lineIndex == _lastSentLineIndex &&
        tooltip == _lastSentTooltip &&
        isPlaying == _lastSentIsPlaying) {
      return;
    }
    _lastSentText = text;
    _lastSentProgress = progress;
    _lastSentLineIndex = lineIndex;
    _lastSentTooltip = tooltip;
    _lastSentIsPlaying = isPlaying;

    unawaited(
      _invoke('updateLyric', {
        'text': text,
        'lineProgress': progress,
        'lineIndex': lineIndex,
        'tooltip': tooltip,
        'isPlaying': isPlaying,
        'labels': _labels,
      }),
    );
  }

  /// 根据当前播放进度计算状态栏展示的完整文本；裁剪与滚动由原生端渲染。
  /// 暴露为公开只读便于无原生环境验证。
  String computeDisplayText() => _computeDisplay().text;

  /// 当前状态栏展示状态（完整文本、行内进度、歌词行索引），便于无原生环境验证。
  @visibleForTesting
  StatusBarDisplayState computeDisplayState() => _computeDisplay();

  StatusBarDisplayState _computeDisplay() {
    if (!_initialized) return const StatusBarDisplayState('', null, null);
    final song = _music.currentSong;
    if (song == null) {
      return const StatusBarDisplayState('♪ KuGou Music', null, null);
    }
    final songLabel = song.author.isEmpty
        ? song.name
        : '${song.name} - ${song.author}';
    if (_lines.isEmpty) {
      return StatusBarDisplayState(songLabel, null, null);
    }

    final positionMs = _music.position.inMilliseconds;
    // 二分查找最后一条时间 <= 当前进度的歌词
    var low = 0;
    var high = _lines.length - 1;
    var activeIndex = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (_lines[mid].timeMs <= positionMs) {
        activeIndex = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    // 首句前展示歌曲名，进入歌词后展示当前行。
    if (activeIndex < 0) {
      return StatusBarDisplayState(songLabel, null, null);
    }
    final current = _lines[activeIndex];
    final hasNext = activeIndex + 1 < _lines.length;
    final next = hasNext ? _lines[activeIndex + 1] : null;
    // 超过 6 秒且下一句尚未到来的长间奏展示音符占位。
    if (next != null &&
        positionMs - current.timeMs >= 6000 &&
        next.timeMs - positionMs >= 6000) {
      return const StatusBarDisplayState('♩ ♩ ♩', null, null);
    }

    final endMs = next?.timeMs ?? _estimateLastLineEndMs(song, current.timeMs);
    final spanMs = endMs - current.timeMs;
    final rawProgress = spanMs <= 0
        ? 0.0
        : ((positionMs - current.timeMs) / spanMs).clamp(0.0, 1.0).toDouble();
    // 提前一部分进度完成整行滚动，避免尾部歌词拖到句末才出现。
    final scrollProgress = (rawProgress / (1 - statusBarScrollLeadRatio))
        .clamp(0.0, 1.0)
        .toDouble();
    return StatusBarDisplayState(current.text, scrollProgress, activeIndex);
  }

  /// 最后一句歌词没有下一句时间戳，用歌曲时长估算滚动区间。
  int _estimateLastLineEndMs(SongItemStruct song, int lineStartMs) {
    final durationMs = _music.duration.inMilliseconds;
    if (durationMs > lineStartMs) return durationMs;
    if (song.timelen > lineStartMs) return song.timelen;
    return lineStartMs + 10000;
  }

  /// 处理原生状态栏菜单回调，同时允许测试直接驱动。
  void handleMenuAction(String action) {
    if (!_initialized) return;
    switch (action) {
      case 'previous':
        unawaited(_music.previousSong());
        break;
      case 'playPause':
        unawaited(
          _music.togglePlayPause().then((_) => _pushUpdate(force: true)),
        );
        break;
      case 'next':
        unawaited(_music.nextSong());
        break;
      case 'disable':
        // 原生菜单已触发关闭，绕过平台可见性校验直接回写并持久化；
        // setValue 触发 ever(_settings.values) → _syncEnabledFromSettings，无需重复调用
        _settings.setValue('statusBarLyrics', 'off', force: true);
        break;
    }
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'menuAction') {
      final args = call.arguments;
      final action = args is Map
          ? args['action']?.toString()
          : args?.toString();
      if (action != null && action.isNotEmpty) handleMenuAction(action);
    }
    return null;
  }

  Future<bool> _invoke(String method, Map<String, dynamic> arguments) async {
    if (!_supported) return false;
    try {
      await _channel.invokeMethod<dynamic>(method, arguments);
      return true;
    } catch (e) {
      debugPrint('Status bar lyrics channel unavailable: $e');
      return false;
    }
  }

  @override
  void onClose() {
    _stopRetryTimer();
    for (final worker in _workers) {
      worker.dispose();
    }
    _workers.clear();
    if (_supported && _initialized) {
      _channel.setMethodCallHandler(null);
    }
    super.onClose();
  }
}
