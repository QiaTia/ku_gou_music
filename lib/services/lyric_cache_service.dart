import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/song/song.dart';

/// 歌词缓存服务
/// 使用 GetStorage 以歌曲 hash 为 key 缓存歌词内容
class LyricCacheService {
  static final LyricCacheService _instance = LyricCacheService._internal();
  factory LyricCacheService() => _instance;
  LyricCacheService._internal();

  final _box = GetStorage('lyric_cache');

  /// 同一歌曲正在进行中的下载请求（播放页与状态栏歌词共用，避免并发重复取词）。
  final Map<String, Future<String?>> _inflight = {};

  /// 仅测试用于注入歌词下载结果，生产保持为 null。
  Future<String?> Function(String hash)? downloaderForTest;

  /// 缓存键前缀
  static const String _lyricKeyPrefix = 'lyric_';

  /// 生成缓存 key
  String _cacheKey(String hash) => '$_lyricKeyPrefix$hash';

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

  /// 保存歌词到缓存
  Future<void> saveLyric(String hash, String lyricContent) async {
    if (hash.isEmpty || lyricContent.isEmpty) return;
    await _box.write(_cacheKey(hash), lyricContent);
  }

  /// 缓存优先获取 LRC 歌词；同一 hash 并发调用共享同一个下载 Future。
  ///
  /// 参数与原先播放页歌词加载保持一致（只按 hash 搜索），成功获取后写入缓存。
  Future<String?> loadOrFetch(String hash) {
    if (hash.isEmpty) return Future.value(null);
    final cached = getLyric(hash);
    if (cached != null && cached.isNotEmpty) return Future.value(cached);

    final pending = _inflight[hash];
    if (pending != null) return pending;

    final future = _downloadAndCache(hash);
    _inflight[hash] = future;
    return future.whenComplete(() {
      if (identical(_inflight[hash], future)) {
        _inflight.remove(hash);
      }
    });
  }

  Future<String?> _downloadAndCache(String hash) async {
    final testDownloader = downloaderForTest;
    if (testDownloader != null) {
      final text = await testDownloader(hash);
      if (text != null && text.trim().isNotEmpty) {
        await saveLyric(hash, text);
      }
      return text;
    }

    try {
      final res = await searchLyrics(hash: hash);
      final candidates = (res.body?['candidates'] as List?) ?? [];
      if (candidates.isEmpty) return null;
      final first = candidates.first;
      if (first is! Map || first['id'] == null || first['accesskey'] == null) {
        return null;
      }
      final content = await getMusicLyrics(
        accesskey: first['accesskey'].toString(),
        id: first['id'].toString(),
        fmt: 'lrc',
      );
      final raw = content['content'];
      final text = raw is String ? raw : raw?.toString() ?? '';
      if (text.trim().isEmpty) return null;
      await saveLyric(hash, text);
      return text;
    } catch (_) {
      return null;
    }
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
