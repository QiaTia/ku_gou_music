import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:just_audio/just_audio.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/window_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart' show collectSongToLike;

const Map<String, PhysicalKeyboardKey> _physicalKeyMap = {
  'Space': PhysicalKeyboardKey.space,
  'Up': PhysicalKeyboardKey.arrowUp,
  'Down': PhysicalKeyboardKey.arrowDown,
  'Left': PhysicalKeyboardKey.arrowLeft,
  'Right': PhysicalKeyboardKey.arrowRight,
  'Esc': PhysicalKeyboardKey.escape,
  'Backspace': PhysicalKeyboardKey.backspace,
  'Delete': PhysicalKeyboardKey.delete,
  'Return': PhysicalKeyboardKey.enter,
  'Tab': PhysicalKeyboardKey.tab,
  'PageUp': PhysicalKeyboardKey.pageUp,
  'PageDown': PhysicalKeyboardKey.pageDown,
  'Home': PhysicalKeyboardKey.home,
  'End': PhysicalKeyboardKey.end,
  'A': PhysicalKeyboardKey.keyA,
  'B': PhysicalKeyboardKey.keyB,
  'C': PhysicalKeyboardKey.keyC,
  'D': PhysicalKeyboardKey.keyD,
  'E': PhysicalKeyboardKey.keyE,
  'F': PhysicalKeyboardKey.keyF,
  'G': PhysicalKeyboardKey.keyG,
  'H': PhysicalKeyboardKey.keyH,
  'I': PhysicalKeyboardKey.keyI,
  'J': PhysicalKeyboardKey.keyJ,
  'K': PhysicalKeyboardKey.keyK,
  'L': PhysicalKeyboardKey.keyL,
  'M': PhysicalKeyboardKey.keyM,
  'N': PhysicalKeyboardKey.keyN,
  'O': PhysicalKeyboardKey.keyO,
  'P': PhysicalKeyboardKey.keyP,
  'Q': PhysicalKeyboardKey.keyQ,
  'R': PhysicalKeyboardKey.keyR,
  'S': PhysicalKeyboardKey.keyS,
  'T': PhysicalKeyboardKey.keyT,
  'U': PhysicalKeyboardKey.keyU,
  'V': PhysicalKeyboardKey.keyV,
  'W': PhysicalKeyboardKey.keyW,
  'X': PhysicalKeyboardKey.keyX,
  'Y': PhysicalKeyboardKey.keyY,
  'Z': PhysicalKeyboardKey.keyZ,
  '0': PhysicalKeyboardKey.digit0,
  '1': PhysicalKeyboardKey.digit1,
  '2': PhysicalKeyboardKey.digit2,
  '3': PhysicalKeyboardKey.digit3,
  '4': PhysicalKeyboardKey.digit4,
  '5': PhysicalKeyboardKey.digit5,
  '6': PhysicalKeyboardKey.digit6,
  '7': PhysicalKeyboardKey.digit7,
  '8': PhysicalKeyboardKey.digit8,
  '9': PhysicalKeyboardKey.digit9,
  'F1': PhysicalKeyboardKey.f1,
  'F2': PhysicalKeyboardKey.f2,
  'F3': PhysicalKeyboardKey.f3,
  'F4': PhysicalKeyboardKey.f4,
  'F5': PhysicalKeyboardKey.f5,
  'F6': PhysicalKeyboardKey.f6,
  'F7': PhysicalKeyboardKey.f7,
  'F8': PhysicalKeyboardKey.f8,
  'F9': PhysicalKeyboardKey.f9,
  'F10': PhysicalKeyboardKey.f10,
  'F11': PhysicalKeyboardKey.f11,
  'F12': PhysicalKeyboardKey.f12,
  'num0': PhysicalKeyboardKey.numpad0,
  'num1': PhysicalKeyboardKey.numpad1,
  'num2': PhysicalKeyboardKey.numpad2,
  'num3': PhysicalKeyboardKey.numpad3,
  'num4': PhysicalKeyboardKey.numpad4,
  'num5': PhysicalKeyboardKey.numpad5,
  'num6': PhysicalKeyboardKey.numpad6,
  'num7': PhysicalKeyboardKey.numpad7,
  'num8': PhysicalKeyboardKey.numpad8,
  'num9': PhysicalKeyboardKey.numpad9,
  'numdec': PhysicalKeyboardKey.numpadDecimal,
  'numadd': PhysicalKeyboardKey.numpadAdd,
  'numsub': PhysicalKeyboardKey.numpadSubtract,
  'nummult': PhysicalKeyboardKey.numpadMultiply,
  'numdiv': PhysicalKeyboardKey.numpadDivide,
  '-': PhysicalKeyboardKey.minus,
  '=': PhysicalKeyboardKey.equal,
  '[': PhysicalKeyboardKey.bracketLeft,
  ']': PhysicalKeyboardKey.bracketRight,
  '\\': PhysicalKeyboardKey.backslash,
  ';': PhysicalKeyboardKey.semicolon,
  "'": PhysicalKeyboardKey.quote,
  '`': PhysicalKeyboardKey.backquote,
  ',': PhysicalKeyboardKey.comma,
  '.': PhysicalKeyboardKey.period,
  '/': PhysicalKeyboardKey.slash,
};

