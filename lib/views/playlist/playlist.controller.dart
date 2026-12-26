import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/playlist/playlist.dart';
import 'package:ku_gou_music/api/top/top.dart';
import 'package:ku_gou_music/api/user/user.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/utils/utils.dart';

class SongItemStruct {
  /// 歌曲hash
  String hash;

  /// 歌曲名
  String name;

  /// 歌曲id
  int audio_id;

  /// 歌曲封面
  String cover;

  /// 歌曲mvhash
  String mvhash;

  /// 歌曲时间
  int timelen;

  /// 原始名称
  String origin_name;

  /// 歌词作者
  String author;

  /// 专辑名称
  String album;

  /// 歌单文件 id（用于移除等操作）
  int fileid;

  int privilege;

  /// SQ码率
  bool is_sq;

  /// HQ码率
  bool is_hq;

  SongItemStruct({
    required this.hash,
    required this.audio_id,
    required this.timelen,
    required this.mvhash,
    required this.origin_name,
    required this.privilege,
    required this.author,
    required this.is_hq,
    required this.name,
    required this.is_sq,
    required this.cover,
    this.album = '',
    this.fileid = 0,
  });

  static int _toInt(dynamic value, [int fallback = 0]) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  factory SongItemStruct.fromJson(Map<String, dynamic> json) {
    final originName = (json['name'] ?? json['audio_name'] ?? '').toString();
    var name = (json['audio_name'] as String?) ?? '';
    var author = (json['author_name'] as String?) ?? '';

    if (name.isEmpty) {
      // 优先按「歌手 - 歌名」拆分，避免歌名内部含 '-' 被错误截断
      var sep = originName.indexOf(' - ');
      var sepLen = 3;
      if (sep < 0) {
        sep = originName.indexOf('-');
        sepLen = 1;
      }
      if (sep > 0) {
        author = originName.substring(0, sep).trim();
        name = originName.substring(sep + sepLen).trim();
      } else {
        name = originName.trim();
      }
    }

    final albumInfo = json['albuminfo'];
    var album = '';
    if (albumInfo is Map) {
      album = (albumInfo['name'] ?? albumInfo['album_name'] ?? '').toString();
    }
    if (album.isEmpty) {
      album = (json['album_name'] ?? json['albumName'] ?? '').toString();
    }

    List<dynamic> goods = json['relate_goods'] is List
        ? json['relate_goods'] as List<dynamic>
        : const [];

    return SongItemStruct(
      hash: (json['hash'] ?? '').toString(),
      audio_id: _toInt(json['audio_id']),
      timelen: _toInt(json['timelen']),
      mvhash: (json['mvhash'] ?? '').toString(),
      origin_name: originName,
      privilege: _toInt(json['privilege']),
      name: name,
      author: author,
      album: album,
      fileid: _toInt(json['fileid']),
      is_sq:
          goods.length > 2 ||
          (json['hash_flac']?.toString().isNotEmpty ?? false),
      is_hq:
          goods.length > 1 ||
          (json['hash_320']?.toString().isNotEmpty ?? false),
      cover: json['cover'] is String
          ? getImageUri(json['cover'] as String, size: 240)
          : '',
    );
  }

  /// 序列化为本地持久化格式（供播放队列恢复使用）
  Map<String, dynamic> toJson() => {
    'hash': hash,
    'name': name,
    'audio_id': audio_id,
    'cover': cover,
    'mvhash': mvhash,
    'timelen': timelen,
    'origin_name': origin_name,
    'author': author,
    'album': album,
    'fileid': fileid,
    'privilege': privilege,
    'is_sq': is_sq,
    'is_hq': is_hq,
  };

