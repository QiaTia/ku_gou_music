import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    // 关闭主窗口后隐藏到托盘继续后台播放，仅由用户主动退出应用时终止进程
    return false
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    // 窗口隐藏到托盘后，点击 Dock 图标恢复主窗口
    if !flag,
      let window = sender.windows.first(where: { $0 is MainFlutterWindow })
        ?? sender.windows.first
    {
      window.makeKeyAndOrderFront(nil)
      sender.activate(ignoringOtherApps: true)
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
