/// 小屏播放器主窗口与子窗口之间的通信协议常量
class MiniPlayerProtocol {
  MiniPlayerProtocol._();

  /// 子窗口标识（作为 desktop_multi_window 的窗口创建参数）
  static const String windowArguments = 'mini_player';

  /// 主/子窗口双向通信通道名
  static const String channelName = 'ku_gou_music/mini_player';

  /// 子窗口 -> 主窗口：窗口已就绪 / 请求同步当前状态
  static const String ready = 'ready';
  static const String requestState = 'requestState';

  /// 子窗口 -> 主窗口：控制动作
  static const String action = 'action';
  static const String actionPrevious = 'previous';
  static const String actionPlayPause = 'playPause';
  static const String actionNext = 'next';
  static const String actionSeek = 'seek';
  static const String actionClose = 'close';

  /// 主窗口 -> 子窗口：播放状态与歌曲信息、关闭窗口
  static const String updateState = 'updateState';
  static const String close = 'close';
}
