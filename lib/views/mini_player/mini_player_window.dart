import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/services/mini_player_protocol.dart';
import 'package:window_manager/window_manager.dart';

/// 启动小屏播放器子窗口（独立 Flutter 引擎）
Future<void> runMiniPlayerWindow() async {
  WidgetsFlutterBinding.ensureInitialized();
  await GetStorage.init('mini_player');
  runApp(const MiniPlayerApp());
}

class MiniPlayerApp extends StatelessWidget {
  const MiniPlayerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
      ),
      home: const MiniPlayerWindow(),
    );
  }
}

/// 小屏播放器窗口：无边框置顶紧凑播放条，可拖拽、切换歌曲、播放暂停与拖动进度。
class MiniPlayerWindow extends StatefulWidget {
  const MiniPlayerWindow({super.key});

  @override
  State<MiniPlayerWindow> createState() => _MiniPlayerWindowState();
}

class _MiniPlayerWindowState extends State<MiniPlayerWindow>
    with WindowListener {
  static const String _storageBoxName = 'mini_player';
  static const String _boundsKey = 'bounds';
  static const Size _windowSize = Size(380, 120);

  final WindowMethodChannel _channel = const WindowMethodChannel(
    MiniPlayerProtocol.channelName,
    mode: ChannelMode.bidirectional,
  );

  final GetStorage _storage = GetStorage(_storageBoxName);

  String _songName = '';
  String _author = '';
  String _cover = '';
  int _positionMs = 0;
  int _durationMs = 0;
  bool _isPlaying = false;
  bool _isBuffering = false;
  Color _accent = const Color(0xFFFF5E8A);
  bool _isDark = true;
  String _fontFamily = '';
  String _noSongText = '暂无播放';
  String _unknownArtistText = '未知艺术家';
  double? _dragValue;
  bool _registered = false;
  bool _closingFromMain = false;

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
    const size = _windowSize;

    final options = WindowOptions(
      size: size,
      minimumSize: size,
      backgroundColor: Colors.transparent,
      skipTaskbar: true,
      alwaysOnTop: true,
      titleBarStyle: TitleBarStyle.hidden,
      title: '小屏播放器',
    );

    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setAsFrameless();
      await windowManager.setBackgroundColor(Colors.transparent);
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSkipTaskbar(true);
      await windowManager.setHasShadow(false);
      await windowManager.setResizable(false);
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
        // 默认停靠在屏幕右下角
        await windowManager.setAlignment(const Alignment(0.88, 0.84));
      }
      await windowManager.show();
    });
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
        await _channel.invokeMethod(MiniPlayerProtocol.ready);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
  }

  Future<dynamic> _handleMainCall(MethodCall call) async {
    switch (call.method) {
      case MiniPlayerProtocol.updateState:
        _applyState(call.arguments);
        return true;
      case MiniPlayerProtocol.close:
        _closingFromMain = true;
        await _destroyWindow();
        return true;
      default:
        return null;
    }
  }

  void _applyState(dynamic arguments) {
    final map = arguments is Map
        ? Map<String, dynamic>.from(arguments)
        : const <String, dynamic>{};
    final accent = map['accentColor'];
    if (!mounted) return;
    setState(() {
      _songName = map['songName']?.toString() ?? '';
      _author = map['author']?.toString() ?? '';
      _cover = map['cover']?.toString() ?? '';
      _positionMs = _toInt(map['positionMs']);
      _durationMs = _toInt(map['durationMs']);
      _isPlaying = map['isPlaying'] == true;
      _isBuffering = map['isBuffering'] == true;
      if (accent is int) _accent = Color(accent);
      _isDark = map['isDark'] != false;
      _fontFamily = map['fontFamily']?.toString() ?? '';
      final noSong = map['noSongText']?.toString();
      if (noSong != null && noSong.isNotEmpty) _noSongText = noSong;
      final unknownArtist = map['unknownArtistText']?.toString();
      if (unknownArtist != null && unknownArtist.isNotEmpty) {
        _unknownArtistText = unknownArtist;
      }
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

  Future<void> _sendAction(String action, {int? positionMs}) async {
    try {
      await _channel.invokeMethod(MiniPlayerProtocol.action, {
        'action': action,
        'positionMs': ?positionMs,
      });
    } catch (_) {}
  }

  Future<void> _saveBounds() async {
    try {
      final bounds = await windowManager.getBounds();
      await _storage.write(_boundsKey, {
        'x': bounds.left,
        'y': bounds.top,
      });
    } catch (_) {}
  }

  @override
  void onWindowMoved() {
    if (!_closingFromMain) unawaited(_saveBounds());
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    if (_registered) {
      unawaited(_channel.setMethodCallHandler(null));
    }
    super.dispose();
  }

  String _formatTime(int ms) {
    final totalSeconds = (ms < 0 ? 0 : ms) ~/ 1000;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final textColor = _isDark ? Colors.white : const Color(0xFF1B1D26);
    final subTextColor = textColor.withValues(alpha: 0.62);
    final panelColor = _isDark
        ? const Color(0xF21B1E2B)
        : const Color(0xF7FFFFFF);
    final borderColor = _isDark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.black.withValues(alpha: 0.08);

    final hasSong = _songName.isNotEmpty;
    final title = hasSong ? _songName : _noSongText;
    final subtitle = hasSong
        ? (_author.isEmpty ? _unknownArtistText : _author)
        : '';

    final duration = _durationMs > 0 ? _durationMs : 0;
    final progress = duration > 0
        ? (_positionMs / duration).clamp(0.0, 1.0)
        : 0.0;
    final shownProgress = _dragValue ?? progress;
    final shownPosition = (shownProgress * duration).round();

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => windowManager.startDragging(),
        child: Container(
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              SizedBox(
                width: _windowSize.height,
                height: _windowSize.height,
                child: _buildCover(),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: _fontFamily.isEmpty
                                        ? null
                                        : _fontFamily,
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    height: 1.25,
                                  ),
                                ),
                                if (subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: _fontFamily.isEmpty
                                          ? null
                                          : _fontFamily,
                                      color: subTextColor,
                                      fontSize: 11.5,
                                      height: 1.2,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          _windowButton(
                            icon: Icons.close_rounded,
                            tooltip: '关闭',
                            color: subTextColor,
                            onTap: () => _sendAction(
                              MiniPlayerProtocol.actionClose,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          SizedBox(
                            width: 34,
                            child: Text(
                              _formatTime(shownPosition),
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 10,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: SizedBox(
                              height: 24,
                              child: SliderTheme(
                                data: SliderThemeData(
                                  trackHeight: 2.5,
                                  activeTrackColor: _accent,
                                  inactiveTrackColor: textColor.withValues(
                                    alpha: 0.16,
                                  ),
                                  thumbColor: _accent,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 4,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 9,
                                  ),
                                  overlayColor: _accent.withValues(alpha: 0.18),
                                ),
                                child: Slider(
                                  value: shownProgress.clamp(0.0, 1.0),
                                  onChanged: duration > 0
                                      ? (v) => setState(() => _dragValue = v)
                                      : null,
                                  onChangeStart: (_) {
                                    if (duration > 0) {
                                      setState(() => _dragValue = progress);
                                    }
                                  },
                                  onChangeEnd: (v) {
                                    setState(() => _dragValue = null);
                                    if (duration > 0) {
                                      _sendAction(
                                        MiniPlayerProtocol.actionSeek,
                                        positionMs: (v * duration).round(),
                                      );
                                    }
                                  },
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 34,
                            child: Text(
                              _formatTime(duration),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 10,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _windowButton(
                            icon: Icons.skip_previous_rounded,
                            tooltip: '上一曲',
                            color: textColor,
                            size: 22,
                            onTap: () => _sendAction(
                              MiniPlayerProtocol.actionPrevious,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _playPauseButton(),
                          const SizedBox(width: 8),
                          _windowButton(
                            icon: Icons.skip_next_rounded,
                            tooltip: '下一曲',
                            color: textColor,
                            size: 22,
                            onTap: () => _sendAction(
                              MiniPlayerProtocol.actionNext,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCover() {
    if (_cover.isEmpty) {
      return Container(
        color: _accent.withValues(alpha: 0.22),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: 40,
          color: _accent.withValues(alpha: 0.9),
        ),
      );
    }
    return CachedNetworkImage(
      imageUrl: _cover,
      fit: BoxFit.cover,
      placeholder: (_, _) => Container(
        color: _accent.withValues(alpha: 0.18),
      ),
      errorWidget: (_, _, _) => Container(
        color: _accent.withValues(alpha: 0.22),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          size: 40,
          color: _accent.withValues(alpha: 0.9),
        ),
      ),
    );
  }

  Widget _playPauseButton() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _sendAction(MiniPlayerProtocol.actionPlayPause),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _accent,
            boxShadow: [
              BoxShadow(
                color: _accent.withValues(alpha: 0.35),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: _isBuffering
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  _isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 21,
                  color: Colors.white,
                ),
        ),
      ),
    );
  }

  Widget _windowButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
    double size = 18,
  }) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(icon, size: size, color: color),
          ),
        ),
      ),
    );
  }
}
