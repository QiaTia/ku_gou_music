import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';

/// 最近播放页面控制器
///
/// - 选中集合使用 [PlayHistoryItem.key]，避免 audio_id 为 0 的歌曲互相覆盖或连带删除
/// - 播放单曲直接加载当前列表并播放对应索引，不再清空重写存储导致顺序反转
/// - 仅做原地播放，不强制跳转播放器全屏页
class RecentlyController extends GetxController {
  final _historyService = PlayHistoryService();
  final _musicController = Get.find<MusicController>();

  /// 当前选中的Tab索引 0=歌曲 1=歌单 2=专辑
  final RxInt currentTab = 0.obs;

  /// 是否处于编辑模式
  final RxBool isEditing = false.obs;

  /// 选中的项目 key 集合（对应各历史项的 [PlayHistoryItem.key]）
  final RxSet<String> selectedIds = <String>{}.obs;

  /// 播放记录列表
  final RxList<SongPlayHistory> songHistory = <SongPlayHistory>[].obs;
  final RxList<PlaylistPlayHistory> playlistHistory =
      <PlaylistPlayHistory>[].obs;
  final RxList<AlbumPlayHistory> albumHistory = <AlbumPlayHistory>[].obs;

  /// Tab标题（getter 每次求值，随语言切换刷新）
  List<String> get tabTitles => ['歌曲'.tr, '歌单'.tr, '专辑'.tr];

  @override
  void onInit() {
    super.onInit();
    loadHistory();
  }

  /// 从本地存储重新加载播放记录
  void loadHistory() {
    songHistory.value = _historyService.getSongs();
    playlistHistory.value = _historyService.getPlaylists();
    albumHistory.value = _historyService.getAlbums();
  }

  int countForTab(int tab) {
    switch (tab) {
      case 0:
        return songHistory.length;
      case 1:
        return playlistHistory.length;
      case 2:
        return albumHistory.length;
      default:
        return 0;
    }
  }

  /// 切换Tab
  void switchTab(int index) {
    if (currentTab.value == index) return;
    currentTab.value = index;
    if (isEditing.value) exitEditMode();
  }

  /// 进入编辑模式
  void enterEditMode() {
    selectedIds.clear();
    isEditing.value = true;
  }

  /// 退出编辑模式
  void exitEditMode() {
    isEditing.value = false;
    selectedIds.clear();
  }

  /// 切换编辑模式
  void toggleEditMode() {
    if (isEditing.value) {
      exitEditMode();
    } else {
      enterEditMode();
    }
  }

  /// 选中/取消选中项目（传 key）
  void toggleSelect(String key) {
    if (selectedIds.contains(key)) {
      selectedIds.remove(key);
    } else {
      selectedIds.add(key);
    }
  }

  List<String> get _currentKeys {
    switch (currentTab.value) {
      case 0:
        return [for (final item in songHistory) item.key];
      case 1:
        return [for (final item in playlistHistory) item.key];
      case 2:
        return [for (final item in albumHistory) item.key];
      default:
        return const [];
    }
  }

  /// 全选当前Tab的项目
  void selectAll() {
    selectedIds.addAll(_currentKeys);
  }

  /// 取消全选
  void deselectAll() {
    selectedIds.clear();
  }

  /// 获取当前Tab是否全选
  bool get isAllSelected {
    final keys = _currentKeys;
    return keys.isNotEmpty && keys.every(selectedIds.contains);
  }

  /// 删除选中的项目
  Future<void> deleteSelected() async {
    if (selectedIds.isEmpty) return;
    final keys = selectedIds.toList();
    final keySet = keys.toSet();

    switch (currentTab.value) {
      case 0:
        await _historyService.removeSongs(keys);
        songHistory.removeWhere((item) => keySet.contains(item.key));
        break;
      case 1:
        await _historyService.removePlaylists(keys);
        playlistHistory.removeWhere((item) => keySet.contains(item.key));
        break;
      case 2:
        await _historyService.removeAlbums(keys);
        albumHistory.removeWhere((item) => keySet.contains(item.key));
        break;
    }
    exitEditMode();
  }

  SongItemStruct _toSongItem(SongPlayHistory item) {
    return SongItemStruct(
      hash: item.hash,
      name: item.name,
      audio_id: int.tryParse(item.id) ?? 0,
      cover: item.cover,
      mvhash: item.mvhash,
      timelen: item.timelen,
      origin_name: item.name,
      privilege: item.privilege,
      author: item.author,
      is_hq: item.isHq,
      is_sq: item.isSq,
    );
  }

  /// 原地播放历史单曲（加载当前歌曲列表并播放点击位置）
  Future<bool> playSong(SongPlayHistory song) async {
    final index = songHistory.indexWhere((item) => item.key == song.key);
    if (index < 0) return false;
    final songs = [for (final item in songHistory) _toSongItem(item)];

    try {
      await _musicController.loadPlaylistMusic(songs);
      final ok = await _musicController.playSong(index);
      if (!ok) {
        final reason =
            _musicController.audioService.lastUrlError ??
            '《@name》暂时无法播放'.trParams({'name': song.name});
        Get.snackbar('无法播放'.tr, reason);
        return false;
      }
      // 播放记录由播放器流监听写入存储；这里乐观同步内存顺序（不手写重写存储）
      if (index > 0) {
        final moved = songHistory.removeAt(index);
        songHistory.insert(0, moved);
      }
      return true;
    } catch (e) {
      Get.snackbar('播放失败'.tr, '无法播放该歌曲，请稍后重试'.tr);
      return false;
    }
  }

