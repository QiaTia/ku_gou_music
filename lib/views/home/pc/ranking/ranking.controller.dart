import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/discover/discover.dart';
import 'package:ku_gou_music/api/top/top.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';

/// 发现页 Tab
enum DiscoverTab { playlist, ranking, newAlbum, newSong }

/// 发现页主控制器：Tab 切换 + 各 Tab 独立滚动状态 + 回到顶部/刷新
class DiscoverController extends GetxController {
  final activeTab = DiscoverTab.playlist.obs;

  /// 当前激活 Tab 的滚动控制器（用于回到顶部与滚动联动）
  final Rxn<ScrollController> activeScrollController = Rxn<ScrollController>();

  /// 当前激活 Tab 的滚动偏移
  final scrollOffset = 0.0.obs;
  final Map<DiscoverTab, ScrollController> _scrollControllers = {};

  void switchTab(DiscoverTab tab) {
    if (activeTab.value == tab) return;
    activeTab.value = tab;
    // 切回已访问 Tab 时恢复它自己的滚动位置，而不是重置到顶部
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isClosed && activeTab.value == tab) {
        _setActiveScrollController(_scrollControllers[tab]);
      }
    });
  }

  void registerScroll(DiscoverTab tab, ScrollController controller) {
    final old = _scrollControllers[tab];
    if (identical(old, controller)) {
      if (tab == activeTab.value) _setActiveScrollController(controller);
      return;
    }
    old?.removeListener(_onScroll);
    _scrollControllers[tab] = controller;
    controller.addListener(_onScroll);
    if (tab == activeTab.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isClosed &&
            activeTab.value == tab &&
            identical(_scrollControllers[tab], controller)) {
          _setActiveScrollController(controller);
        }
      });
    }
  }

  void unregisterScroll(DiscoverTab tab, ScrollController controller) {
    controller.removeListener(_onScroll);
    if (identical(_scrollControllers[tab], controller)) {
      _scrollControllers.remove(tab);
    }
    if (identical(activeScrollController.value, controller)) {
      activeScrollController.value = null;
    }
  }

  void _setActiveScrollController(ScrollController? controller) {
    activeScrollController.value = controller;
    scrollOffset.value = controller != null && controller.hasClients
        ? controller.offset
        : 0.0;
  }

  void _onScroll() {
    final controller = activeScrollController.value;
    if (controller == null || !controller.hasClients) return;
    final offset = controller.offset;
    if (scrollOffset.value != offset) scrollOffset.value = offset;
  }

  Future<void> refreshCurrentTab() async {
    switch (activeTab.value) {
      case DiscoverTab.playlist:
        if (Get.isRegistered<DiscoverPlaylistController>()) {
          await Get.find<DiscoverPlaylistController>().ensurePlaylistData();
        }
        break;
      case DiscoverTab.ranking:
        if (Get.isRegistered<DiscoverRankingController>()) {
          await Get.find<DiscoverRankingController>().refreshRanks();
        }
        break;
      case DiscoverTab.newAlbum:
        if (Get.isRegistered<DiscoverNewAlbumController>()) {
          await Get.find<DiscoverNewAlbumController>().fetchNewAlbums();
        }
        break;
      case DiscoverTab.newSong:
        if (Get.isRegistered<DiscoverNewSongController>()) {
          await Get.find<DiscoverNewSongController>().fetchNewSongs();
        }
        break;
    }
  }

  void backToTop() {
    final controller = activeScrollController.value;
    if (controller != null && controller.hasClients) {
      controller.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void onClose() {
    for (final controller in _scrollControllers.values) {
      controller.removeListener(_onScroll);
    }
    _scrollControllers.clear();
    super.onClose();
  }
}

// ==================== 发现歌单 ====================

class DiscoverPlaylistController extends GetxController {
  final categories = <DiscoverTag>[].obs;
  final selectedMain = 0.obs;
  final selectedSub = 0.obs;
  final playlists = <PlaylistModel>[].obs;
  final isLoading = true.obs;
  final isFailed = false.obs;

  List<DiscoverTag> get currentSubCategories =>
      selectedMain.value < categories.length
      ? categories[selectedMain.value].son
      : <DiscoverTag>[];

  String get currentTagId {
    final subs = currentSubCategories;
    if (selectedSub.value < subs.length) return subs[selectedSub.value].tagId;
    return '0';
  }

  @override
  void onInit() {
    super.onInit();
    ensurePlaylistData();
  }

  int _playlistRequestId = 0;

  Future<void> ensurePlaylistData() async {
    if (categories.isEmpty) {
      try {
        categories.value = await getDiscoverPlaylistTags();
      } catch (e) {
        print('⚠️ 获取歌单分类失败: $e'.tr);
      }
    }
    await fetchPlaylistList();
  }

  Future<void> fetchPlaylistList() async {
    final requestId = ++_playlistRequestId;
    isLoading.value = true;
    isFailed.value = false;
    try {
      final categoryId = int.tryParse(currentTagId) ?? 0;
      final list = await getTopPlaylist(categoryId, 0);
      if (isClosed || requestId != _playlistRequestId) return;
      playlists.value = list;
      isFailed.value = list.isEmpty;
    } catch (e) {
      if (isClosed || requestId != _playlistRequestId) return;
      print('⚠️ 获取发现歌单失败: $e'.tr);
      isFailed.value = true;
    } finally {
      if (!isClosed && requestId == _playlistRequestId) {
        isLoading.value = false;
      }
    }
  }

  void selectMainCategory(int index) {
    final subs = index < categories.length
        ? categories[index].son
        : <DiscoverTag>[];
    if (subs.isEmpty) return;
    selectedMain.value = index;
    selectedSub.value = 0;
    ensurePlaylistData();
  }

  void selectSubCategory(int index) {
    final subs = currentSubCategories;
    if (index >= subs.length) return;
    selectedSub.value = index;
    ensurePlaylistData();
  }
}

// ==================== 音乐榜单 ====================

/// 每页歌曲数
const int rankPageSize = 30;

class DiscoverRankingController extends GetxController {
  final allRanks = <DiscoverRank>[].obs;
  final activeRankId = 0.obs;
  final activeSongs = <DiscoverRankSong>[].obs;

  /// 榜单列表（选择器）加载状态
  final isLoading = true.obs;
  final isFailed = false.obs;

  /// 当前榜单歌曲加载状态
  final songsLoading = false.obs;
  final songsFailed = false.obs;
  final hasMore = true.obs;
  int currentPage = 0;

  int _songRequestId = 0;
  final _storage = GetStorage();

  static const String _activeRankStorageKey = 'activeDiscoverRankId';

  DiscoverRank? get activeRank {
    for (final rank in allRanks) {
      if (rank.rankid == activeRankId.value) return rank;
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    _initRankData();
  }

  int _initialRankId(List<DiscoverRank> ranks) {
    final saved = _storage.read(_activeRankStorageKey);
    final savedInt = saved is num
        ? saved.toInt()
        : int.tryParse('${saved ?? ''}');
    if (savedInt != null && ranks.any((r) => r.rankid == savedInt)) {
      return savedInt;
    }
    // 兼容旧版本多选存储，取第一个已选榜单
    final legacy = _storage.read<List<dynamic>>('selectedRankIds');
    if (legacy != null) {
      for (final item in legacy) {
        final id = item is int ? item : int.tryParse('$item');
        if (id != null && ranks.any((r) => r.rankid == id)) return id;
      }
    }
    return ranks.first.rankid;
  }

  Future<void> _initRankData() async {
    isLoading.value = true;
    isFailed.value = false;
    try {
      final rankList = await getDiscoverRankList();
      allRanks.value = rankList;
      if (rankList.isEmpty) {
        isFailed.value = true;
        return;
      }
      await selectRank(_initialRankId(rankList), force: true);
    } catch (e) {
      print('⚠️ 获取榜单列表失败: $e'.tr);
      isFailed.value = true;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> refreshRanks() async {
    if (allRanks.isEmpty || activeRankId.value == 0) {
      await _initRankData();
    } else {
      hasMore.value = true;
      await _loadSongsPage(1, append: false);
    }
  }

  /// 切换当前榜单：只加载这一个榜单，选择器本身保持不动
  Future<void> selectRank(int rankId, {bool force = false}) async {
    if (!force && activeRankId.value == rankId && activeSongs.isNotEmpty) {
      return;
    }
    activeRankId.value = rankId;
    _storage.write(_activeRankStorageKey, rankId);
    activeSongs.clear();
    currentPage = 0;
    hasMore.value = true;
    songsFailed.value = false;
    await _loadSongsPage(1, append: false);
  }

  Future<void> loadMore() async {
    if (songsLoading.value || !hasMore.value || activeRankId.value == 0) {
      return;
    }
    await _loadSongsPage(currentPage + 1, append: true);
  }

  Future<void> _loadSongsPage(int page, {required bool append}) async {
    final requestId = ++_songRequestId;
    final targetRankId = activeRankId.value;
    songsLoading.value = true;
    songsFailed.value = false;
    try {
      final result = await getDiscoverRankAudio(
        targetRankId,
        page: page,
        pagesize: rankPageSize,
      );
      if (isClosed || requestId != _songRequestId) return;
      final merged = append ? [...activeSongs, ...result.songs] : result.songs;
      final seen = <String>{};
      activeSongs.value = [
        for (final song in merged)
          if (seen.add('${song.hash}_${song.audioId}')) song,
      ];
      currentPage = page;
      hasMore.value = result.songs.length >= rankPageSize;
    } catch (e) {
      if (isClosed || requestId != _songRequestId) return;
      print('⚠️ 加载排行榜歌曲失败: $e'.tr);
      songsFailed.value = true;
    } finally {
      if (!isClosed && requestId == _songRequestId) {
        songsLoading.value = false;
      }
    }
  }

  /// 解析 intro 中的排序方式与更新频率
  String formatIntro(String intro) {
    if (intro.isEmpty) return '';
    final parts = intro.split(RegExp(r'\r?\n'));
    String sortRule = '';
    String updateFreq = '';
    for (final p in parts) {
      if (p.contains('排序方式：'.tr)) {
        sortRule = p.replaceAll('排序方式：'.tr, '').trim();
      } else if (p.contains('更新频率：'.tr)) {
        updateFreq = p.replaceAll('更新频率：'.tr, '').trim();
      }
    }
    if (sortRule.isNotEmpty && updateFreq.isNotEmpty) {
      return '$sortRule ($updateFreq)';
    }
    return intro;
  }

  /// 播放当前榜单已加载的歌曲
  Future<void> playActiveRank() async {
    final songs = activeSongs;
    if (songs.isEmpty) return;
    final musicController = Get.find<MusicController>();
    await musicController.loadPlaylistMusic([
      for (final song in songs) _rankSongToItem(song),
    ]);
    await musicController.playSong(0);
  }

  /// 播放单曲
  Future<bool> playSong(DiscoverRankSong song) {
    final musicController = Get.find<MusicController>();
    return musicController.addAndPlaySong(_rankSongToItem(song));
  }

  SongItemStruct _rankSongToItem(DiscoverRankSong song) {
    return SongItemStruct(
      hash: song.hash,
      name: song.songname,
      audio_id: song.audioId,
      cover: song.unionCover,
      mvhash: song.videoHash,
      timelen: song.duration,
      origin_name: song.filename.isNotEmpty
          ? song.filename
          : '${song.authorName} - ${song.songname}',
      privilege: 0,
      author: song.authorName,
      is_hq: false,
      is_sq: false,
    );
  }
}

// ==================== 新碟上架 ====================

class DiscoverNewAlbumController extends GetxController {
  /// '' = 推荐（全部地区合并）；1=华语 2=欧美 3=日本 4=韩国
  final selectedType = ''.obs;

  final albums = <DiscoverAlbum>[].obs;
  final isLoading = true.obs;
  final isFailed = false.obs;

  final _typeKeyMap = {'1': 'chn', '2': 'eur', '3': 'jpn', '4': 'kor'};
  Map<String, List<DiscoverAlbum>> _allAlbums = {};
  int _albumRequestId = 0;

  @override
  void onInit() {
    super.onInit();
    fetchNewAlbums();
  }

  Future<void> fetchNewAlbums() async {
    final requestId = ++_albumRequestId;
    isLoading.value = true;
    isFailed.value = false;
    try {
      final result = await getDiscoverNewAlbums();
      if (isClosed || requestId != _albumRequestId) return;
      _allAlbums = result;
      _applyFilter();
      isFailed.value = albums.isEmpty;
    } catch (e) {
      if (isClosed || requestId != _albumRequestId) return;
      print('⚠️ 获取新碟上架失败: $e'.tr);
      isFailed.value = true;
    } finally {
      if (!isClosed && requestId == _albumRequestId) isLoading.value = false;
    }
  }

  void selectAlbumType(String type) {
    if (selectedType.value == type) return;
    selectedType.value = type;
    _applyFilter();
  }

  void _applyFilter() {
    final key = _typeKeyMap[selectedType.value];
    if (key == null) {
      albums.value = [
        for (final k in ['chn', 'eur', 'jpn', 'kor']) ..._allAlbums[k] ?? [],
      ];
    } else {
      albums.value = _allAlbums[key] ?? [];
    }
  }
}

// ==================== 新歌速递 ====================

const int newSongPageSize = 20;

class DiscoverNewSongController extends GetxController {
  final newSongs = <DiscoverNewSong>[].obs;
  final isLoading = true.obs;
  final isFailed = false.obs;
  final currentSongPage = 1.obs;
  final totalSongPages = 1.obs;
  final totalSongCount = 0.obs;
  int _songRequestId = 0;

  @override
  void onInit() {
    super.onInit();
    fetchNewSongs();
  }

  /// 分页页码（含省略号），返回 int 或 '...'
  List<Object> buildPageNumbers(int total, int current) {
    const delta = 2;
    final pages = <Object>[];
    if (total <= 7) {
      return [for (var i = 1; i <= total; i++) i];
    }
    pages.add(1);
    final leftBound = max(2, current - delta);
    final rightBound = min(total - 1, current + delta);
    if (leftBound > 2) pages.add('...');
    for (var i = leftBound; i <= rightBound; i++) {
      pages.add(i);
    }
    if (rightBound < total - 1) pages.add('...');
    pages.add(total);
    return pages;
  }

  Future<void> fetchNewSongs() async {
    final requestId = ++_songRequestId;
    isLoading.value = true;
    isFailed.value = false;
    try {
      final result = await getDiscoverNewSongs(
        page: currentSongPage.value,
        pagesize: newSongPageSize,
      );
      if (isClosed || requestId != _songRequestId) return;
      newSongs.value = result.songs;
      totalSongCount.value = result.total;
      totalSongPages.value = max(1, (result.total / newSongPageSize).ceil());
    } catch (e) {
      if (isClosed || requestId != _songRequestId) return;
      print('⚠️ 获取新歌速递失败: $e'.tr);
      isFailed.value = true;
    } finally {
      if (!isClosed && requestId == _songRequestId) isLoading.value = false;
    }
  }

  Future<void> goToSongPage(int page) async {
    if (isLoading.value || page < 1 || page > totalSongPages.value) return;
    if (page == currentSongPage.value) return;
    final previousPage = currentSongPage.value;
    currentSongPage.value = page;
    await fetchNewSongs();
    // 请求失败时回退页码，避免页码和列表内容不一致
    if (isFailed.value) currentSongPage.value = previousPage;
  }

  Future<void> nextSongPage() async {
    await goToSongPage(currentSongPage.value + 1);
  }

  Future<void> prevSongPage() async {
    await goToSongPage(currentSongPage.value - 1);
  }

  SongItemStruct _newSongToItem(DiscoverNewSong song) {
    return SongItemStruct(
      hash: song.hash,
      name: song.songname,
      audio_id: 0,
      cover: song.cover,
      mvhash: song.videoHash,
      timelen: song.timelength,
      origin_name: song.filename.isNotEmpty
          ? song.filename
          : '${song.authorName} - ${song.songname}',
      privilege: 0,
      author: song.authorName,
      is_hq: false,
      is_sq: false,
    );
  }

  /// 播放单曲
  Future<bool> playSong(DiscoverNewSong song) {
    final musicController = Get.find<MusicController>();
    return musicController.addAndPlaySong(_newSongToItem(song));
  }

  /// 播放本页全部新歌
  Future<void> playAll() async {
    if (newSongs.isEmpty) return;
    final musicController = Get.find<MusicController>();
    await musicController.loadPlaylistMusic([
      for (final song in newSongs) _newSongToItem(song),
    ]);
    await musicController.playSong(0);
  }
}
