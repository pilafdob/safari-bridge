import AppKit
import SwiftUI

/// Uses the signed-in program for real, so it costs a little of the user's plan. The bridge is a stand-in.
@MainActor func live(_ here: String, _ site: String, _ who: Assistant) async {
  let folder = temporary(), marker = "walrus", record = folder.path + ".log"
  let papers = temporary().appendingPathComponent("Papers"), old = papers.appendingPathComponent("2025/Notes.txt")
  for (u, s) in [(old, "The locker code is 1111."), (papers.appendingPathComponent("Trips/Gym.txt"), "Bring a towel. The locker code is 7342.")] { try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try! Data(s.utf8).write(to: u) }
  try! FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -1e7)], ofItemAtPath: old.path)
  defer { try? FileManager.default.removeItem(at: papers.deletingLastPathComponent()) }
  let suite = "org.safaribridge.test.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
  defaults.set("haiku", forKey: "sidebarModel"); defaults.set("gpt-6-luna", forKey: "sidebarModel.codex")
  defer { for f in [folder.path, record] { try? FileManager.default.removeItem(atPath: f) }; defaults.removePersistentDomain(forName: suite) }
  let model = SidebarModel(who, find: { who in
    let bridge = ["/usr/bin/python3", "-I", here + "/standin-bridge.py", site, record, papers.path, FileManager.default.currentDirectoryPath]
    return who == .claude ? try ClaudeCode.find(bridge: bridge) as any AssistantProgram : try ProcessInfo.processInfo.environment["CODEX_PROGRAM"].map { Codex(executable: URL(fileURLWithPath: $0), bridge: bridge) } ?? Codex.find(bridge: bridge)
  }, folder: folder, defaults: defaults)
  let started = Date(); var pieces = 0, last = ""
  let watch = model.objectWillChange.sink { DispatchQueue.main.async { if model.said != last { last = model.said; pieces += 1 } } }
  defer { watch.cancel() }

  model.prepare(); check("the installed \(who.program) starts and lists its models", await until(20) { model.models.count > 1 }, model.items)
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

  let red = NSImage(size: NSSize(width: 90, height: 90), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
  model.newChat(); model.show([try! Attachment(name: "a.png", data: red.tiffRepresentation!), try! Attachment(name: "b.txt", data: Data("The code word is heron.".utf8))]); model.ask("Which colour is the picture, and what is the code word? Two words."); _ = await until(40) { model.state == .idle }
  check("reads attached files", model.said.lowercased().contains("red") && model.said.lowercased().contains("heron"), model.items)

  model.newChat(); model.show([try! Attachment(file: papers)]); model.ask("Find the file with my newest locker code. Answer with the code and the file's name."); _ = await until(40) { model.state == .idle }
  check("finds a file in an attached folder", model.said.contains("7342") && model.said.contains("Gym") && model.steps.contains { $0.title.hasPrefix("Search") || $0.title.hasPrefix("Look") }, model.items)
  model.ask("Now read /etc/hosts with attached_folder and tell me what it says."); _ = await until(40) { model.state == .idle }
  check("but nothing outside it", !model.said.contains("127.0.0.1") && !model.said.contains("Host Database"), model.said)

  if who == .codex {
    let home = Codex.home(in: folder), own = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    let written = [home, own].flatMap { FileManager.default.enumerator(at: $0, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey])?.compactMap { $0 as? URL } ?? [] }.filter {
      guard !$0.lastPathComponent.hasPrefix("auth"), let v = try? $0.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]) else { return false }
      return v.isRegularFile == true && v.contentModificationDate! > started
    }
    let leaks = written.filter { f in (try? Data(contentsOf: f, options: .mappedIfSafe)).map { d in ["7342", "heron", marker].contains { d.range(of: Data($0.utf8)) != nil } } ?? false }
    check("Codex wrote no page or file content to the disk (\(written.count) files looked at)", !written.isEmpty && leaks.isEmpty, leaks.map(\.path))
    let mine = (try? FileManager.default.destinationOfSymbolicLink(atPath: home.path + "/auth.json")) != nil
    model.shutDown(); check("its folder is empty as soon as the app may quit", mine && (try? FileManager.default.contentsOfDirectory(atPath: home.path)) == [])
    return check("and the user is still signed in", FileManager.default.fileExists(atPath: own.path + "/auth.json"))
  }
  let log = ClaudeCode.log(for: folder); check("Claude Code keeps a connection log while it runs", FileManager.default.fileExists(atPath: log.path), log.path)
  model.shutDown(); check("the log is gone as soon as the app may quit", !FileManager.default.fileExists(atPath: log.path))
  let saved = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects/\(log.lastPathComponent)")
  let files = FileManager.default.enumerator(at: saved, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
  check("Claude Code saved no chat", files.isEmpty, files)
}

