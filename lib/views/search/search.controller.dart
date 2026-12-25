import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/search/search.dart' as search_api;
import 'package:ku_gou_music/models/search/search_complex_response.dart';
import 'package:ku_gou_music/models/search/search_song_response.dart';
import 'package:ku_gou_music/models/search/search_special_response.dart';
import 'package:ku_gou_music/models/search/search_album_response.dart';
import 'package:ku_gou_music/models/search/search_mv_response.dart';
import 'package:ku_gou_music/models/search/search_author_response.dart';

/// 搜索控制器
///
/// 各类型搜索接口返回结构不同，因此按类型分别持有结果。
class SearchController extends GetxController {
  static const String _historyStorageKey = 'search_page_history';
  static const int maxHistoryCount = 20;

  /// 搜索关键词
  final RxString keyword = ''.obs;

  /// 当前选中的 Tab 索引
  /// 0=综合, 1=单曲, 2=歌单, 3=专辑, 4=MV, 5=歌手
  final RxInt selectedTabIndex = 0.obs;

  /// 综合搜索结果
  final Rx<SearchComplexResponse?> complexResult = Rx<SearchComplexResponse?>(
    null,
  );

  /// 单曲搜索结果
  final Rx<SearchSongResponse?> songResult = Rx<SearchSongResponse?>(null);

  /// 歌单搜索结果
  final Rx<SearchSpecialResponse?> specialResult = Rx<SearchSpecialResponse?>(
    null,
  );

  /// 专辑搜索结果
  final Rx<SearchAlbumResponse?> albumResult = Rx<SearchAlbumResponse?>(null);

  /// MV搜索结果
  final Rx<SearchMvResponse?> mvResult = Rx<SearchMvResponse?>(null);

  /// 歌手搜索结果
  final Rx<SearchAuthorResponse?> authorResult = Rx<SearchAuthorResponse?>(
    null,
  );

  /// 加载状态
  final RxBool isLoading = false.obs;

  /// 分类列表加载更多状态
  final RxBool isLoadingMore = false.obs;

  /// 错误状态
  final RxBool isFailed = false.obs;

  /// 搜索历史（最新在前）
  final RxList<String> searchHistory = <String>[].obs;

  /// 各分类已加载页码
  final Map<String, int> _typePages = {
    'song': 1,
    'special': 1,
    'album': 1,
    'mv': 1,
    'author': 1,
  };

  /// 请求序号，避免连续搜索时慢响应覆盖新结果
  int _requestSeq = 0;

  /// Tab 名称映射
  // getter 每次访问时求值，.tr 随当前语言动态翻译
  static List<Map<String, String>> get tabs => [
    {'key': 'complex', 'label': '综合'.tr},
    {'key': 'song', 'label': '单曲'.tr},
    {'key': 'special', 'label': '歌单'.tr},
    {'key': 'album', 'label': '专辑'.tr},
    {'key': 'mv', 'label': 'MV'},
    {'key': 'author', 'label': '歌手'.tr},
  ];

  @override
  void onInit() {
    super.onInit();
    _loadHistory();
  }

  void _loadHistory() {
    try {
      final raw = GetStorage().read(_historyStorageKey);
      if (raw is List) {
        searchHistory.assignAll(raw.whereType<String>().toList());
      }
    } catch (e) {
      debugPrint('SearchController load history failed: $e');
    }
  }

  void _saveHistory() {
    try {
      GetStorage().write(_historyStorageKey, searchHistory.toList());
    } catch (e) {
      debugPrint('SearchController save history failed: $e');
    }
  }

  void _recordHistory(String query) {
    searchHistory.remove(query);
    searchHistory.insert(0, query);
    if (searchHistory.length > maxHistoryCount) {
      searchHistory.removeRange(maxHistoryCount, searchHistory.length);
    }
    _saveHistory();
  }

  void removeHistory(String item) {
    searchHistory.remove(item);
    _saveHistory();
  }

