import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ku_gou_music/services/tray_menu_protocol.dart';
import 'package:window_manager/window_manager.dart';

/// 启动高级托盘菜单子窗口（独立 Flutter 引擎）
Future<void> runTrayMenuWindow() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TrayMenuApp());
}

class TrayMenuApp extends StatelessWidget {
  const TrayMenuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
      ),
      home: const TrayMenuWindow(),
    );
  }
}

/// 高级托盘菜单弹出窗口：无边框置顶，展示歌曲信息/进度/播放控制与常用操作。
class TrayMenuWindow extends StatefulWidget {
  const TrayMenuWindow({super.key});

  @override
  State<TrayMenuWindow> createState() => _TrayMenuWindowState();
}

class _TrayMenuWindowState extends State<TrayMenuWindow> with WindowListener {
  static const Size _windowSize = Size(304, 414);

  final WindowMethodChannel _channel = const WindowMethodChannel(
    TrayMenuProtocol.channelName,
    mode: ChannelMode.bidirectional,
  );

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
  bool _desktopLyricsEnabled = false;
  bool _desktopLyricsLocked = false;
  bool _miniPlayerEnabled = false;
  Map<String, String> _labels = const {
    'noSong': '未在播放',
    'unknownArtist': '未知艺术家',
    'showHide': '显示/隐藏主窗口',
    'prev': '上一首',
    'play': '播放',
    'pause': '暂停',
    'next': '下一首',
    'desktopLyrics': '桌面歌词',
    'desktopLyricsLock': '锁定桌面歌词位置',
    'miniPlayer': '小屏播放器',
    'quit': '退出',
    'playing': '正在播放',
  };
  Map<String, String> _shortcuts = const {};
  bool _registered = false;
  bool _visible = false;
  bool _closingFromMain = false;
  bool _hidingFromBlur = false;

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
    const size = _windowSize;
    final options = WindowOptions(
      size: size,
      minimumSize: size,
      maximumSize: size,
      backgroundColor: Colors.transparent,
      skipTaskbar: true,
      alwaysOnTop: true,
      titleBarStyle: TitleBarStyle.hidden,
      title: '托盘菜单',
    );
    await windowManager.waitUntilReadyToShow(options, () {});
    await windowManager.setAsFrameless();
    await windowManager.setBackgroundColor(Colors.transparent);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setSkipTaskbar(true);
    await windowManager.setHasShadow(false);
    await windowManager.setResizable(false);
    // 贴近托盘区域：Windows/Linux 在右下角，macOS 在右上角
    if (Platform.isMacOS) {
      await windowManager.setAlignment(const Alignment(0.97, 0.04));
    } else {
      await windowManager.setAlignment(const Alignment(0.97, 0.88));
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
        await _channel.invokeMethod(TrayMenuProtocol.ready);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
  }

