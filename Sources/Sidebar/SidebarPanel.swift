import AppKit
import SwiftUI

/// Where the sidebar goes, worked out from positions alone.
enum Dock {
  /// All in screen coordinates measured from the top left, as the window list gives them.
  /// Beside the browser if there's room, otherwise over its right edge.
  static func frame(beside browser: CGRect, width: CGFloat, in screen: CGRect) -> CGRect {
    let x = min(browser.maxX, screen.maxX - width)
    let top = max(browser.minY, screen.minY), bottom = min(browser.maxY, screen.maxY)
    return CGRect(x: max(x, screen.minX), y: top, width: width, height: max(bottom - top, 320))
  }
  /// The browser size that would leave room for the sidebar, or nil if there's room already or it would get too narrow.
  /// Whether a window fills its screen, as in full screen. `notch` is the strip at the top that such a window may leave free.
  static func fills(_ window: CGRect, _ screen: CGRect, notch: CGFloat) -> Bool {
    abs(window.minX - screen.minX) < 1 && abs(window.width - screen.width) < 1 && abs(window.maxY - screen.maxY) < 1 && window.minY - screen.minY <= notch + 1
  }
  /// Where the sidebar floats over a full-screen window at first: at the right, with some space around it.
  static func floating(over window: CGRect, width: CGFloat) -> CGRect {
    CGRect(x: window.maxX - width - 20, y: window.minY + 60, width: width, height: max(320, window.height - 120))
  }
  static func browser(_ browser: CGRect, leaving width: CGFloat, in screen: CGRect) -> CGRect? {
    let room = screen.maxX - width
    guard browser.maxX > room, room - browser.minX >= 500 else { return nil }
    return CGRect(x: browser.minX, y: browser.minY, width: room - browser.minX, height: browser.height)
  }
}

/// Finds the browser's windows. Reads their numbers and positions only, never titles, so it needs no permission.
enum BrowserWindows {
  struct Window: Equatable { var number: Int, bounds: CGRect, onScreen: Bool }

