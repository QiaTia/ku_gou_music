import 'dart:async';

import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/services/desktop_lyrics_protocol.dart';
import 'package:window_manager/window_manager.dart';

/// 启动桌面歌词子窗口（独立 Flutter 引擎）
Future<void> runDesktopLyricsWindow() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init('desktop_lyrics');
  runApp(const DesktopLyricsApp());
}

class DesktopLyricsApp extends StatelessWidget {
  const DesktopLyricsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
      ),
      home: const DesktopLyricsWindow(),
    );
  }
}

class _LyricLine {
  final int timeMs;
  final String text;
  final String translation;

  const _LyricLine(this.timeMs, this.text, [this.translation = '']);
}

/// 桌面歌词窗口：透明无边框、始终置顶、可拖拽，悬停显示播放控制。
class DesktopLyricsWindow extends StatefulWidget {
  const DesktopLyricsWindow({super.key});

  @override
  State<DesktopLyricsWindow> createState() => _DesktopLyricsWindowState();
}

class _DesktopLyricsWindowState extends State<DesktopLyricsWindow>
    with WindowListener {
  static const String _boundsBoxName = 'desktop_lyrics';
  static const String _boundsKey = 'bounds';

  final WindowMethodChannel _channel = const WindowMethodChannel(
    DesktopLyricsProtocol.channelName,
    mode: ChannelMode.bidirectional,
  );

  static const MethodChannel _windowEffects = MethodChannel(
    'ku_gou_music/window_effects',
  );

  final GetStorage _storage = GetStorage(_boundsBoxName);

  List<_LyricLine> _lines = const [];
  String _songName = '';
  String _author = '';
  String _fontFamily = '';
  String _noSongText = '暂无播放';
  String _noLyricText = '暂无歌词';
  Color _accent = const Color(0xFFFF5E8A);
  int _positionMs = 0;
  int _durationMs = 0;
  bool _isPlaying = false;
  bool _hovered = false;
  bool _dragging = false;
  bool _locked = false;
  bool _registered = false;
  bool _closingFromMain = false;
  Timer? _hoverPollTimer;
  bool _pollingHover = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await _ensureWindowManager();
    await _setupWindow();
    if (!mounted) return;
    await _registerChannelWithRetry();
    await _notifyReadyWithRetry();
  }

  Future<void> _ensureWindowManager() async {
    for (var i = 0; i < 30; i++) {
      try {
        await windowManager.ensureInitialized();
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  Future<void> _setupWindow() async {
    final saved = _storage.read(_boundsKey);
    var size = const Size(980, 160);
    if (saved is Map) {
      final width = (saved['width'] as num?)?.toDouble();
      final height = (saved['height'] as num?)?.toDouble();
      if (width != null && height != null && width >= 360 && height >= 96) {
        size = Size(width, height);
      }
    }

    final options = WindowOptions(
      size: size,
      minimumSize: const Size(360, 96),
      // Windows 子窗口无法直接靠窗口背景色实现透明，改用原生颜色键透明
      backgroundColor: Platform.isWindows ? null : Colors.transparent,
      skipTaskbar: true,
      alwaysOnTop: true,
      titleBarStyle: TitleBarStyle.hidden,
      title: '桌面歌词',
    );

    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setAsFrameless();
      if (Platform.isWindows) {
        await _setColorKeyTransparent(true);
      } else {
        await windowManager.setBackgroundColor(Colors.transparent);
      }
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSkipTaskbar(true);
      await windowManager.setHasShadow(false);
      await windowManager.setResizable(!_locked);
      if (saved is Map && saved['x'] is num && saved['y'] is num) {
        await windowManager.setBounds(
          Rect.fromLTWH(
            (saved['x'] as num).toDouble(),
            (saved['y'] as num).toDouble(),
            size.width,
            size.height,
          ),
        );
      } else {
        // 默认停靠在屏幕底部偏上位置
        await windowManager.setAlignment(const Alignment(0, 0.82));
      }
      await windowManager.show();
      _startHoverPolling();
    });
  }

  void _startHoverPolling() {
    if (!Platform.isWindows) return;
    _hoverPollTimer?.cancel();
    _hoverPollTimer = Timer.periodic(
      const Duration(milliseconds: 120),
      (_) async {
        if (!mounted || _closingFromMain || _pollingHover) return;
        _pollingHover = true;
        try {
          final over =
              await _windowEffects.invokeMethod<bool>('isCursorOverWindow') ??
              false;
          if (!mounted) return;
          if (_locked || _dragging) return;
          if (over != _hovered) {
            setState(() => _hovered = over);
          }
        } catch (_) {
        } finally {
          _pollingHover = false;
        }
      },
    );
  }

  Future<void> _setColorKeyTransparent(bool enabled) async {
    if (!Platform.isWindows) return;
    try {
      await _windowEffects.invokeMethod('setColorKeyTransparent', enabled);
    } catch (_) {}
  }

  Future<void> _setClickThrough(bool ignore) async {
    try {
      if (Platform.isWindows) {
        await _windowEffects.invokeMethod('setClickThrough', ignore);
      } else {
        await windowManager.setIgnoreMouseEvents(ignore);
      }
    } catch (_) {}
  }

  Future<void> _applyLockState(bool locked) async {
    await _setClickThrough(locked);
    try {
      await windowManager.setResizable(!locked);
    } catch (_) {}
  }

  Future<void> _startWindowDrag() async {
    try {
      await windowManager.startDragging();
    } catch (_) {
    } finally {
      if (mounted) {
        if (_dragging) setState(() => _dragging = false);
      } else {
        _dragging = false;
      }
    }
  }

  Future<void> _registerChannelWithRetry() async {
    for (var i = 0; i < 30; i++) {
      try {
        await _channel.setMethodCallHandler(_handleMainCall);
        _registered = true;
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> _notifyReadyWithRetry() async {
    for (var i = 0; i < 30; i++) {
      try {
        await _channel.invokeMethod(DesktopLyricsProtocol.ready);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
  }

  Future<dynamic> _handleMainCall(MethodCall call) async {
    switch (call.method) {
      case DesktopLyricsProtocol.updateLyrics:
        _applyLyrics(call.arguments);
        return true;
      case DesktopLyricsProtocol.updateProgress:
        _applyProgress(call.arguments);
        return true;
      case DesktopLyricsProtocol.close:
        _closingFromMain = true;
        await _destroyWindow();
        return true;
      default:
        return null;
    }
  }

  void _applyLyrics(dynamic arguments) {
    final map = arguments is Map
        ? Map<String, dynamic>.from(arguments)
        : const <String, dynamic>{};
    final rawLines = map['lines'];
    final lines = <_LyricLine>[];
    if (rawLines is List) {
      for (final item in rawLines) {
        if (item is List && item.length >= 2) {
          lines.add(
            _LyricLine(
              _toInt(item[0]),
              item[1]?.toString() ?? '',
              item.length >= 3 ? (item[2]?.toString() ?? '') : '',
            ),
          );
        }
      }
    }
    final accent = map['accentColor'];
    final locked = map['locked'] == true;
    final lockChanged = locked != _locked;
    if (!mounted) return;
    setState(() {
      _songName = map['songName']?.toString() ?? '';
      _author = map['author']?.toString() ?? '';
      _lines = lines;
      _fontFamily = map['fontFamily']?.toString() ?? '';
      if (accent is int) _accent = Color(accent);
      final noSong = map['noSongText']?.toString();
      if (noSong != null && noSong.isNotEmpty) _noSongText = noSong;
      final noLyric = map['noLyricText']?.toString();
      if (noLyric != null && noLyric.isNotEmpty) _noLyricText = noLyric;
      _locked = locked;
      if (locked) {
        _hovered = false;
        _dragging = false;
      }
    });
    if (lockChanged) {
      unawaited(_applyLockState(locked));
    }
  }

  void _applyProgress(dynamic arguments) {
    final map = arguments is Map
        ? Map<String, dynamic>.from(arguments)
        : const <String, dynamic>{};
    if (!mounted) return;
    setState(() {
      _positionMs = _toInt(map['positionMs']);
      _durationMs = _toInt(map['durationMs']);
      _isPlaying = map['isPlaying'] == true;
    });
  }

  int _toInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  Future<void> _destroyWindow() async {
    try {
      // 只关闭当前子窗口；destroy 在 Windows/macOS 会结束整个应用
      await windowManager.close();
    } catch (_) {
      try {
        await windowManager.hide();
      } catch (_) {}
    }
  }

  Future<void> _sendAction(String action) async {
    try {
      await _channel.invokeMethod(
        DesktopLyricsProtocol.action,
        {'action': action},
      );
    } catch (_) {}
  }

  Future<void> _saveBounds() async {
    try {
      final bounds = await windowManager.getBounds();
      await _storage.write(_boundsKey, {
        'x': bounds.left,
        'y': bounds.top,
        'width': bounds.width,
        'height': bounds.height,
      });
    } catch (_) {}
  }

  @override
  void onWindowMoved() {
    if (!_closingFromMain) unawaited(_saveBounds());
  }

  @override
  void onWindowResized() {
    if (!_closingFromMain) unawaited(_saveBounds());
  }

  int _activeIndex() {
    var low = 0;
    var high = _lines.length - 1;
    var active = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (_lines[mid].timeMs <= _positionMs) {
        active = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return active;
  }

  double _lineProgress(int index) {
    final start = _lines[index].timeMs;
    final int end;
    if (index + 1 < _lines.length) {
      end = _lines[index + 1].timeMs;
    } else if (_durationMs > start) {
      end = _durationMs;
    } else {
      end = start + 5000;
    }
    if (end <= start) return 0;
    return ((_positionMs - start) / (end - start)).clamp(0.0, 1.0);
  }

  String get _songLabel {
    if (_songName.isEmpty) return '';
    if (_author.isEmpty) return _songName;
    return '$_songName - $_author';
  }

  @override
  void dispose() {
    _hoverPollTimer?.cancel();
    windowManager.removeListener(this);
    if (_registered) {
      unawaited(_channel.setMethodCallHandler(null));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeIndex = _lines.isEmpty ? -1 : _activeIndex();
    String currentText;
    String currentTranslation = '';
    String nextText = '';
    double progress = 0;

    if (_lines.isEmpty) {
      currentText = _songLabel.isEmpty ? _noSongText : _songLabel;
      nextText = _songLabel.isEmpty ? '' : _noLyricText;
    } else if (activeIndex < 0) {
      currentText = _songLabel.isEmpty ? _lines.first.text : _songLabel;
      nextText = _lines.first.text;
    } else {
      currentText = _lines[activeIndex].text;
      currentTranslation = _lines[activeIndex].translation;
      progress = _lineProgress(activeIndex);
      if (activeIndex + 1 < _lines.length) {
        nextText = _lines[activeIndex + 1].text;
      }
    }

    final showChrome = _hovered && !_locked;
    final contentOpacity = showChrome || _dragging
        ? 1.0
        : (_locked ? 0.85 : 0.72);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MouseRegion(
        onEnter: (_) {
          if (Platform.isWindows || _locked) return;
          setState(() => _hovered = true);
        },
        onExit: (_) {
          if (Platform.isWindows) return;
          setState(() {
            _hovered = false;
            _dragging = false;
          });
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: _locked
              ? null
              : (_) {
                  setState(() => _dragging = true);
                  unawaited(_startWindowDrag());
                },
          onPanEnd: _locked
              ? null
              : (_) {
                  if (_dragging) setState(() => _dragging = false);
                },
          onPanCancel: _locked
              ? null
              : () {
                  if (_dragging) setState(() => _dragging = false);
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              color: showChrome ? const Color(0xCC1E1E28) : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: showChrome
                  ? Border.all(color: Colors.white.withValues(alpha: 0.12))
                  : null,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
            child: AnimatedOpacity(
              opacity: contentOpacity,
              duration: const Duration(milliseconds: 180),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 620;
                  final currentSize = compact ? 26.0 : 34.0;
                  final nextSize = compact ? 16.0 : 20.0;
                  return Stack(
                    children: [
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildCurrentLine(
                              currentText,
                              progress,
                              currentSize,
                              dimmed: _lines.isEmpty && _songLabel.isEmpty,
                            ),
                            if (currentTranslation.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              _buildTranslationLine(
                                currentTranslation,
                                compact ? 14 : 18,
                              ),
                            ],
                            if (nextText.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              _buildNextLine(nextText, nextSize),
                            ],
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: _buildControls(showChrome),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  TextStyle _baseTextStyle(double fontSize, {required bool bold}) {
    return TextStyle(
      fontFamily: _fontFamily.isEmpty ? null : _fontFamily,
      fontSize: fontSize,
      fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
      height: 1.25,
      color: Colors.white,
      shadows: const [
        Shadow(color: Color(0xCC000000), blurRadius: 10, offset: Offset(0, 2)),
      ],
    );
  }

  Widget _buildCurrentLine(
    String text,
    double progress,
    double fontSize, {
    bool dimmed = false,
  }) {
    final baseStyle = _baseTextStyle(
      fontSize,
      bold: true,
    ).copyWith(color: Colors.white.withValues(alpha: dimmed ? 0.5 : 0.92));
    final highlightStyle = _baseTextStyle(fontSize, bold: true).copyWith(
      color: Colors.white,
      shadows: const [],
    );
    final overlayProgress = progress.clamp(0.0, 1.0);
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: baseStyle,
        ),
        if (overlayProgress > 0)
          ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              colors: [_accent, _accent, Colors.white, Colors.white],
              stops: [
                0,
                overlayProgress,
                overlayProgress,
                1,
              ],
            ).createShader(bounds),
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: highlightStyle,
            ),
          ),
      ],
    );
  }

  Widget _buildNextLine(String text, double fontSize) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: _baseTextStyle(fontSize, bold: false).copyWith(
        color: Colors.white.withValues(alpha: 0.68),
        shadows: const [
          Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 1)),
        ],
      ),
    );
  }

  Widget _buildTranslationLine(String text, double fontSize) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: _baseTextStyle(fontSize, bold: false).copyWith(
        color: Colors.white.withValues(alpha: 0.82),
        shadows: const [
          Shadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 1)),
        ],
      ),
    );
  }

  Widget _buildControls(bool visible) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 180),
      child: IgnorePointer(
        ignoring: !visible,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xE61E1E28),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _controlButton(
                Icons.skip_previous_rounded,
                DesktopLyricsProtocol.actionPrevious,
              ),
              _controlButton(
                _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                DesktopLyricsProtocol.actionPlayPause,
              ),
              _controlButton(
                Icons.skip_next_rounded,
                DesktopLyricsProtocol.actionNext,
              ),
              _controlButton(
                Icons.lock_rounded,
                DesktopLyricsProtocol.actionToggleLock,
              ),
              _controlButton(
                Icons.close_rounded,
                DesktopLyricsProtocol.actionClose,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controlButton(IconData icon, String action) {
    return IconButton(
      icon: Icon(icon, size: 18, color: Colors.white),
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      onPressed: () => _sendAction(action),
    );
  }
}
