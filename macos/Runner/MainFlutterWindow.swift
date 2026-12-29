import Cocoa
import FlutterMacOS
import QuartzCore
import desktop_multi_window

class MainFlutterWindow: NSWindow {
  private var statusBarLyrics: StatusBarLyricsController?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    // 桌面歌词等子窗口各自拥有独立引擎，需要为新窗口注册全部插件
    FlutterMultiWindowPlugin.setOnWindowCreatedCallback { controller in
      RegisterGeneratedPlugins(registry: controller)
    }

    statusBarLyrics = StatusBarLyricsController(
      flutterViewController: flutterViewController,
      hostWindow: self
    )

    super.awakeFromNib()
  }
}

/// 状态栏歌词按钮内容视图：图标 + 可裁剪文本层。
/// 超长歌词通过平移文本层实现按进度平滑滚动，而不是生硬地整段替换文字。
private final class StatusBarLyricTickerView: NSView {
  /// 带刘海内建屏上的最大展示字符数，需与 Dart 端 statusBarNotchMaxTitleChars 保持一致。
  static let notchedMaxCharacters = 20
  private static let font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
  private static let horizontalPadding: CGFloat = 6
  private static let iconSize: CGFloat = 13
  private static let iconSpacing: CGFloat = 3
  private static let scrollAnimationDuration: CFTimeInterval = 0.22

  private let iconView = NSImageView()
  private let clipLayer = CALayer()
  private let textLayer = CATextLayer()

  private var appliedText = ""
  private var lastProgress: Double?
  private var lastMaxCharacters: Int?
  private var hasApplied = false
  private var visibleWidth: CGFloat = 0

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    iconView.imageScaling = .scaleProportionallyDown
    iconView.imageAlignment = .alignCenter
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
    iconView.image = NSImage(
      systemSymbolName: "music.note",
      accessibilityDescription: "Music"
    )?.withSymbolConfiguration(symbolConfig)
    addSubview(iconView)

    clipLayer.masksToBounds = true
    layer?.addSublayer(clipLayer)

    textLayer.isWrapped = false
    textLayer.truncationMode = .none
    textLayer.alignmentMode = .left
    textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    clipLayer.addSublayer(textLayer)

    updateAppearanceColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  /// 仅展示内容，点击事件穿透回 NSStatusBarButton 以保留菜单交互。
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateAppearanceColors()
    guard hasApplied else { return }
    _ = updateTicker(
      text: appliedText,
      progress: lastProgress,
      maxCharacters: lastMaxCharacters,
      isNewLine: false,
      forceTextRefresh: true
    )
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    textLayer.contentsScale = scale
  }

  override func layout() {
    super.layout()
    updateLayoutFrames()
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    if layer != nil {
      updateLayoutFrames()
    }
  }

  private var resolvedTextColor: NSColor {
    let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    return isDark ? .white : .black
  }

  private func updateAppearanceColors() {
    iconView.contentTintColor = resolvedTextColor
  }

  private func attributedString(_ text: String) -> NSAttributedString {
    NSAttributedString(
      string: text,
      attributes: [
        .font: Self.font,
        .foregroundColor: resolvedTextColor,
      ]
    )
  }

  private func updateLayoutFrames() {
    let height = bounds.height > 0 ? bounds.height : 22
    iconView.frame = CGRect(
      x: Self.horizontalPadding,
      y: (height - Self.iconSize) / 2,
      width: Self.iconSize,
      height: Self.iconSize
    )
    clipLayer.frame = CGRect(
      x: Self.horizontalPadding + Self.iconSize + Self.iconSpacing,
      y: 0,
      width: max(0, visibleWidth),
      height: height
    )
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    textLayer.position = CGPoint(x: textLayer.position.x, y: height / 2)
    CATransaction.commit()
  }

  /// 更新展示内容并返回状态项所需总宽度。
  func updateTicker(
    text: String,
    progress: Double?,
    maxCharacters: Int?,
    isNewLine: Bool,
    forceTextRefresh: Bool = false
  ) -> CGFloat {
    let wasApplied = hasApplied
    let textChanged = !hasApplied || text != appliedText
    appliedText = text
    lastProgress = progress
    lastMaxCharacters = maxCharacters
    hasApplied = true

    let fullAttr = attributedString(text)
    let fullWidth = ceil(fullAttr.size().width)
    let characters = Array(text)
    var displayAttr = fullAttr
    var contentWidth = fullWidth
    var scrollOffset: CGFloat = 0
    var scrollable = false

    if let cap = maxCharacters, characters.count > cap {
      if let progress = progress {
        // 按前 cap 个字符的宽度作为固定裁剪窗，文本层随行内进度向左平移。
        let prefixAttr = attributedString(String(characters.prefix(cap)))
        let windowWidth = min(fullWidth, ceil(prefixAttr.size().width))
        contentWidth = windowWidth
        let maxOffset = max(0, fullWidth - windowWidth)
        let clamped = min(max(progress, 0), 1)
        scrollOffset = maxOffset * CGFloat(clamped)
        scrollable = true
      } else {
        // 无进度文本（歌曲名、无歌词等）继续使用省略号截断。
        let compact = String(characters.prefix(max(1, cap - 1))) + "…"
        displayAttr = attributedString(compact)
        contentWidth = ceil(displayAttr.size().width)
      }
    }

    let totalWidth = ceil(
      Self.horizontalPadding + Self.iconSize + Self.iconSpacing + contentWidth
        + Self.horizontalPadding
    )
    visibleWidth = contentWidth

    let lineHeight = ceil(Self.font.ascender - Self.font.descender + Self.font.leading)
    let textWidth = max(1, ceil(displayAttr.size().width))
    let targetX = textWidth / 2 - scrollOffset
    let height = bounds.height > 0 ? bounds.height : 22
    let centerY = height / 2
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let needsTextRefresh = textChanged || isNewLine || forceTextRefresh

    if needsTextRefresh {
      let currentX = textLayer.presentation()?.position.x ?? textLayer.position.x
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      textLayer.removeAnimation(forKey: "statusBarLyricScroll")
      textLayer.string = displayAttr
      textLayer.bounds = CGRect(x: 0, y: 0, width: textWidth, height: max(1, lineHeight))
      textLayer.position = CGPoint(x: targetX, y: centerY)
      CATransaction.commit()

      if wasApplied && isNewLine && !reduceMotion {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = 0.22
        transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        clipLayer.add(transition, forKey: "statusBarLyricLineChange")
      } else if !isNewLine && scrollable && abs(currentX - targetX) > 0.05 && !reduceMotion {
        animateScroll(from: currentX, to: targetX)
      }
    } else {
      let currentX = textLayer.presentation()?.position.x ?? textLayer.position.x
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      textLayer.position = CGPoint(x: targetX, y: centerY)
      CATransaction.commit()

      if scrollable && abs(currentX - targetX) > 0.05 && !reduceMotion {
        animateScroll(from: currentX, to: targetX)
      } else {
        textLayer.removeAnimation(forKey: "statusBarLyricScroll")
      }
    }

    updateLayoutFrames()
    needsLayout = true
    return totalWidth
  }

  private func animateScroll(from currentX: CGFloat, to targetX: CGFloat) {
    let animation = CABasicAnimation(keyPath: "position.x")
    animation.fromValue = currentX
    animation.toValue = targetX
    animation.duration = Self.scrollAnimationDuration
    animation.timingFunction = CAMediaTimingFunction(name: .linear)
    textLayer.add(animation, forKey: "statusBarLyricScroll")
  }
}

/// 独立的 macOS 菜单栏歌词状态项（不复用 system_tray 的图标，避免互相覆盖）。
final class StatusBarLyricsController: NSObject, NSMenuDelegate {
  private static let channelName = "ku_gou_music/status_bar_lyrics"
  private static let lyricMenuTag = 100
  private static let menuMaxTitleCharacters = 36

