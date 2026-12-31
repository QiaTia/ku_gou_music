/// 高级托盘菜单（独立弹出窗口）主窗口与子窗口之间的通信协议常量
class TrayMenuProtocol {
  TrayMenuProtocol._();

  /// 子窗口标识（作为 desktop_multi_window 的窗口创建参数）
  static const String windowArguments = 'tray_menu';

  /// 主/子窗口双向通信通道名
  static const String channelName = 'ku_gou_music/tray_menu';

  /// 子窗口 -> 主窗口：就绪 / 请求状态 / 动作
  static const String ready = 'ready';
  static const String requestState = 'requestState';
  static const String action = 'action';

  static const String actionPrevious = 'previous';
  static const String actionPlayPause = 'playPause';
  static const String actionNext = 'next';
  static const String actionToggleShow = 'toggleShow';
  static const String actionToggleDesktopLyrics = 'toggleDesktopLyrics';
  static const String actionToggleDesktopLyricsLock =
      'toggleDesktopLyricsLock';
  static const String actionToggleMiniPlayer = 'toggleMiniPlayer';
  static const String actionQuit = 'quit';
  static const String actionHide = 'hideMenu';

  /// 主窗口 -> 子窗口：更新菜单状态 / 隐藏 / 关闭
  static const String updateState = 'updateState';
  static const String hide = 'hideWindow';
  static const String close = 'close';
}
