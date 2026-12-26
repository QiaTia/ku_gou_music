import Cocoa
import FlutterMacOS
import QuartzCore

class MainFlutterWindow: NSWindow {
  private var statusBarLyrics: StatusBarLyricsController?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    statusBarLyrics = StatusBarLyricsController(
      flutterViewController: flutterViewController,
      hostWindow: self
    )

    super.awakeFromNib()
  }
}

/// 独立的 macOS 菜单栏歌词状态项（不复用 system_tray 的图标，避免互相覆盖）。
final class StatusBarLyricsController: NSObject, NSMenuDelegate {
  private static let channelName = "ku_gou_music/status_bar_lyrics"
  private static let lyricMenuTag = 100
  private static let maxTitleCharacters = 36

  private weak var hostWindow: NSWindow?
  private let channel: FlutterMethodChannel
  private var statusItem: NSStatusItem?
  private var lastFullText = "♪ KuGou Music"
  private var lastTooltip = ""
  private var hasSong = false
  private var isPlaying = false
  private var labels: [String: String] = [
    "previous": "Previous",
    "playPause": "Play/Pause",
    "next": "Next",
    "showApp": "Show Main Window",
    "disable": "Turn Off Lyrics",
  ]

  init(flutterViewController: FlutterViewController, hostWindow: NSWindow) {
    self.hostWindow = hostWindow
    self.channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    super.init()

    channel.setMethodCallHandler { [weak self] call, result in
      DispatchQueue.main.async {
        guard let self = self else {
          result(nil)
          return
        }
        self.handleMethodCall(call, result: result)
      }
    }
  }

  deinit {
    if let item = statusItem {
      DispatchQueue.main.async {
        NSStatusBar.system.removeStatusItem(item)
      }
    }
  }

  private func handleMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "setEnabled":
      if let incomingLabels = args?["labels"] as? [String: String] {
        labels.merge(incomingLabels) { _, new in new }
      }
      let enabled = args?["enabled"] as? Bool ?? false
      setEnabled(enabled)
      result(true)
    case "updateLyric":
      if let incomingLabels = args?["labels"] as? [String: String] {
        labels.merge(incomingLabels) { _, new in new }
      }
      let text = (args?["text"] as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      lastFullText = text.isEmpty ? "♪ KuGou Music" : text
      lastTooltip = args?["tooltip"] as? String ?? ""
      isPlaying = args?["isPlaying"] as? Bool ?? false
      hasSong = !(args?["tooltip"] as? String ?? "").isEmpty
      applyTitle()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func setEnabled(_ enabled: Bool) {
    if enabled {
      let needsCreate = statusItem == nil
      if needsCreate {
        createStatusItem()
      }
      statusItem?.isVisible = true
      applyTitle(animated: !needsCreate)
    } else {
      if let item = statusItem {
        item.menu = nil
        NSStatusBar.system.removeStatusItem(item)
      }
      statusItem = nil
      // 仅移除菜单栏歌词项：主窗口隐藏时仍由系统托盘保活并继续后台播放
    }
  }

  private func createStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    menu.delegate = self
    menu.autoenablesItems = false

    let lyricItem = NSMenuItem(
      title: compactTitle(lastFullText),
      action: nil,
      keyEquivalent: ""
    )
    lyricItem.tag = Self.lyricMenuTag
    lyricItem.isEnabled = false
    menu.addItem(lyricItem)
    menu.addItem(NSMenuItem.separator())

    for (action, tag) in [("previous", 1), ("playPause", 2), ("next", 3)] {
      let menuItem = NSMenuItem(
        title: labels[action] ?? action,
        action: #selector(menuItemSelected(_:)),
        keyEquivalent: ""
      )
      menuItem.tag = tag
      menuItem.target = self
      menuItem.representedObject = action
      menu.addItem(menuItem)
    }

    menu.addItem(NSMenuItem.separator())
    let showItem = NSMenuItem(
      title: labels["showApp"] ?? "Show Main Window",
      action: #selector(menuItemSelected(_:)),
      keyEquivalent: ""
    )
    showItem.tag = 10
    showItem.target = self
    showItem.representedObject = "showApp"
    menu.addItem(showItem)

    let disableItem = NSMenuItem(
      title: labels["disable"] ?? "Turn Off Lyrics",
      action: #selector(menuItemSelected(_:)),
      keyEquivalent: ""
    )
    disableItem.tag = 11
    disableItem.target = self
    disableItem.representedObject = "disable"
    menu.addItem(disableItem)

    item.menu = menu
    if let button = item.button {
      if let symbol = NSImage(
        systemSymbolName: "music.note",
        accessibilityDescription: "Music"
      ) {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        button.image = symbol.withSymbolConfiguration(config)
        button.image?.isTemplate = true
        button.imagePosition = .imageLeft
      }
      button.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
      button.lineBreakMode = .byTruncatingTail
    }
    statusItem = item
  }

  private func applyTitle(animated: Bool = true) {
    guard let item = statusItem, let button = item.button else { return }
    let newTitle = compactTitle(lastFullText)
    let hint = lastTooltip.isEmpty ? lastFullText : "\(lastFullText)\n\(lastTooltip)"
    button.toolTip = hint

    // 只在歌词文本真正变化时过渡，播放/暂停状态同步不重播文字动画。
    guard button.title != newTitle else { return }

    button.wantsLayer = true
    if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let transition = CATransition()
      transition.type = .fade
      transition.duration = 0.22
      transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      button.layer?.add(transition, forKey: "statusBarLyricTextChange")
    }
    button.title = newTitle
    button.needsDisplay = true
  }

  private func compactTitle(_ text: String) -> String {
    let characters = Array(text)
    guard characters.count > Self.maxTitleCharacters else { return text }
    return String(characters.prefix(Self.maxTitleCharacters - 1)) + "…"
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.item(withTag: Self.lyricMenuTag)?.title = compactTitle(
      lastTooltip.isEmpty ? lastFullText : lastTooltip
    )
    menu.item(withTag: 1)?.title = labels["previous"] ?? "Previous"
    menu.item(withTag: 2)?.title = labels["playPause"] ?? "Play/Pause"
    menu.item(withTag: 3)?.title = labels["next"] ?? "Next"
    menu.item(withTag: 10)?.title = labels["showApp"] ?? "Show Main Window"
    menu.item(withTag: 11)?.title = labels["disable"] ?? "Turn Off Lyrics"
    for tag in [1, 2, 3] {
      menu.item(withTag: tag)?.isEnabled = hasSong
    }
    menu.item(withTag: 2)?.image = NSImage(
      systemSymbolName: isPlaying ? "pause.fill" : "play.fill",
      accessibilityDescription: nil
    )
  }

  @objc private func menuItemSelected(_ sender: NSMenuItem) {
    guard let action = sender.representedObject as? String else { return }
    if action == "showApp" {
      showMainWindow()
      return
    }
    channel.invokeMethod("menuAction", arguments: ["action": action])
  }

  private func showMainWindow() {
    guard let window = hostWindow else { return }
    if window.isMiniaturized {
      window.deminiaturize(nil)
    }
    window.windowController?.showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }
}
