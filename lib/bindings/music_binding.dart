import 'package:get/get.dart';
import '../controllers/music_controller.dart';
import '../services/audio_service.dart';
import '../services/status_bar_lyrics_service.dart';

class MusicBinding extends Bindings {
  @override
  void dependencies() {
    // SongCacheService 已在 main() 中通过 Get.putAsync 初始化
    if (!Get.isRegistered<AudioService>()) {
      Get.lazyPut(() => AudioService());
    }
    Get.lazyPut(() => MusicController());
    // 常驻状态栏歌词服务：独立于播放页/桌面歌词存活，开关实时生效
    if (!Get.isRegistered<StatusBarLyricsService>()) {
      Get.put(StatusBarLyricsService(), permanent: true);
    }
  }
}
