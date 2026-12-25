import '../request/request.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/config/util.dart';
import 'package:ku_gou_music/models/search/search_song_response.dart';
import 'package:ku_gou_music/models/search/search_song_info.dart';
import 'package:ku_gou_music/models/search/search_special_response.dart';
import 'package:ku_gou_music/models/search/search_album_response.dart';
import 'package:ku_gou_music/models/search/search_mv_response.dart';
import 'package:ku_gou_music/models/search/search_author_response.dart';
import 'package:ku_gou_music/models/search/search_lyric_response.dart';
import 'package:ku_gou_music/models/search/search_complex_response.dart';

/// 搜索接口（complexsearch.kugou.com）
///
/// 不同 type 的搜索接口返回结构完全不同，因此按类型拆分为独立函数：
/// - 单曲: /v2/search/song（大写字段 ID/SongName/...）
/// - 歌单: /v1/search/special（小写字段 specialid/specialname/...）
/// - 专辑: /v1/search/album（小写字段 albumid/albumname/...）
/// - MV: /v1/search/mv（大写字段 MvID/MvName/Pic/...）
/// - 歌手: /v1/search/author（大写字段 AuthorId/AuthorName/...）
/// - 歌词: /v1/search/lyric（大写字段 LyricID/SongName/...）
///
/// 使用 Web 端签名（platform=WebFilter + appid=1014）匿名请求，
/// 无需设备注册（dfid=-）与登录 token。
const _searchHost = 'https://complexsearch.kugou.com';

/// Web 端搜索通用参数
Map<String, String> _webSearchParams(String keywords, int page, int pagesize) {
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  return {
    'keyword': keywords,
    'page': page.toString(),
    'pagesize': pagesize.toString(),
    'bitrate': '0',
    'isfuzzy': '0',
    'tag': 'em',
    'inputtype': '0',
    'platform': 'WebFilter',
    'userid': '-1',
    'clientver': '2000',
    'iscorrection': '1',
    'privilege_filter': '0',
    'srcappid': '2919',
    'clienttime': timestamp.toString(),
    'mid': cryptoMd5('search_mid_$timestamp'),
    'uuid': cryptoMd5('search_uuid_$timestamp'),
    'dfid': '-',
    'appid': '1014',
  };
}

/// 发起 Web 端搜索请求，返回响应中的 data 部分
Future<Map<String, dynamic>> _webSearch(
  String type,
  String keywords,
  int page,
  int pagesize,
) async {
  final res = await createRequest(
    RequestOptions(
      url: '/${type == 'song' ? 'v2' : 'v1'}/search/$type',
      baseURL: _searchHost,
      method: 'GET',
      params: _webSearchParams(keywords, page, pagesize),
      encryptType: 'web',
      clearDefaultParams: true,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
        'Referer': 'https://www.kugou.com/',
      },
    ),
  ).timeout(const Duration(seconds: 15));

  final body = res.body;
  if (body is Map<String, dynamic> && body['status'] == 1) {
    final data = body['data'];
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
  }
  throw Exception('搜索$type失败: ${body is Map ? body['error_code'] : body}'.tr);
}

/// 搜索单曲
Future<SearchSongResponse> searchSong(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('song', keywords, page, pagesize);
  return SearchSongResponse.fromJson(data);
}

/// 搜索歌单
Future<SearchSpecialResponse> searchSpecial(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('special', keywords, page, pagesize);
  return SearchSpecialResponse.fromJson(data);
}

/// 搜索专辑
Future<SearchAlbumResponse> searchAlbum(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('album', keywords, page, pagesize);
  return SearchAlbumResponse.fromJson(data);
}

/// 搜索MV
Future<SearchMvResponse> searchMv(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('mv', keywords, page, pagesize);
  return SearchMvResponse.fromJson(data);
}

/// 搜索歌手
Future<SearchAuthorResponse> searchAuthor(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('author', keywords, page, pagesize);
  return SearchAuthorResponse.fromJson(data);
}

/// 搜索歌词
Future<SearchLyricResponse> searchLyric(
  String keywords, [
  int page = 1,
  int pagesize = 30,
]) async {
  final data = await _webSearch('lyric', keywords, page, pagesize);
  return SearchLyricResponse.fromJson(data);
}