  Future<dynamic> _handleMainCall(MethodCall call) async {
    switch (call.method) {
      case TrayMenuProtocol.updateState:
        _applyState(call.arguments);
        return true;
      case TrayMenuProtocol.hide:
        await _hideMenu(notify: false);
        return true;
      case TrayMenuProtocol.close:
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
    final labelsRaw = map['labels'];
    final shortcutsRaw = map['shortcuts'];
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
      _desktopLyricsEnabled = map['desktopLyricsEnabled'] == true;
      _desktopLyricsLocked = map['desktopLyricsLocked'] == true;
      _miniPlayerEnabled = map['miniPlayerEnabled'] == true;
      if (labelsRaw is Map) {
        _labels = labelsRaw.map(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        );
      }
      if (shortcutsRaw is Map) {
        _shortcuts = shortcutsRaw.map(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        );
      }
    });
    if (map['show'] == true) {
      unawaited(_showMenu());
    }
  }

  int _toInt(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  Future<void> _showMenu() async {
    try {
      await windowManager.show();
      await windowManager.focus();
      _visible = true;
    } catch (_) {}
  }

  Future<void> _hideMenu({bool notify = true}) async {
    if (!_visible && !notify) return;
    _visible = false;
    try {
      await windowManager.hide();
    } catch (_) {}
    if (notify && _registered) {
      try {
        await _channel.invokeMethod(TrayMenuProtocol.action, {
          'action': TrayMenuProtocol.actionHide,
        });
      } catch (_) {}
    }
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
      await _channel.invokeMethod(TrayMenuProtocol.action, {'action': action});
    } catch (_) {}
  }

  @override
  void onWindowBlur() {
    if (!_visible || _closingFromMain || _hidingFromBlur) return;
    _hidingFromBlur = true;
    unawaited(
      _hideMenu().whenComplete(() => _hidingFromBlur = false),
    );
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

  String _shortcutLabel(String raw) {
    if (raw.trim().isEmpty) return '';
    return raw.split('+').map((e) => e.trim()).where((e) => e.isNotEmpty).join(' + ');
  }

  @override
  Widget build(BuildContext context) {
    final textColor = _isDark ? Colors.white : const Color(0xFF1B1D26);
    final subTextColor = textColor.withValues(alpha: 0.6);
    final panelColor = _isDark
        ? const Color(0xF51B1E2B)
        : const Color(0xFAFFFFFF);
    final borderColor = _isDark
        ? Colors.white.withValues(alpha: 0.1)
        : Colors.black.withValues(alpha: 0.08);
    final hoverColor = textColor.withValues(alpha: 0.08);

    final hasSong = _songName.isNotEmpty;
    final title = hasSong ? _songName : _labels['noSong'] ?? '';
    final subtitle = hasSong
        ? (_author.isEmpty ? _labels['unknownArtist'] ?? '' : _author)
        : '';
    final duration = _durationMs > 0 ? _durationMs : 0;
    final progress = duration > 0
        ? (_positionMs / duration).clamp(0.0, 1.0)
        : 0.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.all(6),
        child: Container(
          decoration: BoxDecoration(
            color: panelColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40000000),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 52,
                            height: 52,
                            child: _buildCover(),
                          ),
                        ),
                        const SizedBox(width: 10),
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
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: textColor.withValues(alpha: 0.14),
                        valueColor: AlwaysStoppedAnimation<Color>(_accent),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatTime(_positionMs),
                          style: TextStyle(
                            color: subTextColor,
                            fontSize: 10,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          _formatTime(duration),
                          style: TextStyle(
                            color: subTextColor,
                            fontSize: 10,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _iconButton(
                          icon: Icons.skip_previous_rounded,
                          tooltip: _labels['prev'] ?? '',
                          color: textColor,
                          size: 22,
                          onTap: () =>
                              _sendAction(TrayMenuProtocol.actionPrevious),
                        ),
                        const SizedBox(width: 14),
                        _playPauseButton(),
                        const SizedBox(width: 14),
                        _iconButton(
                          icon: Icons.skip_next_rounded,
                          tooltip: _labels['next'] ?? '',
                          color: textColor,
                          size: 22,
                          onTap: () => _sendAction(TrayMenuProtocol.actionNext),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: borderColor),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _menuItem(
                      icon: Icons.keyboard_arrow_up_rounded,
                      label: _labels['showHide'] ?? '',
                      shortcut: _shortcutLabel(_shortcuts['showHide'] ?? ''),
                      textColor: textColor,
                      subTextColor: subTextColor,
                      hoverColor: hoverColor,
                      onTap: () =>
                          _sendAction(TrayMenuProtocol.actionToggleShow),
                    ),
                    _menuItem(
                      icon: Icons.lyrics_outlined,
                      label: _labels['desktopLyrics'] ?? '',
                      textColor: textColor,
                      subTextColor: subTextColor,
                      hoverColor: hoverColor,
                      trailing: _checkMark(_desktopLyricsEnabled),
                      onTap: () => _sendAction(
                        TrayMenuProtocol.actionToggleDesktopLyrics,
                      ),
                    ),
                    _menuItem(
                      icon: Icons.lock_outline_rounded,
                      label: _labels['desktopLyricsLock'] ?? '',
                      textColor: textColor,
                      subTextColor: subTextColor,
                      hoverColor: hoverColor,
                      trailing: _checkMark(_desktopLyricsLocked),
                      onTap: () => _sendAction(
                        TrayMenuProtocol.actionToggleDesktopLyricsLock,
                      ),
                    ),
                    _menuItem(
                      icon: Icons.picture_in_picture_alt_outlined,
                      label: _labels['miniPlayer'] ?? '',
                      textColor: textColor,
                      subTextColor: subTextColor,
                      hoverColor: hoverColor,
                      trailing: _checkMark(_miniPlayerEnabled),
                      onTap: () => _sendAction(
                        TrayMenuProtocol.actionToggleMiniPlayer,
                      ),
                    ),
                    _menuItem(
                      icon: Icons.power_settings_new_rounded,
                      label: _labels['quit'] ?? '',
                      shortcut: _shortcutLabel(_shortcuts['quit'] ?? ''),
                      textColor: textColor,
                      subTextColor: subTextColor,
                      hoverColor: hoverColor,
                      onTap: () => _sendAction(TrayMenuProtocol.actionQuit),
                    ),
                  ],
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
          size: 24,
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
          size: 24,
          color: _accent.withValues(alpha: 0.9),
        ),
      ),
    );
  }

  Widget _playPauseButton() {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => _sendAction(TrayMenuProtocol.actionPlayPause),
        child: Container(
          width: 36,
          height: 36,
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
              ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 22,
                  color: Colors.white,
                ),
        ),
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
    double size = 20,
  }) {
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: size, color: color),
          ),
        ),
      ),
    );
  }

  Widget _checkMark(bool checked) {
    return Icon(
      checked ? Icons.check_circle_rounded : Icons.circle_outlined,
      size: 17,
      color: checked ? _accent : _accent.withValues(alpha: 0.35),
    );
  }

  Widget _menuItem({
    required IconData icon,
    required String label,
    required Color textColor,
    required Color subTextColor,
    required Color hoverColor,
    required VoidCallback onTap,
    String shortcut = '',
    Widget? trailing,
  }) {
    return _HoverMenuItem(
      hoverColor: hoverColor,
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 18, color: subTextColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: _fontFamily.isEmpty ? null : _fontFamily,
                color: textColor,
                fontSize: 13,
              ),
            ),
          ),
          if (shortcut.isNotEmpty)
            Text(
              shortcut,
              style: TextStyle(color: subTextColor, fontSize: 10),
            ),
          if (trailing != null) ...[
            const SizedBox(width: 6),
            trailing,
          ],
        ],
      ),
    );
  }
}

class _HoverMenuItem extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final Color hoverColor;

  const _HoverMenuItem({
    required this.child,
    required this.onTap,
    required this.hoverColor,
  });

  @override
  State<_HoverMenuItem> createState() => _HoverMenuItemState();
}

class _HoverMenuItemState extends State<_HoverMenuItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 36,
          margin: const EdgeInsets.symmetric(horizontal: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _hovered ? widget.hoverColor : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}