  /// Front to back, then those not on screen.
  static func all(of app: String) -> [Window] {
    let processes = Set(NSRunningApplication.runningApplications(withBundleIdentifier: app).map(\.processIdentifier))
    guard !processes.isEmpty else { return [] }
    func list(_ o: CGWindowListOption) -> [Window] {
      let all = CGWindowListCopyWindowInfo([o, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
      return all.compactMap { w in processes.contains((w[kCGWindowOwnerPID] as? NSNumber)?.int32Value ?? 0) ? window(w) : nil }.filter { $0.bounds.width > 300 && $0.bounds.height > 200 }
    }
    // Only the on-screen list is promised to be in order.
    let front = list(.optionOnScreenOnly), seen = Set(front.map(\.number))
    return front + list(.optionAll).filter { !seen.contains($0.number) }
  }
  /// On a Mac with a notch, a zoomed window can have the same frame as a full-screen one. Only the menu bar tells them apart.
  static func menuBarShown(over r: CGRect) -> Bool {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []).contains {
      ($0[kCGWindowLayer] as? NSNumber)?.int32Value == CGWindowLevelForKey(.mainMenuWindow)
        && ($0[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }.map { $0.minX < r.maxX && r.minX < $0.maxX && $0.minY <= r.minY && $0.height < 60 } == true
    }
  }
  static func one(_ number: Int) -> Window? {
    // Unlike asking for a list, this also finds a window that is minimised or on another desktop.
    var id = UnsafeRawPointer(bitPattern: number)
    guard let ids = CFArrayCreate(nil, &id, 1, nil) else { return nil }
    return (CGWindowListCreateDescriptionFromArray(ids) as? [[CFString: Any]])?.first.flatMap(window)
  }
  private static func window(_ w: [CFString: Any]) -> Window? {
    guard let n = w[kCGWindowNumber] as? NSNumber, (w[kCGWindowLayer] as? NSNumber)?.intValue == 0, let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
    return Window(number: n.intValue, bounds: r, onScreen: (w[kCGWindowIsOnscreen] as? NSNumber)?.boolValue ?? false)
  }
}

/// The sidebar's window. Takes typing without bringing our app to the front, and moves with the browser window it's docked to.
@MainActor final class SidebarPanel: NSPanel, NSWindowDelegate {
  static let safari = "com.apple.Safari"
  let model: SidebarModel
  /// Asks for the browser window at this position to get another width. The app can do that through the extension.
  var setWidth: ((_ window: CGRect, _ width: CGFloat) -> Void)?
  /// The browser window that was narrowed to make room, so it can get its width back.
  private var narrowed: (window: Int, was: CGFloat, now: CGFloat)?
  /// Called when the sidebar closes, so the app can end Claude's access to the user's tabs.
  var closed: () -> Void = {}
  private let browser: String
  /// The browser's windows, front to back.
  var windows: () -> [BrowserWindows.Window]
  /// Over a full-screen window the sidebar floats, and the user can drag it anywhere.
  private(set) var isFloating = false { didSet { if isFloating != oldValue { useSpace() } } }
  private var full: CGRect?
  private var followed: Int?, timer: Timer?, last: CGRect?, wanted = false

  init(_ model: SidebarModel, browser: String = SidebarPanel.safari) {
    self.model = model; self.browser = browser; windows = { BrowserWindows.all(of: browser) }
    super.init(contentRect: CGRect(x: 0, y: 0, width: 380, height: 700), styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel], backing: .buffered, defer: true)
    title = "\(Product.name)"; titleVisibility = .hidden; titlebarAppearsTransparent = true
    for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { standardWindowButton(b)?.isHidden = true }
    isReleasedWhenClosed = false; hidesOnDeactivate = false; isFloatingPanel = false; level = .normal; delegate = self
    collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    contentMinSize = CGSize(width: 300, height: 320); contentMaxSize = CGSize(width: 700, height: 10_000)
    let host = NSHostingView(rootView: SidebarView(model: model).ignoresSafeArea()); host.sizingOptions = []
    contentView = DropView(host, model)
    model.close = { [weak self] in self?.hide() }
    NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
  }
  override var canBecomeKey: Bool { true }

  /// Shows the sidebar beside the given browser window, or the front one.
  /// `inFullScreen` comes from Safari itself. Resizing a full-screen window would end full screen, so it's left alone.
  func show(beside bounds: CGRect? = nil, inFullScreen: Bool = false) {
    let windows = self.windows()
    let target = bounds.flatMap { b in windows.first { abs($0.bounds.minX - b.minX) < 3 && abs($0.bounds.minY - b.minY) < 3 && abs($0.bounds.width - b.width) < 3 && abs($0.bounds.height - b.height) < 3 } } ?? windows.first(where: \.onScreen)
    if target?.number != narrowed?.window { giveBack() }
    if inFullScreen, let target {
      isFloating = true; full = target.bounds; followed = target.number; last = target.bounds; wanted = true
      setFrame(Self.flipped(Dock.floating(over: target.bounds, width: frame.width)), display: true)
      makeKeyAndOrderFront(nil); model.prepare(); return schedule(0.25)
    }
    isFloating = false
    if let target, let screen = Self.screen(for: target.bounds), let smaller = Dock.browser(target.bounds, leaving: frame.width, in: screen) {
      narrowed = (target.number, target.bounds.width, smaller.width); setWidth?(target.bounds, smaller.width)
    }
    if target == nil { center() }
    dock(to: target?.number)
    makeKeyAndOrderFront(nil)
    model.prepare()
  }

  /// The part of the screen the browser's windows may fill while the sidebar is open, or the whole of it.
  var desk: CGRect? {
    let screen = (followed.flatMap { BrowserWindows.one($0) } ?? windows().first(where: \.onScreen)).flatMap { Self.screen(for: $0.bounds) }
    return screen.map { wanted ? CGRect(x: $0.minX, y: $0.minY, width: $0.width - frame.width, height: $0.height) : $0 }
  }
  /// After windows were arranged, the sidebar belongs beside the last one, where there's room.
  func dock(at bounds: CGRect) {
    guard wanted, let w = windows().first(where: { abs($0.bounds.minX - bounds.minX) < 5 && abs($0.bounds.width - bounds.width) < 5 && $0.onScreen }) else { return }
    dock(to: w.number)
  }
  func dock(to window: Int?) { isFloating = false; followed = window; last = nil; wanted = true; follow(); schedule(0.25) }

  /// Closing the sidebar stops what Claude is doing. The chat stays until a new one is started.
  func hide() { giveBack(); model.stop(); closed(); wanted = false; timer?.invalidate(); timer = nil; orderOut(nil) }
  /// A full-screen window has a space of its own. Only a window that may join every space can appear there.
  private func useSpace() {
    collectionBehavior = isFloating ? [.fullScreenAuxiliary, .canJoinAllSpaces] : [.fullScreenAuxiliary, .moveToActiveSpace]
    level = isFloating ? .floating : .normal; isMovableByWindowBackground = isFloating
  }
  /// Gives a narrowed window its width back, unless the user has resized it since.
  private func giveBack() {
    guard let n = narrowed else { return }
    narrowed = nil
    guard let w = BrowserWindows.one(n.window)?.bounds, abs(w.width - n.now) < 3, let screen = Self.screen(for: w) else { return }
    setWidth?(w, max(w.width, min(n.was, screen.maxX - w.minX)))
  }
  /// Closes the sidebar if it's beside the front browser window. Otherwise opens it there, or moves it there with its chat.
  func toggle(inFullScreen: Bool = false) {
    let front = windows().first(where: \.onScreen)?.number
    if wanted, isVisible, front == nil || front == followed { hide() } else { show(inFullScreen: inFullScreen) }
  }

  /// Checks four times a second, and smoothly while the browser window is moving.
  private func schedule(_ every: TimeInterval) {
    guard wanted, timer?.timeInterval != every else { return }
    timer?.invalidate()
    let t = Timer(timeInterval: every, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.follow() } }
    t.tolerance = every / 10; RunLoop.main.add(t, forMode: .common); timer = t
  }

