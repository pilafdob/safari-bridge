import AppKit
import ApplicationServices
import SafariServices

/// Menu bar helper: opens a Safari window for Claude and turns it into a tab group using Safari's own menu.
@MainActor final class Helper: NSObject {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let status = NSMenuItem(title: "Waiting for Safari…", action: nil, keyEquivalent: "")
  private let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bundle.main.object(forInfoDictionaryKey: "BridgeGroup") as! String)!
  private let log = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SafariBridgeSpike.log")
  private var replies: [String: [String: Any]] = [:]
  private var busy = false

  override init() {
    super.init()
    item.button?.image = NSImage(systemSymbolName: "safari", accessibilityDescription: "Safari Bridge")
    let menu = NSMenu()
    menu.addItem(status)
    menu.addItem(withTitle: "To start: click the Safari Bridge button in Safari's toolbar", action: nil, keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(withTitle: "Allow Control of Safari…", action: #selector(askAccess), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Quit Safari Bridge", action: #selector(quit), keyEquivalent: "q").target = self
    item.menu = menu
    note("helper started, \(accessNote)")
    Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
  }

  @objc private func quit() { NSApp.terminate(nil) }
  /// Since macOS 27.3 this access can be limited to chosen apps. Only ever ask for Safari.
  /// AXIsProcessTrusted() is true as soon as any one app is allowed, so it must not be used here.
  private func allowed(_ target: CFTypeRef, ask: Bool = false) -> Bool {
    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: target, "AXTrustedCheckOptionPrompt": ask] as CFDictionary)
  }
  private var safariAllowed: Bool { allowed("com.apple.Safari" as CFString) }
  private var accessNote: String {
    allowed(kAXTrustedCheckTargetAllApplications) ? "WARNING: may control all apps, only Safari is needed" : "may control Safari=\(safariAllowed)"
  }
  @objc private func askAccess() {
    _ = allowed("com.apple.Safari" as CFString, ask: true)
    note("asked for Safari only, \(accessNote)")
  }

  /// Logs results only. Never log titles or addresses of the user's windows.
  private func note(_ s: String) {
    status.title = s
    let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(s)\n".utf8)
    if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: log) }
  }

  private var safari: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first }

  private func poll() {
    let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }
    for f in files.sorted(by: { $0.path < $1.path }) {
      guard let o = try? JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any] else { continue }
      try? FileManager.default.removeItem(at: f)
      if let id = o["id"] as? String { replies[id] = o }
      switch o["event"] as? String {
      case "started": note("extension running, Safari open since \(safari?.launchDate.map { ISO8601DateFormatter().string(from: $0) } ?? "?")")
      case "clicked":
        guard !busy, let instance = o["instance"] as? String else { break }
        busy = true
        Task { await createGroup(instance); busy = false }
      default: break
      }
    }
  }

  private func send(_ cmd: String, _ instance: String, window: Int? = nil) async -> [String: Any]? {
    let id = String(UUID().uuidString.prefix(8))
    var info: [String: Any] = ["cmd": cmd, "id": id, "target": instance]
    if let window { info["windowId"] = window }
    SFSafariApplication.dispatchMessage(withName: "cmd", toExtensionWithIdentifier: Bundle.main.bundleIdentifier! + ".Extension", userInfo: info) { _ in }
    for _ in 0..<100 {
      if let r = replies.removeValue(forKey: id) { return r }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return nil
  }

  private func createGroup(_ instance: String) async {
    note("toolbar button clicked")
    guard safariAllowed else { askAccess(); return note("STOP: allow control of Safari, then click the button again") }
    note(accessNote)
    guard let safari, let r = await send("claudeWindow", instance), let code = r["id"] as? String, let window = r["windowId"] as? Int
    else { return note("STOP: Safari did not open Claude's window") }
    let ax = AXUIElementCreateApplication(safari.processIdentifier)
    AXUIElementSetMessagingTimeout(ax, 2)

    var isOurs = false
    for _ in 0..<40 where !isOurs { isOurs = focusedTitle(ax)?.contains(code) == true; if !isOurs { try? await Task.sleep(for: .milliseconds(100)) } }
    guard let command = menuItem(ax, titles: ["New Empty Tab Group"]) else { return note("STOP: tab group command not found") }
    note("tab group command identifier=\(string(command, kAXIdentifierAttribute) ?? "none")")
    // Checked last, right before acting: the menu always applies to the window in front.
    guard isOurs, focusedTitle(ax)?.contains(code) == true else { return note("STOP: Claude's window is not in front") }
    let pressed = AXUIElementPerformAction(command, kAXPressAction as CFString)
    note("tab group command result=\(pressed.rawValue)")
    guard pressed == .success else { return note(pressed == .apiDisabled ? "STOP: macOS refused control of Safari" : "STOP: Safari refused the command") }

    try? await Task.sleep(for: .seconds(1))
    note("naming: \(nameGroup(ax))")
    let tab = await send("newtab", instance, window: window)
    note("new tab ok=\(tab?["ok"] ?? "no reply") sameWindow=\((tab?["tabWindow"] as? Int) == window) error=\(tab?["error"] ?? "none")")
    let count = await send("count", instance)
    let ours = (count?["windows"] as? [[String: Any]])?.first { $0["id"] as? Int == window }
    note("DONE: tabs the extension sees in Claude's window=\(ours?["tabs"] ?? "window missing")")
  }

  /// Safari puts a new group's name into edit mode. Only type if that text field is really focused.
  private func nameGroup(_ ax: AXUIElement) -> String {
    guard let field = element(ax, kAXFocusedUIElementAttribute), string(field, kAXRoleAttribute) == kAXTextFieldRole else { return "no name field focused, left unnamed" }
    var parent: AXUIElement? = field, inSidebar = false
    while let p = parent { if [kAXOutlineRole, kAXListRole, kAXTableRole].contains(string(p, kAXRoleAttribute) ?? "") { inSidebar = true }; parent = element(p, kAXParentAttribute) }
    guard inSidebar else { return "focused field is not in the sidebar, left unnamed" }
    let set = AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, "Claude" as CFString)
    let confirm = AXUIElementPerformAction(field, kAXConfirmAction as CFString)
    return "set=\(set.rawValue) confirm=\(confirm.rawValue)"
  }

  private func focusedTitle(_ ax: AXUIElement) -> String? { element(ax, kAXFocusedWindowAttribute).flatMap { string($0, kAXTitleAttribute) } }
  private func value(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
  private func string(_ e: AXUIElement, _ a: String) -> String? { value(e, a) as? String }
  private func element(_ e: AXUIElement, _ a: String) -> AXUIElement? {
    guard let v = value(e, a), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
  }
  private func menuItem(_ ax: AXUIElement, titles: [String]) -> AXUIElement? {
    guard let bar = element(ax, kAXMenuBarAttribute), let menus = value(bar, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
    for m in menus.prefix(4) {  // Apple, Safari, File, Edit
      for sub in value(m, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
        for i in value(sub, kAXChildrenAttribute) as? [AXUIElement] ?? [] where titles.contains(string(i, kAXTitleAttribute) ?? "") { return i }
      }
    }
    return nil
  }
}
