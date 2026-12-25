import AppKit
import SwiftUI

/// Uses the signed-in Claude Code for real, so it costs a little of the user's plan. The bridge is a stand-in.
@MainActor func live(_ here: String, _ site: String) async {
  let folder = temporary(), marker = "walrus", record = folder.path + ".log"
  let suite = "org.safaribridge.test.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
  defaults.set("haiku", forKey: "sidebarModel")
  defer { for f in [folder.path, record] { try? FileManager.default.removeItem(atPath: f) }; defaults.removePersistentDomain(forName: suite) }
  let model = SidebarModel(find: { try ClaudeCode.find(bridge: ["/usr/bin/python3", "-I", here + "/standin-bridge.py", site, record]) }, folder: folder, defaults: defaults)
  var pieces = 0, last = ""
  let watch = model.objectWillChange.sink { DispatchQueue.main.async { if model.said != last { last = model.said; pieces += 1 } } }
  defer { watch.cancel() }

  model.prepare(); check("the installed Claude Code starts and lists its models", await until(20) { model.models.count > 1 }, model.items)
  model.ask("Open a tab, go to \(site)/article and tell me in about 60 words what the page says.")
  check("asks before opening the page", await until(40) { model.answerable }, model.items)
  check("the question names the page", model.questions.first?.step.title == "Open \(site)/article", model.questions)
  model.answer(.once); check("finishes", await until(40) { model.state == .idle }, model.items)
  check("answers from the page", model.said.lowercased().contains(marker) && model.steps.count >= 3 && model.steps.allSatisfy { $0.state == .done }, model.items)
  check("the answer streams (\(pieces) updates)", pieces > 2)

  model.mode = .act; model.ask("Go to \(site)/wait-forever in the same tab.")
  let isLoading = { (try? String(contentsOfFile: record, encoding: .utf8))?.components(separatedBy: "call navigate").count == 3 }
  check("starts a page that never loads", await until(40, isLoading), model.items)
  let t = Date(); model.stop(); check("Stop ends the turn", await until(6) { model.state == .idle } && !model.notices.contains("in time"), model.notices)
  print("    Stop took \(String(format: "%.1f", -t.timeIntervalSinceNow)) s")
  check("Stop reaches the running tool", await until(5) { (try? String(contentsOfFile: record, encoding: .utf8))?.contains("cancelled") == true })
  model.ask("Which animal was the first page about? One word."); _ = await until(40) { model.state == .idle }
  check("remembers the chat after Stop", model.said.lowercased().components(separatedBy: "|").last?.contains(marker) == true, model.said)

  let log = ClaudeCode.log(for: folder); check("Claude Code keeps a connection log while it runs", FileManager.default.fileExists(atPath: log.path), log.path)
  model.shutDown(); check("the log is gone as soon as the app may quit", !FileManager.default.fileExists(atPath: log.path))
  let saved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects/\(log.lastPathComponent)")
  let files = FileManager.default.enumerator(at: saved, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
  check("Claude Code saved no chat", files.isEmpty, files)
}

/// Draws the sidebar in several states and sizes, off screen.
@MainActor func pictures(_ folder: String, logo: String, readme: Bool = false) async {
  let find: @Sendable () throws -> ClaudeCode = { sleep(60); throw ClaudeCode.Problem.notInstalled }  // never gets this far
  func json(_ d: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: d) }
  func draw(_ name: String, width: CGFloat = 380, height: CGFloat = 720, dark: Bool = false, _ fill: (SidebarModel) -> Void) async {
    let m = SidebarModel(find: find, defaults: UserDefaults(suiteName: "org.safaribridge.test.pictures")!); m.openSettings = {}; m.buttonDelay = .zero; m.logo = NSImage(contentsOfFile: logo)
    m.handle(.models([ModelChoice(id: "default", name: "Default (recommended)", about: "")])); fill(m)
    let w = NSWindow(contentRect: CGRect(x: -3000, y: 0, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let v = NSHostingView(rootView: SidebarView(model: m)); v.sizingOptions = []; w.contentView = v; v.frame.size = CGSize(width: width, height: height)
    try? await Task.sleep(for: .milliseconds(400)); v.layoutSubtreeIfNeeded()
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return check("draws \(name)", false) }
    v.cacheDisplay(in: v.bounds, to: rep)
    check("draws \(name)", (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))) != nil)
    w.close()
  }
  func act(_ m: SidebarModel, _ id: String, _ tool: String, _ d: [String: Any], done: String? = nil, error: Bool = false) {
    m.handle(.step(id: id, tool: "mcp__safari__\(tool)", input: json(d))); if let done { m.handle(.stepDone(id: id, text: done, isError: error, image: nil)) }
  }
  func start(_ m: SidebarModel) {
    m.ask("Find the cheapest train to Graz on Friday and fill in the form.")
    m.handle(.textStarted); m.handle(.text("I'll look at the **timetable** first."))
    act(m, "1", "tabs_context", [:], done: ""); act(m, "2", "read_page", ["tabId": 5], done: "- button \"Continue to passengers\" [ref_0_4_12]")
  }
  if readme {
    func cabins(_ m: SidebarModel) { m.ask("Which cabin is free on 14 March and takes dogs? Fill in the form for two people, but don't send it.") }
    func answer(_ m: SidebarModel) {
      cabins(m); act(m, "1", "tabs_context", [:], done: ""); act(m, "2", "read_page", ["tabId": 5], done: "Cabin,Arrival,People,Dogs".split(separator: ",").enumerated().map { "- textbox \"\($1)\" [ref_0_2_\($0)]" }.joined(separator: "\n"))
      m.handle(.textStarted); m.handle(.text("Only **Pine Cabin** is free on 14 March and takes dogs. It costs €84 a night.\n\nI'll fill in the form now."))
    }
    let d: [String: Any] = ["ref": "ref_0_2_0", "value": "Pine Cabin", "tabId": 5]
    await draw("1", height: 748) { m in cabins(m); m.handle(.thinking) }
    await draw("2", height: 748) { m in answer(m); act(m, "3", "form_input", d); m.handle(.permission(request: "r", step: "3", tool: "mcp__safari__form_input", input: json(d))) }
    await draw("3", height: 748) { m in
      answer(m); for (i, v) in ["Pine Cabin", "14 March", "2", "1"].enumerated() { act(m, "f\(i)", "form_input", ["ref": "ref_0_2_\(i)", "value": v, "tabId": 5], done: "") }
      m.handle(.textStarted); m.handle(.text("The form is ready:\n\n- **Pine Cabin**, 14 March\n- 2 people, 1 dog\n\nI haven't sent it. Check it, then click **Request booking** yourself."))
      m.handle(.turnEnded(error: nil))
    }
    await draw("4", height: 748) { m in
      m.ask("Put the two places I'm looking at side by side and compare them."); act(m, "1", "tabs_context", [:], done: "")
      for i in 5...6 { act(m, "t\(i)", "get_page_text", ["tabId": i], done: "") }
      act(m, "w", "safari_windows", ["action": "arrange", "tabIds": [5, 6]], done: "")
      m.handle(.textStarted); m.handle(.text("They're side by side now.\n\n- **Larch Lake** is €7 cheaper, takes dogs and has its own kitchen.\n- **Stone Ferry Inn** is much closer to the station: 300 m instead of 1.2 km.\n\nWith a dog, I'd pick Larch Lake."))
      m.handle(.turnEnded(error: nil))
    }
    return
  }
  for dark in [false, true] {
    let n = dark ? "-dark" : ""
    await draw("welcome" + n, dark: dark) { _ in }
    await draw("question" + n, dark: dark) { m in
      start(m); m.handle(.textStarted); m.handle(.text("The cheapest trains are:\n\n- **08:58**, €19.90\n- 10:58, €24.90\n\nSee [the timetable](https://example.com)."))
      let d: [String: Any] = ["action": "left_click", "ref": "ref_0_4_12", "tabId": 5]
      act(m, "9", "computer", d); m.handle(.permission(request: "r", step: "9", tool: "mcp__safari__computer", input: json(d)))
    }
    await draw("answer" + n, dark: dark) { m in
      start(m); m.handle(.textStarted); m.handle(.text("## Friday to Graz\n\nThere are three direct trains before noon, and the first one is the cheapest.\n\n1. 08:58, €19.90\n2. 09:58, €27.40\n\n> Prices change often.\n\n```\nWien Hbf 08:58 -> Graz Hbf 11:33\n```\n\nThe code is `ABC-1`."))
      act(m, "3", "navigate", ["url": "https://tickets.example.com/a/very/long/address/that/does/not/fit?from=Wien&to=Graz"], done: "The user has blocked this site.", error: true)
      if let s = m.items.last { m.expanded.insert(s.id) }; m.choose(mode: .act); m.handle(.thinking)
    }
  }
  await draw("narrow", width: 300) { m in start(m); let d: [String: Any] = ["action": "type", "text": "Ana Horvat"]; act(m, "9", "computer", d); m.handle(.permission(request: "r", step: "9", tool: "mcp__safari__computer", input: json(d))) }
}
