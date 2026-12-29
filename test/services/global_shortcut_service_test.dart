import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:ku_gou_music/models/settings/settings_model.dart';
import 'package:ku_gou_music/services/global_shortcut_service.dart';

void main() {
  test('默认全局快捷键配置均可解析为系统级热键', () {
    final configs = buildShortcutConfigs();
    expect(configs, isNotEmpty);
    for (final entry in configs.entries) {
      final hotKey = parseHotKeyShortcut(entry.value.defaultValue);
      expect(
        hotKey,
        isNotNull,
        reason: '${entry.key} = ${entry.value.defaultValue}',
      );
      expect(hotKey!.scope, HotKeyScope.system);
      expect(hotKey.modifiers, isNotEmpty);
    }
  });

  test('解析组合键修饰符与按键（大小写不敏感）', () {
    final hotKey = parseHotKeyShortcut('ctrl+shift+q');
    expect(hotKey, isNotNull);
    expect(hotKey!.key, PhysicalKeyboardKey.keyQ);
    expect(
      hotKey.modifiers,
      containsAll([HotKeyModifier.control, HotKeyModifier.shift]),
    );

    final arrow = parseHotKeyShortcut('Alt+Ctrl+Left');
    expect(arrow!.key, PhysicalKeyboardKey.arrowLeft);
    expect(
      arrow.modifiers,
      containsAll([HotKeyModifier.alt, HotKeyModifier.control]),
    );

    final num = parseHotKeyShortcut('Alt+Ctrl+num5');
    expect(num!.key, PhysicalKeyboardKey.numpad5);
  });

  test('非法快捷键返回 null', () {
    expect(parseHotKeyShortcut(''), isNull);
    expect(parseHotKeyShortcut('Ctrl'), isNull);
    expect(parseHotKeyShortcut('Q'), isNull);
    expect(parseHotKeyShortcut('Ctrl+UnknownKey'), isNull);
    expect(parseHotKeyShortcut('BadModifier+A'), isNull);
  });
}
