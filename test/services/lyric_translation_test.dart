import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/config/util.dart';
import 'package:ku_gou_music/services/krc_lyrics_parser.dart';
import 'package:ku_gou_music/services/lyric_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_lyric_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    await GetStorage.init('lyric_cache');
  });

  group('parseKrcLyrics', () {
    test('解析主歌词与 type=1 翻译歌词并保持时间戳对齐', () {
      final language = base64Encode(
        utf8.encode(
          jsonEncode({
            'content': [
              {
                'type': 1,
                'language': '中文',
                'lyricContent': [
                  ['夜店'],
                  ['不是最好的地方'],
                ],
              },
              {
                'type': 0,
                'language': 'romaji',
                'lyricContent': [
                  ['kurabu'],
                  ['isnt the best'],
                ],
              },
            ],
          }),
        ),
      );
      final krc = '''
[ti:Shape of You]
[ar:Ed Sheeran]
[language:$language]
[0,5000]<0,1000,0>The <1000,1000,0>club
[5000,4000]<0,1000,0>isn't <1000,1000,0>the best
''';
      final result = parseKrcLyrics(krc);
      expect(result, isNotNull);
      expect(result!.mainLrc, '[00:00.000]The club\n[00:05.000]isn\'t the best');
      expect(result.translationLrc, '[00:00.000]夜店\n[00:05.000]不是最好的地方');
      expect(result.romanizationLrc, '[00:00.000]kurabu\n[00:05.000]isnt the best');
    });

    test('无翻译段时仅返回主歌词', () {
      final result = parseKrcLyrics('[0,1000]<0,500,0>晴天\n[1000,1000]<0,500,0>故事');
      expect(result, isNotNull);
      expect(result!.mainLrc, '[00:00.000]晴天\n[00:01.000]故事');
      expect(result.translationLrc, isNull);
    });

    test('空内容或无法解析时返回 null', () {
      expect(parseKrcLyrics(''), isNull);
      expect(parseKrcLyrics('[ti:无歌词行]'), isNull);
    });
  });

  test('decodeLyrics 正确解压 KRC 数据', () {
    const krc = '[0,1000]<0,500,0>Hello\n';
    final compressed = const ZLibEncoder().encode(utf8.encode(krc));
    const enKey = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105];
    final payload = Uint8List(4 + compressed.length);
    payload.setRange(4, payload.length, compressed);
    for (var i = 4; i < payload.length; i++) {
      payload[i] ^= enKey[(i - 4) % enKey.length];
    }
    expect(decodeLyrics(base64Encode(payload)), krc);
  });

  test('LyricCacheService.loadOrFetchBundle 缓存主歌词与翻译歌词', () async {
    final cache = LyricCacheService();
    final hash = 'bundle_test_${DateTime.now().microsecondsSinceEpoch}';
    var calls = 0;
    cache.bundleDownloaderForTest = (h) async {
      calls++;
      return const LyricBundle(
        main: '[00:00.000]Hello',
        translation: '[00:00.000]你好',
      );
    };
    try {
      final first = await cache.loadOrFetchBundle(hash);
      expect(first?.main, '[00:00.000]Hello');
      expect(first?.translation, '[00:00.000]你好');
      expect(cache.getLyric(hash), '[00:00.000]Hello');
      expect(cache.getTranslation(hash), '[00:00.000]你好');

      final second = await cache.loadOrFetchBundle(hash);
      expect(second?.main, '[00:00.000]Hello');
      expect(second?.translation, '[00:00.000]你好');
      expect(calls, 1);
    } finally {
      cache.bundleDownloaderForTest = null;
    }
  });
}