  /// 从本地持久化格式还原（与 [toJson] 对应，不做接口字段推导）
  factory SongItemStruct.fromStorageJson(Map<String, dynamic> json) {
    return SongItemStruct(
      hash: (json['hash'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      audio_id: _toInt(json['audio_id']),
      cover: (json['cover'] ?? '').toString(),
      mvhash: (json['mvhash'] ?? '').toString(),
      timelen: _toInt(json['timelen']),
      origin_name: (json['origin_name'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      album: (json['album'] ?? '').toString(),
      fileid: _toInt(json['fileid']),
      privilege: _toInt(json['privilege']),
      is_sq: json['is_sq'] == true,
      is_hq: json['is_hq'] == true,
    );
  }
}

class PlaylistController extends GetxController {
  final RxList<SongItemStruct> playlist = <SongItemStruct>[].obs;

  final Rx<PlaylistModel> playListInfo = PlaylistModel().obs;

  /// 接口声明的歌曲总数（歌单可能超过单页 100 首）
  final RxInt totalCount = 0.obs;

  /// 更新/发布日期（已格式化）
  final RxString updateDate = ''.obs;

  /// 首屏是否正在加载
  final RxBool isInitialLoading = false.obs;

  /// 后续分页是否加载中
  final RxBool isLoadingMore = false.obs;

  /// 是否加载失败（歌单ID格式不被接口接受、无权限、网络异常等）
  final RxBool isFailed = false.obs;

  /// 当前歌单是否已收藏（对应 Vue 的 isPlaylistFavorited）
  final RxBool isFavorited = false.obs;

  /// 收藏状态刷新中
  final RxBool isTogglingFavorite = false.obs;

  /// 歌单内搜索关键词
  final RxString searchQuery = ''.obs;

  /// 排序字段：default / name / author / album / time
  final RxString sortField = 'default'.obs;

  /// 是否升序
  final RxBool sortAscending = true.obs;

  String? _loadedId;
  Future<void>? _loadingFuture;

  List<Map<String, dynamic>> _collected = [];

  GetStorage get _box => GetStorage();

  /// 过滤与排序后的展示列表（不修改原始队列顺序）
  List<SongItemStruct> get displayPlaylist {
    final query = searchQuery.value.trim().toLowerCase();
    final field = sortField.value;
    final asc = sortAscending.value;

    var list = playlist.where((song) {
      if (query.isEmpty) return true;
      return song.name.toLowerCase().contains(query) ||
          song.author.toLowerCase().contains(query) ||
          song.album.toLowerCase().contains(query);
    }).toList();

    if (field == 'default') return list;

    int compare(SongItemStruct a, SongItemStruct b) {
      switch (field) {
        case 'name':
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'author':
          return a.author.toLowerCase().compareTo(b.author.toLowerCase());
        case 'album':
          return a.album.toLowerCase().compareTo(b.album.toLowerCase());
        case 'time':
          return a.timelen.compareTo(b.timelen);
      }
      return 0;
    }

    list.sort((a, b) => asc ? compare(a, b) : compare(b, a));
    return list;
  }

  /// 切换排序字段；再次点击同一字段切换升降序
  void toggleSort(String field) {
    if (sortField.value == field) {
      sortAscending.value = !sortAscending.value;
    } else {
      sortField.value = field;
      sortAscending.value = true;
    }
  }

  void resetSort() {
    sortField.value = 'default';
    sortAscending.value = true;
  }

  /// 初始化收藏状态（进入歌单详情时调用）
  void initCollection(String gid) {
    final saved = _box.read('collectedPlaylists');
    _collected = saved is List
        ? saved
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .where((e) => e['gid'] is String && e['listid'] is int)
              .toList()
        : [];
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (isClosed) return;
      isFavorited.value = _collected.any((e) => e['gid'] == gid);
    });
  }

  /// 收藏/取消收藏歌单（对应 Vue 的 toggleFavorite）
  Future<void> toggleFavorite({
    required String gid,
    required String name,
  }) async {
    if (userInstance.userid == 0) {
      Get.snackbar('提示'.tr, '请先登录'.tr, snackPosition: SnackPosition.BOTTOM);
      return;
    }
    if (isTogglingFavorite.value) return;
    isTogglingFavorite.value = true;
    try {
      if (isFavorited.value) {
        final record = _collected.firstWhere(
          (e) => e['gid'] == gid,
          orElse: () => <String, dynamic>{},
        );
        final listid = record['listid'];
        if (listid is int) {
          final body = await deletePlaylist(listid: listid);
          if (body['status'] == 1) {
            _collected.removeWhere((e) => e['gid'] == gid);
            _box.write('collectedPlaylists', _collected);
            isFavorited.value = false;
            Get.snackbar(
              '提示'.tr,
              '取消收藏成功'.tr,
              snackPosition: SnackPosition.BOTTOM,
            );
          } else {
            throw Exception(body['error_code'] ?? '操作失败'.tr);
          }
        }
      } else {
        final res = await collectPlaylist(name: name, listCreateGid: gid);
        final status = res.body?['status'];
        if (status == 1) {
          final listid = res.body?['data']?['info']?['listid'];
          if (listid is int) {
            _collected.add({'gid': gid, 'listid': listid});
            _box.write('collectedPlaylists', _collected);
          }
          isFavorited.value = true;
          Get.snackbar('提示'.tr, '收藏成功'.tr, snackPosition: SnackPosition.BOTTOM);
        } else {
          throw Exception(res.body?['error_code'] ?? '收藏失败'.tr);
        }
      }
    } catch (_) {
      Get.snackbar(
        '提示'.tr,
        isFavorited.value ? '取消收藏失败'.tr : '收藏失败'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isTogglingFavorite.value = false;
    }
  }

  /// 加载歌单详情（自动分页拉取全部歌曲，同一歌单并发/重复调用自动去重）
  Future<void> loadPlaylist(String id, {bool force = false}) {
    if (!force && _loadingFuture != null) return _loadingFuture!;
    if (!force && _loadedId == id && playlist.isNotEmpty && !isFailed.value) {
      return Future.value();
    }
    final future = _doLoad(id);
    _loadingFuture = future;
    return future.whenComplete(() {
      if (identical(_loadingFuture, future)) _loadingFuture = null;
    });
  }

  Future<void> refreshPlaylist(String id) => loadPlaylist(id, force: true);

  Future<void> _doLoad(String id) async {
    isFailed.value = false;
    initCollection(id);
    isInitialLoading.value = playlist.isEmpty;
    try {
      const pageSize = 100;
      final res = await getPlaylistTrackAll(id, 1, pageSize);
      if (isClosed) return;
      final body = res.body;
      final errorCode = body?['error_code'];
      final data = body?['data'];
      if (data is! Map || data['songs'] is! List) {
        _markFailed(id, errorCode);
        return;
      }

      final songs = data['songs'] as List;
      final parsedFirst = _parseSongs(songs);
      final info = data['list_info'];
      if (info is Map) {
        playListInfo.value = PlaylistModel.fromJson(
          Map<String, dynamic>.from(info),
        );
        totalCount.value = _parseTotalCount(info, fallback: parsedFirst.length);
        updateDate.value = _parseDateText(info);
      } else {
        totalCount.value = parsedFirst.length;
      }

      if (parsedFirst.isEmpty) {
        // 空歌单不是请求失败，展示空态即可
        playlist.clear();
        _loadedId = id;
        isInitialLoading.value = false;
        if (totalCount.value == 0) totalCount.value = 0;
        return;
      }

      playlist.assignAll(parsedFirst);
      _loadedId = id;
      isInitialLoading.value = false;

      // 后台顺序拉取剩余分页，避免「100首」歌单只显示前 98/99 首
      final targetCount = totalCount.value;
      var page = 2;
      var hasMore =
          songs.length >= pageSize ||
          (targetCount > playlist.length && songs.isNotEmpty);
      if (hasMore && (targetCount <= 0 || targetCount > playlist.length)) {
        isLoadingMore.value = true;
      }
      while (!isClosed &&
          hasMore &&
          page <= 30 &&
          (targetCount <= 0 || playlist.length < targetCount)) {
        try {
          final moreRes = await getPlaylistTrackAll(id, page, pageSize);
          if (isClosed) break;
          final moreData = moreRes.body?['data'];
          final moreList = moreData is Map ? moreData['songs'] : null;
          if (moreList is! List || moreList.isEmpty) {
            hasMore = false;
            break;
          }
          playlist.addAll(_parseSongs(moreList));
          if (targetCount > totalCount.value) {
            totalCount.value = targetCount;
          }
          hasMore =
              moreList.length >= pageSize &&
              (targetCount <= 0 || playlist.length < targetCount);
          page++;
        } catch (_) {
          hasMore = false;
        }
      }
    } catch (e) {
      if (isClosed) return;
      print('Playlist detail request failed: $e');
      if (playlist.isEmpty) {
        isFailed.value = true;
      }
    } finally {
      if (!isClosed) {
        isInitialLoading.value = false;
        isLoadingMore.value = false;
      }
    }
  }

  List<SongItemStruct> _parseSongs(List raw) {
    final result = <SongItemStruct>[];
    for (final track in raw) {
      if (track is Map && track['hash'] != null) {
        result.add(SongItemStruct.fromJson(Map<String, dynamic>.from(track)));
      }
    }
    return result;
  }

  int _parseTotalCount(Map info, {required int fallback}) {
    for (final key in ['count', 'song_count', 'total']) {
      final v = info[key];
      if (v is num && v.toInt() > 0) return v.toInt();
      final parsed = int.tryParse(v?.toString() ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return fallback;
  }

  String _parseDateText(Map info) {
    final raw =
        info['update_time'] ?? info['publish_time'] ?? info['publishtime'];
    if (raw == null) return '';
    if (raw is num && raw > 0) {
      final ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    final text = raw.toString().trim();
    return text.length >= 10 ? text.substring(0, 10) : text;
  }

  /// 标记加载失败，避免详情页无限 loading
  void _markFailed(String id, Object? errorCode) {
    print('Playlist detail empty or invalid: id=$id, error_code=$errorCode');
    playlist.clear();
    isFailed.value = true;
    isInitialLoading.value = false;
    isLoadingMore.value = false;
  }

  /// 重置内容
  void reset() {
    playlist.clear();
    playListInfo.value = PlaylistModel();
    totalCount.value = 0;
    _loadedId = null;
  }

  /// 兼容旧接口调用（立即触发一次强制加载）
  Future<dynamic> getPlaylist(String id) => refreshPlaylist(id);
}
