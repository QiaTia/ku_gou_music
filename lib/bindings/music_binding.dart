import 'package:get/get.dart';
import '../controllers/music_controller.dart';
import '../services/audio_service.dart';
import '../services/desktop_lyrics_service.dart';
import '../services/mini_player_service.dart';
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
    // 常驻桌面歌词服务：管理独立歌词窗口生命周期与歌词同步
    if (!Get.isRegistered<DesktopLyricsService>()) {
      Get.put(DesktopLyricsService(), permanent: true);
    }
    // 常驻小屏播放器服务：管理独立播放条窗口生命周期与播放状态同步
    if (!Get.isRegistered<MiniPlayerService>()) {
      Get.put(MiniPlayerService(), permanent: true);
    }
  }
}