  void clearHistory() {
    searchHistory.clear();
    _saveHistory();
  }

  /// 执行综合搜索
  Future<void> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;

    final seq = ++_requestSeq;
    keyword.value = q;
    selectedTabIndex.value = 0;
    isLoadingMore.value = false;
    complexResult.value = null;
    _resetTypeResults();
    _recordHistory(q);
    isLoading.value = true;
    isFailed.value = false;

    try {
      final result = await search_api.searchComplex(q);
      if (seq != _requestSeq) return;
      complexResult.value = result;
    } catch (e) {
      debugPrint('SearchController.search failed: $e');
      if (seq != _requestSeq) return;
      isFailed.value = true;
    } finally {
      if (seq == _requestSeq) isLoading.value = false;
    }
  }

  /// 执行分类搜索（按类型分发到对应接口）
  Future<void> searchByType(String type) async {
    if (keyword.value.isEmpty) return;

    final seq = _requestSeq;
    isLoading.value = true;
    isFailed.value = false;

    try {
      switch (type) {
        case 'song':
          final res = await search_api.searchSong(keyword.value);
          if (seq != _requestSeq) return;
          songResult.value = res;
          break;
        case 'special':
          final res = await search_api.searchSpecial(keyword.value);
          if (seq != _requestSeq) return;
          specialResult.value = res;
          break;
        case 'album':
          final res = await search_api.searchAlbum(keyword.value);
          if (seq != _requestSeq) return;
          albumResult.value = res;
          break;
        case 'mv':
          final res = await search_api.searchMv(keyword.value);
          if (seq != _requestSeq) return;
          mvResult.value = res;
          break;
        case 'author':
          final res = await search_api.searchAuthor(keyword.value);
          if (seq != _requestSeq) return;
          authorResult.value = res;
          break;
      }
      if (seq != _requestSeq) return;
      _typePages[type] = 1;
    } catch (e) {
      debugPrint('SearchController.searchByType($type) failed: $e');
      if (seq != _requestSeq) return;
      // 已有结果时保留当前列表，避免整页错误态覆盖
      if (!hasTypeResult(type)) isFailed.value = true;
    } finally {
      if (seq == _requestSeq) isLoading.value = false;
    }
  }

  /// 指定类型是否已有结果
  bool hasTypeResult(String type) {
    switch (type) {
      case 'song':
        return songResult.value != null;
      case 'special':
        return specialResult.value != null;
      case 'album':
        return albumResult.value != null;
      case 'mv':
        return mvResult.value != null;
      case 'author':
        return authorResult.value != null;
      default:
        return false;
    }
  }

  /// 指定类型当前已加载条数
  int loadedCount(String type) {
    switch (type) {
      case 'song':
        return songResult.value?.lists.length ?? 0;
      case 'special':
        return specialResult.value?.lists.length ?? 0;
      case 'album':
        return albumResult.value?.lists.length ?? 0;
      case 'mv':
        return mvResult.value?.lists.length ?? 0;
      case 'author':
        return authorResult.value?.lists.length ?? 0;
      default:
        return 0;
    }
  }

  /// 指定类型总条数
  int totalCount(String type) {
    switch (type) {
      case 'song':
        return songResult.value?.total ?? 0;
      case 'special':
        return specialResult.value?.total ?? 0;
      case 'album':
        return albumResult.value?.total ?? 0;
      case 'mv':
        return mvResult.value?.total ?? 0;
      case 'author':
        return authorResult.value?.total ?? 0;
      default:
        return 0;
    }
  }

  /// 是否还有更多数据可加载
  bool hasMore(String type) {
    return hasTypeResult(type) && loadedCount(type) < totalCount(type);
  }

  /// 加载指定分类的下一页并追加到现有列表
  Future<void> loadMore(String type) async {
    if (type == 'complex' || isLoadingMore.value || isLoading.value) return;
    if (!hasMore(type) || keyword.value.isEmpty) return;

    final seq = _requestSeq;
    final nextPage = (_typePages[type] ?? 1) + 1;
    isLoadingMore.value = true;

    try {
      switch (type) {
        case 'song':
          final next = await search_api.searchSong(keyword.value, nextPage, 30);
          if (seq != _requestSeq) return;
          final old = songResult.value!;
          final hashes = old.lists.map((e) => e.fileHash).toSet();
          songResult.value = old.copyWith(
            lists: [
              ...old.lists,
              ...next.lists.where((e) => !hashes.contains(e.fileHash)),
            ],
            total: next.total,
          );
          break;
        case 'special':
          final next = await search_api.searchSpecial(
            keyword.value,
            nextPage,
            30,
          );
          if (seq != _requestSeq) return;
          final old = specialResult.value!;
          final ids = old.lists.map((e) => e.specialId).toSet();
          specialResult.value = old.copyWith(
            lists: [
              ...old.lists,
              ...next.lists.where((e) => !ids.contains(e.specialId)),
            ],
            total: next.total,
          );
          break;
        case 'album':
          final next = await search_api.searchAlbum(
            keyword.value,
            nextPage,
            30,
          );
          if (seq != _requestSeq) return;
          final old = albumResult.value!;
          final ids = old.lists.map((e) => e.albumId).toSet();
          albumResult.value = old.copyWith(
            lists: [
              ...old.lists,
              ...next.lists.where((e) => !ids.contains(e.albumId)),
            ],
            total: next.total,
          );
          break;
        case 'mv':
          final next = await search_api.searchMv(keyword.value, nextPage, 30);
          if (seq != _requestSeq) return;
          final old = mvResult.value!;
          final ids = old.lists.map((e) => e.mvId).toSet();
          mvResult.value = old.copyWith(
            lists: [
              ...old.lists,
              ...next.lists.where((e) => !ids.contains(e.mvId)),
            ],
            total: next.total,
          );
          break;
        case 'author':
          final next = await search_api.searchAuthor(
            keyword.value,
            nextPage,
            30,
          );
          if (seq != _requestSeq) return;
          final old = authorResult.value!;
          final ids = old.lists.map((e) => e.authorId).toSet();
          authorResult.value = old.copyWith(
            lists: [
              ...old.lists,
              ...next.lists.where((e) => !ids.contains(e.authorId)),
            ],
            total: next.total,
          );
          break;
      }
      if (seq == _requestSeq) _typePages[type] = nextPage;
    } catch (e) {
      debugPrint('SearchController.loadMore($type) failed: $e');
      if (seq == _requestSeq) {
        Get.snackbar(
          '提示'.tr,
          '加载更多失败，请稍后重试'.tr,
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 2),
        );
      }
    } finally {
      if (seq == _requestSeq) isLoadingMore.value = false;
    }
  }

  /// 切换 Tab
  void selectTab(int index) {
    if (selectedTabIndex.value == index) return;
    selectedTabIndex.value = index;

    // 非综合 Tab 时，如果还没有加载过数据，则加载对应类型的数据
    if (index > 0) {
      final type = tabs[index]['key']!;
      if (!hasTypeResult(type)) {
        searchByType(type);
      } else if (isFailed.value) {
        isFailed.value = false;
      }
    } else if (complexResult.value != null && isFailed.value) {
      isFailed.value = false;
    }
  }

  /// 清空各分类结果
  void _resetTypeResults() {
    songResult.value = null;
    specialResult.value = null;
    albumResult.value = null;
    mvResult.value = null;
    authorResult.value = null;
    for (final key in _typePages.keys.toList()) {
      _typePages[key] = 1;
    }
  }

  /// 重置搜索状态（清空搜索回到历史页，并使在途请求失效）
  void reset() {
    _requestSeq++;
    keyword.value = '';
    selectedTabIndex.value = 0;
    complexResult.value = null;
    _resetTypeResults();
    isLoading.value = false;
    isLoadingMore.value = false;
    isFailed.value = false;
  }
}