  /// 播放当前全部历史歌曲
  Future<bool> playAllSongs() async {
    if (songHistory.isEmpty) return false;
    final songs = [for (final item in songHistory) _toSongItem(item)];
    try {
      await _musicController.loadPlaylistMusic(songs);
      final ok = await _musicController.playSong(0);
      if (!ok) {
        Get.snackbar(
          '无法播放'.tr,
          _musicController.audioService.lastUrlError ?? '暂时无法播放该歌曲'.tr,
        );
      }
      return ok;
    } catch (e) {
      Get.snackbar('播放失败'.tr, '无法播放该歌曲，请稍后重试'.tr);
      return false;
    }
  }

  /// 打开最近播放的歌单详情（实际播放时由歌单页记录到历史首位）
  Future<void> openPlaylist(
    PlaylistPlayHistory playlist, {
    String? heroTag,
  }) async {
    await Get.toNamed(
      '/playlist/detail',
      arguments: {
        'id': playlist.id,
        'name': playlist.name,
        'pic': playlist.cover,
        if (heroTag != null && heroTag.isNotEmpty) 'heroTag': heroTag,
      },
    );
  }

  /// 将选中的歌曲按当前列表顺序插入下一首播放
  ///
  /// AudioService.insertNext 固定插到 currentIndex + 1，因此倒序插入才能保证
  /// 队列中的最终顺序与选中顺序一致。
  Future<void> addSelectedToNextPlay() async {
    if (currentTab.value != 0 || selectedIds.isEmpty) return;

    final selectedSongs = songHistory
        .where((s) => selectedIds.contains(s.key))
        .toList(growable: false);
    if (selectedSongs.isEmpty) return;

    for (final song in selectedSongs.reversed) {
      await _musicController.insertNextPlay(_toSongItem(song));
    }

    Get.snackbar(
      '提示'.tr,
      '已添加 @count 首歌曲到下一首播放'.trParams({'count': '${selectedSongs.length}'}),
    );
    exitEditMode();
  }

  /// 清空当前Tab的所有记录
  Future<void> clearCurrentTab() async {
    switch (currentTab.value) {
      case 0:
        await _historyService.clearSongs();
        songHistory.clear();
        break;
      case 1:
        await _historyService.clearPlaylists();
        playlistHistory.clear();
        break;
      case 2:
        await _historyService.clearAlbums();
        albumHistory.clear();
        break;
    }
    exitEditMode();
  }
}

/// 历史时长格式化：兼容毫秒（播放器 timelen）与秒（部分历史数据源）两种单位
String formatHistoryDuration(int timelen) {
  if (timelen <= 0) return '';
  final seconds = timelen > 10000 ? (timelen / 1000).round() : timelen;
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// 相对播放时间文案（使用 trParams 保证多语言插值生效）
String formatHistoryRelativeTime(int timestamp, {DateTime? now}) {
  if (timestamp <= 0) return '';
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final current = now ?? DateTime.now();
  final diff = current.difference(date);
  if (diff.isNegative || diff.inMinutes < 1) return '刚刚'.tr;
  if (diff.inHours < 1) {
    return '@m分钟前'.trParams({'m': '${diff.inMinutes}'});
  }
  if (diff.inDays < 1) {
    return '@h小时前'.trParams({'h': '${diff.inHours}'});
  }
  if (diff.inDays < 7) {
    return '@d天前'.trParams({'d': '${diff.inDays}'});
  }
  final mm = date.month.toString().padLeft(2, '0');
  final dd = date.day.toString().padLeft(2, '0');
  if (date.year == current.year) return '$mm-$dd';
  return '${date.year}-$mm-$dd';
}

class SongHistoryDayGroup {
  final String label;
  final List<SongPlayHistory> items;

  const SongHistoryDayGroup({required this.label, required this.items});
}

/// 按播放日期分组（今天 / 昨天 / 具体日期），按时间倒序排列
List<SongHistoryDayGroup> groupSongHistoryByDay(
  List<SongPlayHistory> songs, {
  DateTime? now,
}) {
  final sorted = List<SongPlayHistory>.from(songs)
    ..sort((a, b) => b.playTime.compareTo(a.playTime));
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final yesterday = today.subtract(const Duration(days: 1));

  final groups = <SongHistoryDayGroup>[];
  for (final song in sorted) {
    final dt = DateTime.fromMillisecondsSinceEpoch(song.playTime);
    final day = DateTime(dt.year, dt.month, dt.day);
    final label = day == today
        ? '今天'.tr
        : day == yesterday
        ? '昨天'.tr
        : '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    if (groups.isNotEmpty && groups.last.label == label) {
      groups.last.items.add(song);
    } else {
      groups.add(SongHistoryDayGroup(label: label, items: [song]));
    }
  }
  return groups;
}
