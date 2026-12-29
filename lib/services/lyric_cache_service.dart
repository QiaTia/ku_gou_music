import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/song/song.dart';
import 'package:ku_gou_music/services/krc_lyrics_parser.dart';

/// 一首歌的歌词数据：主歌词 + 可选翻译歌词（均转换为标准 LRC 文本）。
class LyricBundle {
  final String? main;
  final String? translation;

  const LyricBundle({this.main, this.translation});

  bool get hasMain => main != null && main!.isNotEmpty;
  bool get hasTranslation => translation != null && translation!.isNotEmpty;
}

/// 歌词缓存服务
/// 使用 GetStorage 以歌曲 hash 为 key 缓存歌词内容
class LyricCacheService {
  static final LyricCacheService _instance = LyricCacheService._internal();
  factory LyricCacheService() => _instance;
  LyricCacheService._internal();

  final _box = GetStorage('lyric_cache');

  /// 同一歌曲正在进行中的下载请求（播放页与状态栏歌词共用，避免并发重复取词）。
  final Map<String, Future<LyricBundle?>> _inflight = {};

  /// 仅测试用于注入歌词下载结果，生产保持为 null。
  Future<String?> Function(String hash)? downloaderForTest;

  /// 仅测试用于注入主歌词 + 翻译歌词下载结果，生产保持为 null。
  Future<LyricBundle?> Function(String hash)? bundleDownloaderForTest;

  /// 缓存键前缀
  static const String _lyricKeyPrefix = 'lyric_';
  static const String _translationKeyPrefix = 'translation_';
  static const String _checkedKeyPrefix = 'checked_';

  /// 生成缓存 key
  String _cacheKey(String hash) => '$_lyricKeyPrefix$hash';
  String _translationKey(String hash) => '$_translationKeyPrefix$hash';
  String _checkedKey(String hash) => '$_checkedKeyPrefix$hash';

  /// 获取缓存的歌词
  /// 返回歌词内容，如果没有缓存则返回 null
  String? getLyric(String hash) {
    if (hash.isEmpty) return null;
    try {
      final cached = _box.read<String>(_cacheKey(hash));
      return cached;
    } catch (e) {
      return null;
    }
  }

  /// 获取缓存的翻译歌词，没有则返回 null
  String? getTranslation(String hash) {
    if (hash.isEmpty) return null;
    try {
      final cached = _box.read<String>(_translationKey(hash));
      return cached;
    } catch (e) {
      return null;
    }
  }

  /// 保存歌词到缓存
  Future<void> saveLyric(String hash, String lyricContent) async {
    if (hash.isEmpty || lyricContent.isEmpty) return;
    await _box.write(_cacheKey(hash), lyricContent);
  }

  /// 保存翻译歌词到缓存
  Future<void> saveTranslation(String hash, String translationContent) async {
    if (hash.isEmpty || translationContent.isEmpty) return;
    await _box.write(_translationKey(hash), translationContent);
  }

  Future<void> removeTranslation(String hash) async {
    if (hash.isEmpty) return;
    try {
      await _box.remove(_translationKey(hash));
    } catch (_) {
      // 忽略缓存删除失败
    }
  }