/// 综合搜索
///
/// 原 App 端 `/v6/search/complex`（AndroidFilter + 安卓签名）在酷狗侧已返回
/// `error_code=20006 (err signature)` 与全空分组，这里改为并行请求 Web 端各分类接口
/// 并聚合成 `SearchComplexResponse` 分组结构；个别分类失败不影响其他分组展示。
Future<SearchComplexResponse> searchComplex(
  String keywords, [
  int page = 1,
  int? pagesize,
]) async {
  final songSize = pagesize ?? 30;
  final groupSize = songSize.clamp(10, 20);

  Future<Map<String, dynamic>?> safeSearch(String type, int size) async {
    try {
      return await _webSearch(type, keywords, page, size);
    } catch (_) {
      return null;
    }
  }

  final results = await Future.wait([
    safeSearch('song', songSize),
    safeSearch('special', groupSize),
    safeSearch('album', groupSize),
    safeSearch('mv', groupSize),
    safeSearch('author', groupSize),
  ]);

  if (results.every((r) => r == null)) {
    throw Exception('搜索失败'.tr);
  }

  List<dynamic> rawList(int index) {
    final data = results[index];
    final list = data?['lists'];
    return list is List ? list : const [];
  }

  int totalOf(int index) {
    final total = results[index]?['total'];
    if (total is int) return total;
    return int.tryParse('$total') ?? 0;
  }

  // Web 歌单原始字段中 abtags/theme 等可能是 List，统一映射为 SearchCollectInfo 兼容结构
  final collectItems = rawList(1)
      .whereType<Map>()
      .map(
        (m) => <String, dynamic>{
          'specialid': m['specialid'] ?? 0,
          'specialname': m['specialname']?.toString() ?? '',
          'img': m['img']?.toString() ?? '',
          'intro': m['intro']?.toString() ?? '',
          'song_count': m['song_count'] ?? 0,
          'play_count': m['play_count']?.toString() ?? '',
          'nickname': m['nickname']?.toString() ?? '',
          'gid': m['gid']?.toString() ?? '',
        },
      )
      .toList();

  final groups = <SearchComplexGroup>[
    SearchComplexGroup(type: 'song', total: totalOf(0), lists: rawList(0)),
    SearchComplexGroup(type: 'collect', total: totalOf(1), lists: collectItems),
    SearchComplexGroup(type: 'album', total: totalOf(2), lists: rawList(2)),
    SearchComplexGroup(type: 'mv', total: totalOf(3), lists: rawList(3)),
    SearchComplexGroup(type: 'author', total: totalOf(4), lists: rawList(4)),
  ];

  return SearchComplexResponse(lists: groups);
}

/// 专辑歌曲列表结果
class AlbumSongsResult {
  final List<SearchSongInfo> songs;
  final int total;

  const AlbumSongsResult({required this.songs, required this.total});
}

/// 获取专辑歌曲列表（酷狗移动端公开 v3 接口，无需登录与签名）
///
/// 上游返回 `data.info` 项字段：`hash`/`filename`（歌手 - 歌名）/`duration`（秒）/
/// `mvhash`/`sqhash`/`320hash`/`audio_id`/`trans_param.union_cover` 等。
Future<AlbumSongsResult> getAlbumSongs(
  int albumId, {
  int page = 1,
  int pagesize = 60,
}) async {
  final res = await createRequest(
    RequestOptions(
      url: '/api/v3/album/song',
      // mobilecdnbj.kugou.com 的 HTTPS 证书域名不匹配会导致握手失败，需使用 HTTP
      baseURL: 'http://mobilecdnbj.kugou.com',
      method: 'GET',
      params: {
        'albumid': albumId.toString(),
        'page': page.toString(),
        'pagesize': pagesize.toString(),
      },
      clearDefaultParams: true,
      notSignature: true,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36',
      },
    ),
  ).timeout(const Duration(seconds: 15));

  final body = res.body;
  if (body is! Map || body['status'] != 1) {
    throw Exception('获取专辑歌曲失败'.tr);
  }
  final data = body['data'];
  if (data is! Map) {
    return const AlbumSongsResult(songs: [], total: 0);
  }
  final rawList = data['info'] is List ? data['info'] as List : const [];
  final total = data['total'] is num
      ? (data['total'] as num).toInt()
      : int.tryParse('${data['total']}') ?? rawList.length;

  final songs = <SearchSongInfo>[];
  for (final item in rawList) {
    if (item is! Map) continue;
    final fileName = item['filename']?.toString() ?? '';
    final sep = fileName.indexOf(' - ');
    final artist = sep >= 0 ? fileName.substring(0, sep) : '';
    final title = sep >= 0 ? fileName.substring(sep + 3) : fileName;
    final transParam = item['trans_param'];
    final cover = transParam is Map
        ? transParam['union_cover']?.toString() ?? ''
        : '';
    songs.add(
      SearchSongInfo(
        id: int.tryParse('${item['audio_id']}') ?? 0,
        songName: title,
        singerName: artist,
        fileHash: item['hash']?.toString() ?? '',
        duration: int.tryParse('${item['duration']}') ?? 0,
        image: cover,
        mvHash: item['mvhash']?.toString() ?? '',
        sqFileHash: item['sqhash']?.toString() ?? '',
        hqFileHash: item['320hash']?.toString() ?? '',
        privilege: int.tryParse('${item['privilege']}') ?? 0,
      ),
    );
  }
  return AlbumSongsResult(songs: songs, total: total);
}