  private func follow() {
    guard wanted, let number = followed else { return }
    guard let w = BrowserWindows.one(number) else {  // that window was closed
      followed = windows().first(where: \.onScreen)?.number; last = nil
      return
    }
    guard w.onScreen else { if isVisible { orderOut(nil) }; last = nil; return }  // minimised, hidden or on another desktop
    let moved = last != nil && last != w.bounds
    if isFloating {
      if w.bounds == full { if !isVisible { orderFrontRegardless() }; return }
      isFloating = false; last = nil  // full screen has ended, so back to the window's side
    } else if moved, !BrowserWindows.menuBarShown(over: w.bounds), NSScreen.screens.contains(where: { Dock.fills(w.bounds, Self.flipped($0.frame), notch: $0.safeAreaInsets.top) }) {
      isFloating = true; full = w.bounds; last = w.bounds; narrowed = nil
      setFrame(Self.flipped(Dock.floating(over: w.bounds, width: frame.width)), display: true); orderFrontRegardless(); return
    }
    if last != w.bounds, let screen = Self.screen(for: w.bounds) {
      last = w.bounds
      setFrame(Self.flipped(Dock.frame(beside: w.bounds, width: frame.width, in: screen)), display: true)
    }
    if !isVisible { order(.above, relativeTo: number) }
    schedule(moved ? 1.0 / 60 : 0.25)
  }

  /// When the user comes back to the browser, its windows come forward and the sidebar goes with them.
  @objc private func appActivated(_ n: Notification) {
    guard wanted, let number = followed, (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == browser, BrowserWindows.one(number)?.onScreen == true else { return }
    order(.above, relativeTo: number)
  }

  /// The message box would take a dropped file as its path, so the whole sidebar handles drops instead.
  @discardableResult override func makeFirstResponder(_ r: NSResponder?) -> Bool {
    defer { if let t = firstResponder as? NSTextView { DispatchQueue.main.async { t.unregisterDraggedTypes() } } }
    return super.makeFirstResponder(r)
  }

  func windowDidEndLiveResize(_ notification: Notification) { last = nil; follow() }

  /// Return sends, Shift-Return starts a new line.
  override func sendEvent(_ e: NSEvent) {
    if e.type == .keyDown, e.keyCode == 36, e.modifierFlags.contains(.shift), let t = firstResponder as? NSTextView, t.isEditable, !t.hasMarkedText() { return t.insertNewlineIgnoringFieldEditor(nil) }
    super.sendEvent(e)
  }

  /// The app has no Edit menu, so the usual editing keys are passed on here.
  override func performKeyEquivalent(with e: NSEvent) -> Bool {
    let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
    if flags == .command, e.charactersIgnoringModifiers == "v", paste(.general) { return true }
    if super.performKeyEquivalent(with: e) { return true }
    if flags == .command, e.charactersIgnoringModifiers == "." { model.stop(); return true }
    let edits: [String: Selector] = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)), "a": #selector(NSResponder.selectAll(_:)), "z": Selector(("undo:"))]
    if flags == .command, let action = edits[e.charactersIgnoringModifiers ?? ""] { return NSApp.sendAction(action, to: nil, from: self) }
    if flags == [.command, .shift], e.charactersIgnoringModifiers?.lowercased() == "z" { return NSApp.sendAction(Selector(("redo:")), to: nil, from: self) }
    return false
  }
  /// Files and pictures are attached. Text is left to the message box, also when it comes with a picture of itself.
  func paste(_ p: NSPasteboard) -> Bool {
    let files = Pasted.files(p)
    if !files.isEmpty { model.attach(files); return true }
    guard p.string(forType: .string) == nil, let d = Pasted.picture(p) else { return false }
    model.attach(picture: d); return true
  }
  override func cancelOperation(_ sender: Any?) { model.stop() }

  // The window list counts from the top of the main screen, AppKit from its bottom.
  private static var mainHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
  static func flipped(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: mainHeight - r.maxY, width: r.width, height: r.height) }
  static var wholeScreen: CGRect { NSScreen.main.map { flipped($0.visibleFrame) } ?? CGRect(x: 0, y: 25, width: 1280, height: 700) }
  private static func screen(for r: CGRect) -> CGRect? {
    let areas = NSScreen.screens.map { flipped($0.visibleFrame) }
    func overlap(_ a: CGRect) -> CGFloat { let i = a.intersection(r); return i.isNull ? 0 : i.width * i.height }
    return areas.max { overlap($0) < overlap($1) }
  }
}
