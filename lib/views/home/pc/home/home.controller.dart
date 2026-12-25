import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/top/top.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/song.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';

export 'package:ku_gou_music/api/top/top.dart';

/// 电台推荐卡片模式（对应 card_id）
class RadioModeInfo {
  final int cardId;
  final String label;
  final String subtitle;
  final IconData icon;

  const RadioModeInfo({
    required this.cardId,
    required this.label,
    required this.subtitle,
    required this.icon,
  });
}

class HomeTopController extends GetxController {
  /// 推荐歌单加载失败（列表为空时展示重试入口）
  final RxBool isFailed = false.obs;

  /// 推荐歌单首次加载中
  final RxBool isPlaylistLoading = false.obs;

  /// 推荐歌曲首次加载中
  final RxBool isSongLoading = false.obs;

  /// 推荐歌曲加载失败
  final RxBool isSongFailed = false.obs;

  /// 电台播放拉取中
  final RxBool isFmLoading = false.obs;

  /// 推荐大卡样式：false 海报大卡 / true 图标简洁卡
  final RxBool useIconCardStyle = false.obs;

  /// 当前电台模式 card_id
  final RxInt radioMode = 1.obs;

  /// 推荐歌单列表
  final RxList<PlaylistModel> recommendPlayList = <PlaylistModel>[].obs;

  /// 推荐歌曲列表
  final RxList<Song> recommendSongList = <Song>[].obs;

  static const List<RadioModeInfo> radioModes = [
    RadioModeInfo(
      cardId: 1,
      label: '精选好歌',
      subtitle: '私人专属好歌推荐',
      icon: Icons.favorite_rounded,
    ),
    RadioModeInfo(
      cardId: 2,
      label: '经典怀旧',
      subtitle: '经典怀旧金曲精选',
      icon: Icons.album_rounded,
    ),
    RadioModeInfo(
      cardId: 3,
      label: '热门好歌',
      subtitle: '热门好歌随心听',
      icon: Icons.local_fire_department_rounded,
    ),
    RadioModeInfo(
      cardId: 4,
      label: '小众宝藏',
      subtitle: '小众宝藏佳作发现',
      icon: Icons.diamond_outlined,
    ),
    RadioModeInfo(
      cardId: 6,
      label: 'VIP专属',
      subtitle: 'VIP专属音乐推荐',
      icon: Icons.workspace_premium_rounded,
    ),
  ];

  @override
  void onInit() {
    super.onInit();
    if (recommendSongList.isEmpty && !isSongLoading.value) {
      initSongList();
    }
    if (recommendPlayList.isEmpty && !isPlaylistLoading.value) {
      initPlayList();
    }
  }

  RadioModeInfo get currentRadioMode {
    return radioModes.firstWhere(
      (m) => m.cardId == radioMode.value,
      orElse: () => radioModes.first,
    );
  }

  void cycleRadioMode() {
    final ids = radioModes.map((m) => m.cardId).toList();
    final index = ids.indexOf(radioMode.value);
    radioMode.value = ids[(index + 1) % ids.length];
  }

  void toggleRecommendCardStyle() {
    useIconCardStyle.value = !useIconCardStyle.value;
  }

  /// 获取推荐歌曲列表（换一批时支持本地洗牌快速切换）
  Future<void> initSongList({bool reshuffleOnly = false}) async {
    if (reshuffleOnly && recommendSongList.isNotEmpty) {
      final shuffled = List<Song>.of(recommendSongList)..shuffle();
      recommendSongList.assignAll(shuffled);
      return;
    }
    if (isSongLoading.value) return;
    isSongLoading.value = true;
    isSongFailed.value = false;
    try {
      final result = await getTopCart();
      recommendSongList.assignAll(List<Song>.of(result.songList)..shuffle());
    } catch (e) {
      debugPrint('HomeTopController song list failed: $e');
      if (recommendSongList.isEmpty) isSongFailed.value = true;
    } finally {
      isSongLoading.value = false;
    }
  }

  /// 获取推荐歌单列表（保留旧数据刷新，避免整页闪烁）
  Future<void> initPlayList() async {
    if (isPlaylistLoading.value) return;
    isPlaylistLoading.value = true;
    isFailed.value = false;
    try {
      final res = await getTopPlaylist();
      recommendPlayList.assignAll(res);
    } catch (e) {
      debugPrint('HomeTopController playlist failed: $e');
      if (recommendPlayList.isEmpty) isFailed.value = true;
    } finally {
      isPlaylistLoading.value = false;
    }
  }

  Future<void> refreshAll() async {
    await Future.wait([initSongList(), initPlayList()]);
  }

  SongItemStruct songToItem(Song song) {
    return SongItemStruct(
      hash: song.hash,
      audio_id: song.songid,
      timelen: song.timeLength * 1000,
      mvhash: '',
      origin_name: song.authorName.isNotEmpty
          ? '${song.authorName} - ${song.songname}'
          : song.songname,
      privilege: 0,
      name: song.songname,
      author: song.authorName,
      is_sq: false,
      is_hq: false,
      cover: song.coverUrl.replaceAll('{size}', '240'),
    );
  }

  /// 播放当前电台模式整批歌曲
  Future<void> playRadio() async {
    if (isFmLoading.value) return;
    isFmLoading.value = true;
    try {
      var songs = <Song>[];
      try {
        final result = await getTopCart(radioMode.value);
        songs = result.songList;
      } catch (_) {
        // 网络异常时回退到已加载的推荐歌曲
      }
      if (songs.isEmpty && radioMode.value == 1) {
        songs = List<Song>.of(recommendSongList);
      }
      if (songs.isEmpty) {
        Get.snackbar('提示'.tr, '暂无可播放的推荐歌曲'.tr);
        return;
      }
      final music = Get.find<MusicController>();
      await music.loadPlaylistMusic(songs.map(songToItem).toList());
      final ok = await music.playSong(0);
      if (!ok) {
        Get.snackbar('无法播放'.tr, '播放失败'.tr);
        return;
      }
      music.audioService.play();
    } catch (e) {
      Get.snackbar('播放失败'.tr, '无法播放该歌曲，请稍后重试'.tr);
    } finally {
      isFmLoading.value = false;
    }
  }
}