  bool _isTranslationChecked(String hash) {
    try {
      return _box.read<bool>(_checkedKey(hash)) == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _markTranslationChecked(String hash) async {
    try {
      await _box.write(_checkedKey(hash), true);
    } catch (_) {
      // 忽略缓存写入失败
    }
  }

  /// 缓存优先获取 LRC 歌词；同一 hash 并发调用共享同一个下载 Future。
  ///
  /// 已有主歌词缓存时立即返回，不阻塞状态栏歌词/桌面歌词等调用方。
  Future<String?> loadOrFetch(String hash) async {
    if (hash.isEmpty) return null;
    final cached = getLyric(hash);
    if (cached != null && cached.isNotEmpty) return cached;

    final bundle = await loadOrFetchBundle(hash);
    return bundle?.main;
  }

  /// 缓存优先获取主歌词 + 翻译歌词；同一 hash 并发调用共享同一个下载 Future。
  ///
  /// 优先请求 KRC 候选并解析 `[language:]` 翻译，失败或无 KRC 时回退 LRC。
  Future<LyricBundle?> loadOrFetchBundle(String hash) {
    if (hash.isEmpty) return Future.value(null);
    final cached = getLyric(hash);
    if (cached != null && cached.isNotEmpty && _isTranslationChecked(hash)) {
      return Future.value(
        LyricBundle(main: cached, translation: getTranslation(hash)),
      );
    }

    final pending = _inflight[hash];
    if (pending != null) return pending;

    final future = _downloadBundleAndCache(hash);
    _inflight[hash] = future;
    return future.whenComplete(() {
      if (identical(_inflight[hash], future)) {
        _inflight.remove(hash);
      }
    }).then((bundle) {
      if (bundle != null && bundle.hasMain) return bundle;
      if (cached != null && cached.isNotEmpty) {
        return LyricBundle(main: cached, translation: getTranslation(hash));
      }
      return bundle;
    });
  }

  Future<LyricBundle?> _downloadBundleAndCache(String hash) async {
    final testBundleDownloader = bundleDownloaderForTest;
    if (testBundleDownloader != null) {
      final bundle = await testBundleDownloader(hash);
      if (bundle != null && bundle.hasMain) {
        await saveLyric(hash, bundle.main!);
        if (bundle.hasTranslation) {
          await saveTranslation(hash, bundle.translation!);
        }
        await _markTranslationChecked(hash);
      }
      return bundle;
    }

    final testDownloader = downloaderForTest;
    if (testDownloader != null) {
      final text = await testDownloader(hash);
      if (text != null && text.trim().isNotEmpty) {
        await saveLyric(hash, text);
        return LyricBundle(main: text);
      }
      return null;
    }

    final cachedMain = getLyric(hash);
    final cachedTranslation = getTranslation(hash);
    try {
      final res = await searchLyrics(hash: hash);
      final candidates = (res.body?['candidates'] as List?) ?? const [];
      final valid = candidates
          .whereType<Map>()
          .where((c) => c['id'] != null && c['accesskey'] != null)
          .toList();
      if (valid.isEmpty) {
        return _cachedBundleOrNull(cachedMain, cachedTranslation);
      }

      final krcCandidate = _firstWhereOrNull(
        valid,
        (c) => c['contenttype'] == 0 || c['contenttype'] == '0',
      );
      var krcChecked = false;
      if (krcCandidate != null) {
        try {
          final content = await getMusicLyrics(
            accesskey: krcCandidate['accesskey'].toString(),
            id: krcCandidate['id'].toString(),
            fmt: 'krc',
          );
          krcChecked = true;
          final raw = content['content'];
          final krcText = raw is String ? raw : raw?.toString() ?? '';
          final parsed = parseKrcLyrics(krcText);
          if (parsed != null) {
            await saveLyric(hash, parsed.mainLrc);
            final translation = parsed.translationLrc;
            if (translation != null && translation.trim().isNotEmpty) {
              await saveTranslation(hash, translation);
            } else {
              await removeTranslation(hash);
            }
            await _markTranslationChecked(hash);
            return LyricBundle(
              main: parsed.mainLrc,
              translation: translation,
            );
          }
        } catch (_) {
          // KRC 拉取失败，继续回退 LRC
        }
      }

      final lrcCandidate =
          _firstWhereOrNull(
            valid,
            (c) => c['contenttype'] != 0 && c['contenttype'] != '0',
          ) ??
          valid.first;
      try {
        final content = await getMusicLyrics(
          accesskey: lrcCandidate['accesskey'].toString(),
          id: lrcCandidate['id'].toString(),
          fmt: 'lrc',
        );
        final raw = content['content'];
        final text = raw is String ? raw : raw?.toString() ?? '';
        if (text.trim().isNotEmpty) {
          await saveLyric(hash, text);
          if (krcCandidate == null || krcChecked) {
            await _markTranslationChecked(hash);
          }
          return LyricBundle(main: text, translation: getTranslation(hash));
        }
      } catch (_) {
        // LRC 拉取失败
      }
      return _cachedBundleOrNull(cachedMain, cachedTranslation);
    } catch (_) {
      return _cachedBundleOrNull(cachedMain, cachedTranslation);
    }
  }

  LyricBundle? _cachedBundleOrNull(String? main, String? translation) {
    if (main == null || main.isEmpty) return null;
    return LyricBundle(main: main, translation: translation);
  }

  T? _firstWhereOrNull<T>(List<T> list, bool Function(T) test) {
    for (final item in list) {
      if (test(item)) return item;
    }
    return null;
  }

  /// 检查是否有缓存
  bool hasLyric(String hash) {
    if (hash.isEmpty) return false;
    return _box.read<String>(_cacheKey(hash)) != null;
  }

  /// 清除所有歌词缓存
  Future<void> clearAll() async {
    await _box.erase();
  }

  /// 获取缓存大小（字节数，近似值）
  int getCacheSize() {
    var size = 0;
    final keys = _box.getKeys();
    for (final key in keys) {
      final value = _box.read<String>(key);
      if (value != null) {
        size += value.length;
      }
    }
    return size;
  }
}