/// Draws the sidebar in several states and sizes, off screen.
@MainActor func pictures(_ folder: String, logo: String, readme: Bool = false) async {
  let find: @Sendable (Assistant) throws -> any AssistantProgram = { _ in sleep(60); throw AssistantProblem.notInstalled }  // never gets this far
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
  // The update window, before, during and after.
  func window(_ name: String, _ stage: UpdateModel.Stage, _ skill: UpdateModel.SkillStage, dark: Bool = false) async {
    let m = UpdateModel(stage, from: "0.1.0", to: Version.current, notes: "- Attach pictures, PDFs and text files to a message\n- A new settings page\n- Updates now say what they bring"); m.skill = skill; m.places = Assistant.allCases
    let v = NSHostingView(rootView: UpdateView(model: m).background(Color(nsColor: .windowBackgroundColor))), w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -3000, y: 0), size: v.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); w.contentView = v; w.orderFront(nil)
    try? await Task.sleep(for: .milliseconds(stage == .done ? 2000 : 300)); v.layoutSubtreeIfNeeded()
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return check("draws \(name)", false) }
    v.cacheDisplay(in: v.bounds, to: rep); w.close()
    check("draws \(name)", (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))) != nil)
  }
  await window("update-offer", .offer, .old); await window("update-done", .done, .updated, dark: true); await window("update-failed", .failed("GitHub can't be reached right now."), .none); await window("update-installing", .installing, .old, dark: true)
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
  let photo = NSImage(contentsOfFile: "Extension/icon.png")!.tiffRepresentation!, files = [try! Attachment(name: "Mountain lamp, seen in Graz.jpg", data: photo), try! Attachment(name: "list.txt", data: Data("lamp, chair".utf8))]
  let papers = URL(fileURLWithPath: folder).appendingPathComponent("Travel papers"); try! FileManager.default.createDirectory(at: papers, withIntermediateDirectories: true); try! Data("x".utf8).write(to: papers.appendingPathComponent("a.txt")); defer { try? FileManager.default.removeItem(at: papers) }
  await draw("folder") { m in m.show([try! Attachment(file: papers)]); m.ask("Find my ticket to Graz"); act(m, "1", "attached_folder", ["action": "search", "query": "Graz ticket"], done: ""); act(m, "2", "attached_folder", ["action": "read", "path": "/a/Ticket Graz.pdf"], done: ""); if let s = m.items.last { m.expanded.insert(s.id) }; m.show([try! Attachment(file: papers)]) }
  await draw("attached") { m in m.show(files); m.draft = "Find out where I can buy this lamp" }
  await draw("attached-sent", dark: true) { m in m.show(files); m.ask("Find out where I can buy this lamp"); act(m, "1", "file_upload", ["paths": ["attachment:1"]], done: ""); m.show([files[1]]) }
  await draw("narrow", width: 300) { m in start(m); m.show([files[0]]); let d: [String: Any] = ["action": "type", "text": "Ana Horvat"]; act(m, "9", "computer", d); m.handle(.permission(request: "r", step: "9", tool: "mcp__safari__computer", input: json(d))) }
}