  private weak var hostWindow: NSWindow?
  private let channel: FlutterMethodChannel
  private var statusItem: NSStatusItem?
  private var tickerView: StatusBarLyricTickerView?
  private var lastFullText = "♪ KuGou Music"
  private var lastLineProgress: Double?
  private var lastLineIndex: Int?
  private var hasReceivedLyric = false
  private var lastTooltip = ""
  private var hasSong = false
  private var isPlaying = false
  private var observers: [NSObjectProtocol] = []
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

    let center = NotificationCenter.default
    let refreshOnScreenChange: (Notification) -> Void = { [weak self] _ in
      DispatchQueue.main.async {
        self?.applyTitle(lineChanged: false)
      }
    }
    observers.append(
      center.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification,
        object: nil,
        queue: .main,
        using: refreshOnScreenChange
      )
    )
    observers.append(
      center.addObserver(
        forName: NSWindow.didBecomeKeyNotification,
        object: nil,
        queue: .main,
        using: refreshOnScreenChange
      )
    )
  }

  deinit {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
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
      let fullText = text.isEmpty ? "♪ KuGou Music" : text
      let rawProgress = (args?["lineProgress"] as? NSNumber)?.doubleValue
      let progress = rawProgress.map { min(max($0, 0), 1) }
      let lineIndex = (args?["lineIndex"] as? NSNumber)?.intValue
      let tooltip = args?["tooltip"] as? String ?? ""
      let lineChanged = !hasReceivedLyric
        || fullText != lastFullText
        || lineIndex != lastLineIndex
        || tooltip != lastTooltip

      lastFullText = fullText
      lastLineProgress = progress
      lastLineIndex = lineIndex
      lastTooltip = tooltip
      hasReceivedLyric = true
      isPlaying = args?["isPlaying"] as? Bool ?? false
      hasSong = !tooltip.isEmpty
      applyTitle(lineChanged: lineChanged)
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
      applyTitle(lineChanged: false)
    } else {
      if let item = statusItem {
        item.menu = nil
        NSStatusBar.system.removeStatusItem(item)
      }
      statusItem = nil
      tickerView = nil
      // 仅移除菜单栏歌词项：主窗口隐藏时仍由系统托盘保活并继续后台播放
    }
  }

  private func createStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: 1)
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
      button.title = ""
      button.image = nil
      button.wantsLayer = true
      let ticker = StatusBarLyricTickerView(frame: button.bounds)
      ticker.autoresizingMask = [.width, .height]
      button.addSubview(ticker)
      tickerView = ticker
    }
    statusItem = item
  }

  /// 判断当前活动屏幕是否存在刘海：带刘海内建屏限制 20 字符，独立显示器完整展示。
  private func currentMaxTitleCharacters() -> Int? {
    let screen = NSApp.keyWindow?.screen
      ?? NSScreen.main
      ?? statusItem?.button?.window?.screen
      ?? NSScreen.screens.first
    guard let screen = screen else { return nil }
    let hasNotch =
      screen.auxiliaryTopLeftArea != nil
      || screen.auxiliaryTopRightArea != nil
      || screen.safeAreaInsets.top > 0
    return hasNotch ? StatusBarLyricTickerView.notchedMaxCharacters : nil
  }

  private func applyTitle(lineChanged: Bool = false) {
    guard let item = statusItem, let button = item.button, let ticker = tickerView else {
      return
    }
    let width = ticker.updateTicker(
      text: lastFullText,
      progress: lastLineProgress,
      maxCharacters: currentMaxTitleCharacters(),
      isNewLine: lineChanged
    )
    let targetLength = max(width, 1)
    if abs(item.length - targetLength) > 0.5 {
      item.length = targetLength
    }
    if ticker.frame != button.bounds {
      ticker.frame = button.bounds
    }
    ticker.needsLayout = true
    button.toolTip = lastTooltip.isEmpty ? lastFullText : "\(lastFullText)\n\(lastTooltip)"
    button.setAccessibilityLabel(lastFullText)
  }

  private func compactTitle(_ text: String) -> String {
    let characters = Array(text)
    guard characters.count > Self.menuMaxTitleCharacters else { return text }
    return String(characters.prefix(Self.menuMaxTitleCharacters - 1)) + "…"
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
