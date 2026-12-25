import AppKit
import SwiftUI

@MainActor func checks(_ here: String) async {
  let folder = temporary(), suite = "org.safaribridge.test.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
  defer { try? FileManager.default.removeItem(at: folder); defaults.removePersistentDomain(forName: suite) }
  let fake = ClaudeCode(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-I", here + "/fake-claude.py"], bridge: ["/bin/helper"])
  func fresh() -> SidebarModel {
    let m = SidebarModel(find: { fake }, folder: folder, defaults: defaults)
    m.buttonDelay = .milliseconds(150); m.stopPatience = .seconds(1); m.prepare(); return m
  }
  func idle(_ m: SidebarModel) async -> Bool { await until { m.state == .idle } }

  var m = fresh()
  check("models are listed before the first message", await until { m.models.count == 2 })
  m.ask("hello"); check("shows it is working", m.state == .working)
  _ = await until { m.said == "Hel" }; check("the answer arrives in pieces", m.said == "Hel", m.said)
  _ = await idle(m); check("unknown output is skipped and the answer completes", m.said == "Hello **you**" && m.notices.isEmpty, m.items)

  m.newChat(); check("a new chat is empty", m.items.isEmpty); m.ask("env"); _ = await idle(m)
  let r = (try? JSONSerialization.jsonObject(with: Data(m.said.utf8))) as? [String: Any], env = r?["env"] as? [String: String] ?? [:], args = r?["args"] as? [String] ?? []
  check("saving chats is off", args.contains("--no-session-persistence") && env["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] == "1", args)
  check("no built-in tools, settings or other servers", args.contains("--strict-mcp-config") && args[(args.firstIndex(of: "--tools") ?? 0) + 1] == "" && args[(args.firstIndex(of: "--setting-sources") ?? 0) + 1] == "", args)
  check("nothing else from the user's environment is passed on", !env.keys.contains { $0.hasPrefix("ANTHROPIC") || $0 == "CLAUDECODE" } && env["TEST_SECRET"] == nil && env["HOME"] != nil, env.keys.sorted())

  m.newChat(); m.choose(model: "small"); m.ask("model"); _ = await idle(m)
  check("the chosen model is remembered", defaults.string(forKey: "sidebarModel") == "small")
  m.choose(model: "default"); m.ask("model"); _ = await idle(m); check("changing the model mid-chat reaches Claude Code", m.said.hasSuffix("default"), m.said)

  m.newChat(); m.ask("read"); _ = await idle(m)
  check("reading needs no question, and its size is capped", m.said.contains("allow") && m.said.contains("45000") && m.steps.first?.state == .done, m.said)

  m.newChat(); m.ask("act"); check("acting asks first", await until { !m.questions.isEmpty })
  check("the question shows the whole address", m.questions.first?.step.title == "Open https://example.com/?a=1", m.questions)
  check("the step shows it is waiting", m.steps.first?.state == .waiting)
  m.answer(.once); check("the buttons don't work straight away", m.questions.count == 1)
  _ = await until { m.answerable }; m.answer(.deny); _ = await idle(m)
  check("Deny refuses", m.said.contains("deny") && m.steps.first?.state == .failed, m.items)
  m.ask("act"); _ = await until { m.answerable }; m.answer(.once); _ = await idle(m)
  check("Allow Once allows, with the arguments unchanged", m.said.contains("\"updatedInput\": {\"tabId\": 5, \"url\": \"https://example.com/?a=1\"}") || m.said.contains("\"updatedInput\": {\"url\": \"https://example.com/?a=1\", \"tabId\": 5}"), m.said)
  m.ask("act"); check("Allow Once doesn't last", await until { !m.questions.isEmpty }); _ = await until { m.answerable }; m.answer(.deny); _ = await idle(m)

  m.newChat(); m.ask("act twice"); _ = await until { m.answerable }; m.answer(.chat); _ = await idle(m)
  check("Allow for This Chat covers the rest", m.said == "allow|allow", m.said)
  m.choose(mode: .ask); m.ask("act"); check("choosing Ask takes it back", await until { !m.questions.isEmpty }); _ = await until { m.answerable }; m.answer(.chat); _ = await idle(m)
  m.newChat(); m.ask("act"); check("and ends with the chat", await until { !m.questions.isEmpty })
  m.choose(mode: .act); _ = await idle(m); check("switching to Act without asking answers what's waiting", m.said.contains("allow"), m.said)

  m.newChat(); m.ask("shell"); _ = await idle(m)
  check("a tool that isn't ours is refused even then", m.said.contains("deny"), m.said)
  m.newChat(); m.ask("extra"); _ = await idle(m)
  check("Claude Code with extra tools is closed", m.notices.contains("doesn't allow"), m.notices)

  m.mode = .ask; m.newChat(); m.ask("ask then stop"); _ = await until { !m.questions.isEmpty }; m.stop()
  check("Stop clears the question at once", m.questions.isEmpty && m.state == .stopping); _ = await idle(m)
  check("Stop shows as stopped", m.steps.count == 2 && !m.steps.contains { $0.state == .done } && m.notices == "Stopped.", m.items)
  m.ask("late"); _ = await idle(m); check("a call that slipped in after Stop was refused", m.said.hasSuffix("deny"), m.said)
  m.ask("hello"); _ = await idle(m); check("the chat goes on after Stop", m.said.hasSuffix("Hello **you**"), m.items)
  m.newChat(); m.ask("hang"); _ = await until { m.said == "a" }; m.stop(); _ = await idle(m)
  check("a Claude Code that ignores Stop is closed", m.notices.contains("didn't stop in time"), m.notices)
  m.ask("hello"); _ = await idle(m); check("and the next message starts it again", m.said.hasSuffix("Hello **you**"), m.items)
  m.newChat(); m.ask("hello"); m.stop(); _ = await idle(m); check("Stop before it has started", !m.said.contains("Hello") && m.state == .idle, m.items)

  m.newChat(); m.ask("login"); _ = await idle(m); check("says how to sign in", m.notices.contains("run “claude” and sign in"), m.notices)
  m.newChat(); m.ask("nobridge"); _ = await idle(m); check("says when Safari can't be reached", m.notices.contains("can only chat"), m.notices)
  m.newChat(); m.ask("crash"); _ = await until { !m.notices.isEmpty }; check("says when Claude Code ends", m.notices.contains("something broke") && m.state == .idle, m.notices)
  m.isStopped = { true }; m.ask("hello"); check("the app's own Stop also stops the sidebar", m.state == .idle && m.notices.contains("Claude is stopped"), m.notices)
  m.shutDown()

  m = SidebarModel(find: { throw ClaudeCode.Problem.notInstalled }, folder: folder, defaults: defaults); m.ask("hello"); _ = await idle(m)
  check("says when Claude Code is missing", m.notices.contains("isn't installed"), m.notices)
  check("a program Anthropic didn't sign is refused", !ClaudeCode.isGenuine(URL(fileURLWithPath: "/usr/bin/python3")))

  for a in ["left_click", "type", "key", "hover", "left_click_drag", "something_new"] { check("\(a) counts as acting", !Step.needsNoQuestion("mcp__safari__computer", ["action": a])) }
  check("shows page code, and asks about it; names the files of an upload", Step.words("mcp__safari__javascript_tool", ["text": "alert(1)"]).0.hasSuffix("alert(1)") && Step.words("mcp__safari__file_upload", ["paths": ["/a/b.pdf"]]).0 == "Upload /a/b.pdf" && !Step.needsNoQuestion("mcp__safari__javascript_tool", [:]))
  check("uploads and resizing leave the question to the app", Step.needsNoQuestion("mcp__safari__file_upload", [:]) && Step.needsNoQuestion("mcp__safari__resize_window", [:]))
  check("an unknown tool counts as acting", !Step.needsNoQuestion("mcp__safari__new", [:]) && !Step.needsNoQuestion("mcp__other__find", [:]))
  let named = Step(id: "1", tool: "mcp__safari__computer", input: ["action": "left_click", "ref": "ref_0_1_2"], names: Step.names(in: "- form\n  - button \"Pay\" [ref_0_1_2] enabled\n[ref_9]"))
  check("shows the page's name for an element apart from the action", named.title == "Click" && named.pageName == "button \"Pay\"", named)
  check("Markdown blocks", Markdown.blocks("# T\none\ntwo\n\n- a\n  1. b\n> q\n---\n```x\ncode") == [.heading("T"), .paragraph("one\ntwo"), .bullet("a", mark: "•", depth: 0), .bullet("b", mark: "1.", depth: 1), .quote("q"), .rule, .code("code")], Markdown.blocks("# T\none\ntwo\n\n- a\n  1. b\n> q\n---\n```x\ncode"))
  let links = Markdown.inline("[a](https://a.example) [b](javascript:x) [c](file:///etc)").runs.compactMap(\.link)
  check("only web links can be clicked", links.map(\.absoluteString) == ["https://a.example"], links)
}

/// Docks to a window of our own, so no other app is touched.
@MainActor func panelChecks(_ here: String) async {
  let icon = NSImage(contentsOfFile: here + "/../../Extension/logo.png")?.tiffRepresentation.flatMap(NSBitmapImageRep.init)
  let coloured = icon.map { i in stride(from: 0, to: i.pixelsWide, by: 4).contains { x in stride(from: 0, to: i.pixelsHigh, by: 4).contains { y in i.colorAt(x: x, y: y)?.usingColorSpace(.sRGB).map { $0.alphaComponent > 0.9 && $0.redComponent > $0.blueComponent + 0.3 } ?? false } } }
  check("the toolbar icon has its own colour, so Safari doesn't tint it blue", coloured == true)
  let screen = CGRect(x: 0, y: 38, width: 1710, height: 1000)
  check("sits beside a browser with room", Dock.frame(beside: CGRect(x: 100, y: 100, width: 1000, height: 700), width: 380, in: screen) == CGRect(x: 1100, y: 100, width: 380, height: 700))
  check("covers the edge of a full-width browser", Dock.frame(beside: CGRect(x: 0, y: 38, width: 1710, height: 1000), width: 380, in: screen) == CGRect(x: 1330, y: 38, width: 380, height: 1000))
  check("asks a full-width browser to make room", Dock.browser(CGRect(x: 0, y: 38, width: 1710, height: 1000), leaving: 380, in: screen)?.width == 1330)
  check("leaves a browser with room alone", Dock.browser(CGRect(x: 0, y: 38, width: 1000, height: 900), leaving: 380, in: screen) == nil)

  guard let main = NSScreen.main?.visibleFrame else { return print("  SKIPPED docking: no screen") }
  let w = NSWindow(contentRect: CGRect(x: main.minX + 60, y: main.minY + 60, width: 500, height: 420), styleMask: [.titled, .miniaturizable], backing: .buffered, defer: false); w.animationBehavior = .none  // or macOS reports a smaller frame while it opens
 
  w.isReleasedWhenClosed = false; w.title = "Docking test"; w.orderFront(nil)
  try? await Task.sleep(for: .milliseconds(300))
  guard let seen = BrowserWindows.one(w.windowNumber) else { return check("finds a window by number", false) }
  check("finds a window's position", SidebarPanel.flipped(seen.bounds) == w.frame, (seen, w.frame))

  let panel = SidebarPanel(SidebarModel { throw ClaudeCode.Problem.notInstalled }, browser: "org.safaribridge.test.none")
  let beside = { abs(panel.frame.minX - w.frame.maxX) < 1 && abs(panel.frame.maxY - w.frame.maxY) < 1 && panel.isVisible }
  panel.dock(to: w.windowNumber); check("docks beside the window", beside(), (panel.frame, w.frame))
  check("can take typing without activating the app", panel.canBecomeKey && panel.styleMask.contains(.nonactivatingPanel))
  w.setFrameOrigin(CGPoint(x: main.minX + 160, y: main.minY + 120)); check("moves with the window", await until(3, beside), (panel.frame, w.frame))
  w.orderOut(nil); check("hides with the window", await until(3) { !panel.isVisible })
  w.orderFront(nil); check("comes back with it", await until(3, beside), (panel.frame, w.frame))
  let other = NSWindow(contentRect: CGRect(x: main.minX + 30, y: main.minY + 30, width: 450, height: 400), styleMask: [.titled], backing: .buffered, defer: false); other.animationBehavior = .none  // or macOS reports a smaller frame while it opens
 
  other.isReleasedWhenClosed = false; other.orderFront(nil); try? await Task.sleep(for: .milliseconds(300))
  var order = [w, other]; panel.windows = { order.compactMap { BrowserWindows.one($0.windowNumber) } }
  order.reverse(); panel.toggle(); check("the button in another window moves the sidebar there", panel.isVisible && abs(panel.frame.minX - other.frame.maxX) < 1, (panel.frame, other.frame))
  panel.toggle(); check("the button in the same window closes it", !panel.isVisible)
  panel.toggle(); check("and opens it again", panel.isVisible); other.close()
  // A window as wide as the screen gives way, and gets its width back.
  let wide = NSWindow(contentRect: CGRect(x: main.minX, y: main.minY + 30, width: main.width, height: 400), styleMask: [.titled], backing: .buffered, defer: false); wide.animationBehavior = .none  // or macOS reports a smaller frame while it opens
 
  wide.isReleasedWhenClosed = false; wide.orderFront(nil); try? await Task.sleep(for: .milliseconds(300)); order = [wide]
  panel.setWidth = { at, width in if abs(at.width - wide.frame.width) < 1 { wide.setFrame(CGRect(origin: wide.frame.origin, size: CGSize(width: width, height: wide.frame.height)), display: true) } }
  panel.toggle(); check("a wide window makes room", await until(2) { abs(wide.frame.width + panel.frame.width - main.width) < 1 && abs(panel.frame.minX - wide.frame.maxX) < 1 }, (wide.frame, panel.frame)); try? await Task.sleep(for: .milliseconds(300))
  panel.toggle(); check("and gets its width back when the sidebar closes", await until(2) { abs(wide.frame.width - main.width) < 1 }, wide.frame); try? await Task.sleep(for: .milliseconds(300))
  panel.toggle(); _ = await until(2) { wide.frame.width < main.width }; wide.setFrame(CGRect(x: main.minX, y: main.minY + 30, width: 700, height: 400), display: true); try? await Task.sleep(for: .milliseconds(300))
  panel.toggle(); check("but not if the user resized it meanwhile", wide.frame.width == 700, wide.frame); wide.close()
  // Full screen: the sidebar floats, Safari's window isn't resized, and dragging sticks.
  let mac = CGRect(x: 0, y: 0, width: 1710, height: 1112)
  check("knows a full-screen window", Dock.fills(mac, mac, notch: 0) && Dock.fills(CGRect(x: 0, y: 38, width: 1710, height: 1074), mac, notch: 38) && !Dock.fills(CGRect(x: 0, y: 38, width: 1710, height: 1018), mac, notch: 38) && !Dock.fills(CGRect(x: 0, y: 25, width: 1710, height: 1087), mac, notch: 0))
  var resized = false; panel.setWidth = { _, _ in resized = true }; order = [w]; panel.toggle(inFullScreen: true)
  check("floats in full screen", panel.isVisible && panel.isFloating && panel.frame.maxX < w.frame.maxX && panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]), (panel.frame, w.frame))
  check("without resizing the window", !resized); check("and can be dragged", panel.isMovableByWindowBackground)
  panel.setFrameOrigin(CGPoint(x: main.minX + 90, y: main.minY + 90)); try? await Task.sleep(for: .milliseconds(700)); check("and stays where it's put", panel.frame.minX == main.minX + 90 && panel.isFloating, panel.frame)
  w.setFrameOrigin(CGPoint(x: main.minX + 130, y: main.minY + 100)); check("and docks again when full screen ends", await until(3) { !panel.isFloating && beside() }, (panel.frame, w.frame))
  panel.toggle()
  w.close(); panel.hide(); check("closes", !panel.isVisible)
  await keyChecks(here)
}

/// Keys go straight to our own panel, off screen, so the user's typing isn't touched.
@MainActor func keyChecks(_ here: String) async {
  let folder = temporary(), fake = ClaudeCode(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-I", here + "/fake-claude.py"], bridge: ["/bin/helper"])
  let model = SidebarModel(find: { fake }, folder: folder, defaults: UserDefaults(suiteName: "org.safaribridge.test.pictures")!)
  let panel = SidebarPanel(model, browser: "org.safaribridge.test.none")
  defer { model.shutDown(); panel.orderOut(nil); try? FileManager.default.removeItem(at: folder) }
  panel.setFrameOrigin(CGPoint(x: -4000, y: 0)); panel.orderFront(nil); try? await Task.sleep(for: .milliseconds(300))
  func press(_ s: String, _ code: UInt16 = 0, _ flags: NSEvent.ModifierFlags = []) {
    for kind in [NSEvent.EventType.keyDown, .keyUp] {
      if let e = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code) { panel.sendEvent(e) }
    }
  }
  func field(_ v: NSView?) -> NSView? { v is NSTextField ? v : v?.subviews.lazy.compactMap(field).first }
  if !(panel.firstResponder is NSText) { panel.makeFirstResponder(field(panel.contentView)) }
  for c in "long" { press(String(c)) }
  check("typing works", await until(2) { model.draft == "long" }, (model.draft, panel.firstResponder as Any))
  press("\r", 36, .shift); check("Shift-Return starts a new line", await until(2) { model.draft == "long\n" }, model.draft)
  press("\u{7f}", 51); _ = await until(2) { model.draft == "long" }
  press("\r", 36); check("Return sends", await until(3) { model.said == "a" }, model.items)
  press("\u{1b}", 53); check("Esc stops", await until(3) { model.state == .idle && model.notices.contains("Stopped") }, (model.state, model.notices))
}