/// 将设置中保存的快捷键文本（如 `Alt+Ctrl+Left`）解析为系统全局热键。
HotKey? parseHotKeyShortcut(String shortcut) {
  final parts = shortcut
      .split('+')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.length < 2) return null;

  final keyToken = parts.removeLast();
  final modifiers = <HotKeyModifier>[];
  for (final token in parts) {
    switch (token.toLowerCase()) {
      case 'ctrl':
      case 'control':
        modifiers.add(HotKeyModifier.control);
        break;
      case 'alt':
        modifiers.add(HotKeyModifier.alt);
        break;
      case 'shift':
        modifiers.add(HotKeyModifier.shift);
        break;
      case 'meta':
      case 'win':
      case 'cmd':
      case 'command':
        modifiers.add(HotKeyModifier.meta);
        break;
      default:
        return null;
    }
  }
  if (modifiers.isEmpty) return null;

  final key =
      _physicalKeyMap[keyToken] ?? _physicalKeyMap[keyToken.toUpperCase()];
  if (key == null) return null;
  return HotKey(
    key: key,
    modifiers: modifiers,
    scope: HotKeyScope.system,
  );
}

/// 全局快捷键服务：监听设置中的快捷键映射，注册/更新系统级热键并执行对应动作。
class GlobalShortcutService extends GetxService {
  SettingsController? _settings;
  Worker? _worker;
  bool _initialized = false;

  @override
  void onInit() {
    super.onInit();
    if (!WindowService.isDesktop) return;
    if (!Get.isRegistered<SettingsController>()) return;
    _settings = Get.find<SettingsController>();
    _initialized = true;
    _worker = ever(_settings!.shortcuts, (_) => unawaited(registerAll()));
    unawaited(registerAll());
  }

  /// 重新注册全部全局快捷键（设置变更后实时更新）
  Future<void> registerAll() async {
    if (!_initialized) return;
    try {
      await hotKeyManager.unregisterAll();
    } catch (_) {}
    final shortcuts = _settings?.shortcuts ?? const <String, String>{};
    for (final entry in shortcuts.entries) {
      final combo = entry.value.trim();
      if (combo.isEmpty) continue;
      final hotKey = parseHotKeyShortcut(combo);
      if (hotKey == null) continue;
      try {
        await hotKeyManager.register(
          hotKey,
          keyDownHandler: (_) => _handleAction(entry.key),
        );
      } catch (e) {
        debugPrint('注册全局快捷键失败 ${entry.key} = $combo: $e');
      }
    }
  }

  void _handleAction(String action) {
    try {
      switch (action) {
        case 'mainWindow':
          unawaited(WindowService.instance.toggleMainWindow());
          break;
        case 'quitApp':
          unawaited(WindowService.instance.exitApp());
          break;
        case 'prevTrack':
          unawaited(Get.find<MusicController>().previousSong());
          break;
        case 'nextTrack':
          unawaited(Get.find<MusicController>().nextSong());
          break;
        case 'playPause':
          unawaited(Get.find<MusicController>().togglePlayPause());
          break;
        case 'volumeUp':
          _changeVolume(0.05);
          break;
        case 'volumeDown':
          _changeVolume(-0.05);
          break;
        case 'mute':
          unawaited(Get.find<AudioService>().toggleMute());
          break;
        case 'like':
          final song = Get.find<MusicController>().currentSong;
          if (song != null) unawaited(collectSongToLike(song));
          break;
        case 'mode':
          _cyclePlayMode();
          break;
        case 'toggleDesktopLyrics':
          _toggleDesktopLyrics();
          break;
      }
    } catch (e) {
      debugPrint('执行全局快捷键动作失败 $action: $e');
    }
  }

  void _changeVolume(double delta) {
    final music = Get.find<MusicController>();
    unawaited(music.setVolume((music.volume + delta).clamp(0.0, 1.0)));
  }

  void _cyclePlayMode() {
    final music = Get.find<MusicController>();
    final next = switch (music.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    unawaited(music.setLoopMode(next));
  }

  void _toggleDesktopLyrics() {
    final settings = Get.find<SettingsController>();
    final next = settings.values['desktopLyrics'] == 'on' ? 'off' : 'on';
    settings.setValue('desktopLyrics', next);
  }

  @override
  void onClose() {
    _worker?.dispose();
    _worker = null;
    if (_initialized) {
      _initialized = false;
      unawaited(hotKeyManager.unregisterAll().catchError((_) {}));
    }
    super.onClose();
  }
}
