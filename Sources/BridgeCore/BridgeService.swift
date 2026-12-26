import Foundation

/// `image` is a base64 JPEG.
struct ToolResult: Equatable { var text: String; var isError = false; var image: String? }

enum Approval { case deny, once, always }

/// Something that needs the user's yes even on a site Claude may use. `detail` is the exact code or files.
struct Special {
  enum Kind {
    case code, files
    /// The sites where the user always allows this kind. A yes for one kind never covers the other.
    var sites: WritableKeyPath<Settings, Set<String>> { switch self { case .code: \.scriptSites; case .files: \.uploadSites } }
  }
  var kind: Kind, warning: String, detail: String
}
struct Question { var site: String, action: String, special: Special?, who = Assistant.claude.name }

struct LogEntry: Codable, Equatable { var time = Date(); var site: String; var action: String; var outcome: String }

/// Runs each tool call: ownership check, policy, approval, extension, log.
@MainActor final class BridgeService {
  var policy = PolicyEngine() { didSet { if policy.saved != oldValue.saved { changed(policy.saved) } } }
  /// Sends a command to every copy of the extension. Copies that aren't the target ignore it.
  var send: ([String: Any]) -> Void = { _ in }
  var approve: (Question) async -> Approval = { _ in .deny }
  var log: (LogEntry) -> Void = { _ in }
  var readLog: () -> [LogEntry] = { [] }
  var clearLog: () -> Void = {}
  /// Told whether the Safari window is in full screen.
  var toggleSidebar: (Bool) -> Void = { _ in }
  /// A file the user attached to the sidebar's chat, by the name Claude has for it.
  var attachment: (String) -> (name: String, data: Data)? = { _ in nil }
  /// Lists, searches or reads in the folders attached to the sidebar's chat. `logged` names the action for the activity list.
  var folder: @MainActor ([String: Any]) async throws -> (text: String, image: Data?, logged: String) = { _ in throw Failure("No folder is attached.") }
  var updater: Updater?
  /// Opens the window that says what an update brings. Only a click there installs it.
  var showUpdate: () -> Void = {}
  /// The skill in the user's Claude Code and Codex: how it's doing, and installing or removing it.
  var skills: () -> [String: Any] = { [:] }, changeSkill: (Assistant, Bool) -> Void = { _, _ in }
  /// The part of the screen windows may fill, and what to do once they were arranged. The sidebar needs its own strip.
  var desk: () -> CGRect = { CGRect(x: 0, y: 25, width: 1440, height: 800) }, arranged: (CGRect) -> Void = { _ in }
  var changed: (Saved) -> Void = { _ in }
  /// Right after the app starts, calls wait until this moment for Safari to connect.
  var connectBy = Date.distantPast
  /// When the chosen profile's extension last sent anything. It does so every 30 seconds unless Safari put it to sleep.
  var lastHeard = Date.distantPast
  private(set) var everySite = false
  var timeout: Duration = .seconds(35)

  /// `scale` turns page pixels into the pixels of the last screenshot Claude saw.
  /// `shared` is a tab of the user's. `sidebarOnly` tabs don't exist for Claude Code or other apps.
  /// `owner` is the session that opened it. Other sessions don't see the tab while that one is running.
  struct Tab { var shared: Bool; var scale = 1.0; var sidebarOnly = false; var owner: Session? }
  var isRunning: (Session) -> Bool = { $0.isRunning }
  private var opening: Task<Int, Error>?
  /// Tabs Claude may use. Valid for one run of the extension only, because Safari renumbers tabs when it reloads.
  var tabs: [Int: Tab] = [:]
  private var run: String?
  private(set) var profiles: [String: String] = [:]  // profile -> current run
  private var waiting: [String: CheckedContinuation<Void, Never>] = [:], answers: [String: Result<[String: Any], Error>] = [:]

  /// The user's open tabs as last listed for the sidebar, and the site each was on.
  private var seen: [Int: String] = [:]
  private var question: Task<Approval, Never>?

  struct Failure: Error { let message: String; init(_ m: String) { message = m } }

  // MARK: Tool calls

  func call(_ tool: String, _ args: [String: Any]) async -> ToolResult {
    do {
      if tool == "attached_folder" { return try await attachedFolder(args) }
      try await prepare()
      if tool == "computer", ["screenshot", "zoom"].contains(args["action"] as? String) { return try await screenshot(try await ownedTab(args), args) }
      return ToolResult(text: try await perform(tool, args))
    }
    catch let e as Failure { return ToolResult(text: e.message, isError: true) }
    catch { return ToolResult(text: "\(error)", isError: true) }
  }

  private func prepare() async throws {
    try refuseIfStopped()
    // Asleep, not gone: if the same run answers again, Claude keeps its tabs.
    if run != nil, -lastHeard.timeIntervalSinceNow > 75 { profiles = [:]; connectBy = Date().addingTimeInterval(35); send(["command": "hello"]) }
    while let p = policy.settings.profile, profiles[p] == nil, Date() < connectBy { try await Task.sleep(for: .milliseconds(100)) }
    try refuseIfStopped()
  }

  private func perform(_ tool: String, _ args: [String: Any]) async throws -> String {
    switch tool {
    case "tabs_context":
      try requireProfile()
      if Caller.isSidebar { return try await describeOpenTabs() }
      if !mine.contains(where: { $0.value.shared }), own.isEmpty, args["createIfEmpty"] as? Bool == true { _ = try await openTab() }
      return try await describeTabs()
    case "tabs_create":
      try requireProfile()
      let beside = args["besideTab"] == nil ? nil : try await ownedTab(["tabId": args["besideTab"]!])
      let id = try await openTab(newWindow: args["newWindow"] as? Bool ?? false, beside: beside)
      record("", tool, "done")
      return "Opened tab \(id)."
    case "tabs_close":
      let id = try await ownedTab(args)
      guard tabs[id]?.shared == false else { throw Failure("Tab \(id) belongs to the user, so Claude can't close it.") }
      _ = try await ask("close", ["tabId": id])
      tabs[id] = nil
      record("", tool, "done")
      return "Closed tab \(id)."
    case "navigate": return try await navigate(try await ownedTab(args), args)
    case "get_page_text": return try await pageText(try await ownedTab(args), args)
    case "read_page": return try await readPage(try await ownedTab(args), args)
    case "find": return try await find(try await ownedTab(args), args)
    case "form_input": return try await formInput(try await ownedTab(args), args)
    case "computer": return try await computer(try await ownedTab(args), args)
    case "javascript_tool": return try await javascript(try await ownedTab(args), args)
    case "file_upload": return try await upload(try await ownedTab(args), args)
    case "read_console_messages": return try await console(try await ownedTab(args), args)
    case "read_network_requests": return try await network(try await ownedTab(args), args)
    case "safari_windows": return try await windowTool(args)
    case "resize_window": return try await resize(try await ownedTab(args), args)
    default: throw Failure("Unknown tool: \(tool)")
    }
  }

  func refuseIfStopped() throws { if policy.stopped { throw Failure(PolicyEngine.stoppedText) } }

  func navigate(_ id: Int, _ args: [String: Any], approved given: String? = nil) async throws -> String {
    let raw = (args["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else { throw Failure("navigate needs a url.") }
    var approved = given
    if raw == "back" || raw == "forward" {
      _ = try await ask("history", ["tabId": id, "direction": raw])
    } else {
      let hasScheme = raw.range(of: "^[A-Za-z][A-Za-z0-9+.-]*:(//|(?![0-9]+(/|$)))", options: .regularExpression) != nil
      guard let url = URL(string: hasScheme ? raw : "https://" + raw) else { throw Failure("That isn't a valid address.") }
      approved = try await authorize(url, "navigate", "open this site", approved: given)
      _ = try await ask("navigate", ["tabId": id, "url": url.absoluteString, "origin": Self.origin(url)])
    }
    // The page may have redirected, so the final address is checked before anything about it is reported.
    let (url, title) = try await tabInfo(id)
    guard let url else { return "Tab \(id) is on an empty page." }
    try await stayOnlyIfAllowed(id, url, approved: approved)
    return "Tab \(id) is now at \(url.absoluteString)\nTitle: \(title)"
  }

  /// Sends Claude's own tab away from a page the rules, or the user, don't allow.
  func stayOnlyIfAllowed(_ id: Int, _ url: URL, approved: String?) async throws {
    do { try await authorize(url, "navigate", "open this site", approved: approved) }
    catch { if tabs[id]?.shared == false { _ = try? await ask("leave", ["tabId": id]) }; throw error }
  }

  static func origin(_ url: URL) -> String {
    let port = url.port.flatMap { ($0 == 443 && url.scheme == "https") || ($0 == 80 && url.scheme == "http") ? nil : ":\($0)" } ?? ""
    return "\(url.scheme!.lowercased())://\(url.host(percentEncoded: true)!.lowercased())\(port)"
  }

  /// Returns the site once the user's rules, or the user, allow it. `approved` is a site already allowed for this same call.
  /// `special` always needs its own yes, unless the user always allows that kind on this exact site.
  @discardableResult
  func authorize(_ url: URL, _ tool: String, _ purpose: String, approved: String? = nil, special: Special? = nil) async throws -> String {
    let site = PolicyEngine.site(of: url) ?? ""
    while true {
      switch policy.decide(url) {
      case .allow where special.map { policy.settings[keyPath: $0.kind.sites].contains(site) } ?? true: record(site, tool, "allowed"); return site
      case .deny(let why): record(site, tool, "refused"); throw Failure(why)
      case .ask where special == nil && site == approved: return site
      case .ask, .allow:
        // One question at a time. The answer to an earlier one may settle this one, so decide again after it.
        if let question { _ = await question.value; try Task.checkCancellation(); continue }
        // Cleared before the answer is handed out, so a waiting call never finds a question that is already over.
        let asking = Task { defer { question = nil }; return await approve(Question(site: site, action: purpose, special: special, who: who)) }
        question = asking
        let answer = await withTaskCancellationHandler { await asking.value } onCancel: { asking.cancel() }
        try Task.checkCancellation()
        // Stop, or a block, may have come in while the question was open.
        if case .deny(let why) = policy.decide(url) { record(site, tool, "refused"); throw Failure(why) }
        switch answer {
        case .deny: record(site, tool, "refused by user"); throw Failure("The user didn't allow this on \(site).")
        case .once: record(site, tool, "allowed once")
        case .always:
          if let special { policy.settings[keyPath: special.kind.sites].insert(site) } else { policy.settings.siteRules[site] = .allow }
          record(site, tool, "always allowed")
        }
        return site
      }
    }
  }

  /// The tabs the client asking now may use.
  var mine: [Int: Tab] { Caller.isSidebar ? tabs : tabs.filter { !$0.value.sidebarOnly && ($0.value.shared || !isTaken($0.value)) } }
  /// Whether another session that is still running opened this tab.
  private func isTaken(_ tab: Tab) -> Bool { tab.owner != Caller.session && tab.owner.map(isRunning) == true }
  /// The tabs this very session opened, oldest first.
  private var own: [Int] { tabs.filter { !$0.value.shared && $0.value.sidebarOnly == Caller.isSidebar && $0.value.owner == Caller.session }.keys.sorted() }
  func newTab() -> Tab { Tab(shared: false, sidebarOnly: Caller.isSidebar, owner: Caller.session) }
  /// Whoever goes on with a tab that an ended session left open gets all of that session's tabs, so two never share its window.
  private func adopt(_ id: Int) {
    guard !Caller.isSidebar, let tab = tabs[id], !tab.shared, tab.owner != Caller.session else { return }
    for (other, t) in tabs where !t.shared && !t.sidebarOnly && t.owner == tab.owner { tabs[other]?.owner = Caller.session }
  }

  // MARK: The user's open tabs, for the sidebar only

  /// Lists them without touching the pages. Private windows and blocked sites are left out.
  func describeOpenTabs() async throws -> String {
    let r = try await ask("tabs", [:]); var lines: [String] = [], now: [Int: String] = [:]
    for t in r["tabs"] as? [[String: Any]] ?? [] {
      guard let id = (t["id"] as? NSNumber)?.intValue, let url = (t["url"] as? String).flatMap(URL.init), let site = PolicyEngine.site(of: url), let origin = t["origin"] as? String else { continue }
      let notes = [tabs[id]?.shared == false ? "opened by Claude" : nil, t["front"] as? Bool == true ? "the user is looking at this one" : nil].compactMap { $0 }
      let note = notes.isEmpty ? "" : " (\(notes.joined(separator: ", ")))"
      switch policy.decide(url) {
      case .deny: continue
      case .ask: lines.append("\(id): on \(site), where the user is asked first\(note)")
      // Without what follows ? or #, which can hold logins and searches.
      case .allow: lines.append("\(id): \((t["title"] as? String ?? "").prefix(120)) | \((origin + url.path).prefix(200))\(note)")
      }
      now[id] = origin
    }
    seen = now
    for id in tabs.keys.sorted() where tabs[id]?.shared == false && now[id] == nil {
      if let (url, _) = try? await tabInfo(id), url == nil { lines.append("\(id): empty tab (opened by Claude)") }
    }
    if let n = r["empty"] as? Int, n > 0 { lines.append("Empty tabs the user has open: \(n). tabs_create uses one of them instead of opening another.") }
    return lines.isEmpty ? "No page is open that Claude can use. Use tabs_create." : lines.joined(separator: "\n")
  }

  /// When the sidebar closes, Claude's access to the user's tabs ends with it.
  func sidebarClosed() {
    seen = [:]
    for (id, tab) in tabs where tab.shared && tab.sidebarOnly { tabs[id] = nil; Task { _ = try? await ask("drop", ["id": id]) } }
  }

  func describeTabs() async throws -> String {
    guard !mine.isEmpty else { return "Claude has no tabs. Use tabs_create, or, if the user means a page they have open, ask them to share that tab in \(Product.name)'s settings." }
    var lines: [String] = []
    for id in mine.keys.sorted() {
      guard let tab = tabs[id] else { continue }
      let shared = tab.shared ? " (shared by the user)" : tab.owner != Caller.session ? " (left open by an earlier session)" : ""
      let url: URL?, title: String
      do { (url, title) = try await tabInfo(id) }
      catch let e as Failure { lines.append("\(id): \(e.message)\(shared)"); continue }
      guard let url else { lines.append("\(id): empty tab\(shared)"); continue }
      switch policy.decide(url) {
      case .deny: lines.append("\(id): on a page Claude can't use\(shared)")
      case .ask(let site): lines.append("\(id): on \(site), where the user is asked first\(shared)")
      case .allow: lines.append("\(id): \(title) | \(url.absoluteString)\(shared)")
      }
    }
    return lines.joined(separator: "\n")
  }

  /// Opens a tab in this session's own window, which is made if there is none. `beside` picks the window of that tab, if it's one of Claude's.
  /// One at a time, so several calls at once don't each find no window yet.
  func openTab(newWindow: Bool = false, beside: Int? = nil) async throws -> Int {
    let before = opening, task = Task { _ = try? await before?.value; return try await openNow(newWindow, beside) }
    opening = task
    return try await task.value
  }
  private func openNow(_ newWindow: Bool, _ beside: Int?) async throws -> Int {
    try refuseIfStopped()
    let near = newWindow ? [] : (beside.map { [$0] } ?? []) + own
    let r = try await ask("open", ["reuse": Caller.isSidebar && !newWindow, "beside": near])
    guard let id = (r["tabId"] as? NSNumber)?.intValue else { throw Failure("Safari didn't open a tab.") }
    tabs[id] = newTab()
    return id
  }

  func tabInfo(_ id: Int) async throws -> (URL?, String) {
    let r = try await ask("info", ["tabId": id])
    if r["hidden"] as? Bool == true { throw Failure("Safari hides this page from \(Product.name). Ask the user to allow it on every website: Safari > Settings > Extensions > \(Product.name).") }
    let text = r["url"] as? String ?? ""
    guard !text.isEmpty else { return (nil, "") }
    guard let url = URL(string: text) else { throw Failure("Safari returned an address that can't be checked.") }
    return (url, r["title"] as? String ?? "")
  }

  func ownedTab(_ args: [String: Any]) async throws -> Int {
    try requireProfile()
    guard let n = args["tabId"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue == Double(n.intValue) else { throw Failure("A tabId is needed. Use tabs_context to get one.") }
    // Same answer whether or not the tab exists, so Claude can't probe for the user's tabs.
    if Caller.isSidebar, tabs[n.intValue] == nil, let origin = seen[n.intValue], let site = URL(string: origin).flatMap(PolicyEngine.site), policy.rule(for: site) != .block {
      _ = try await ask("take", ["id": n.intValue, "origin": origin])
      tabs[n.intValue] = Tab(shared: true, sidebarOnly: true)
    }
    guard mine[n.intValue] != nil else { throw Failure("Tab \(n.intValue) isn't one Claude can use. Use tabs_context to see the ones it can.") }
    adopt(n.intValue)
    return n.intValue
  }

  func requireProfile() throws {
    guard !profiles.isEmpty else { throw Failure("Safari isn't connected. Ask the user to open Safari and turn on the \(Product.name) extension.") }
    guard let p = policy.settings.profile else { throw Failure("Ask the user to click the \(Product.name) button in Safari's toolbar and choose \"Let Claude work in this profile\".") }
    guard profiles[p] != nil else { throw Failure("The Safari profile chosen for Claude isn't connected. Ask the user to open a window in it.") }
  }

  func record(_ site: String, _ action: String, _ outcome: String) { log(LogEntry(site: site, action: action, outcome: outcome)) }

  /// Who is asking, for the words the user sees.
  var who: String { (Caller.isSidebar ? policy.settings.assistant : Caller.client.flatMap(Assistant.init) ?? .claude).name }

  // MARK: Extension messages

  func ask(_ command: String, _ args: [String: Any]) async throws -> [String: Any] {
    guard let profile = policy.settings.profile, let run else { throw Failure("Safari isn't connected.") }
    let id = UUID().uuidString
    let seconds = Double(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18
    let message: [String: Any] = ["id": id, "profile": profile, "run": run, "command": command, "args": args, "who": who,
                                  "expires": (Date().timeIntervalSince1970 + min(seconds, 10)) * 1000]
    let late = Task { try await Task.sleep(for: timeout); finish(id, .failure(Failure("Safari didn't answer in time."))) }
    defer { late.cancel() }
    await withCheckedContinuation { waiting[id] = $0; send(message) }
    guard let r = try answers.removeValue(forKey: id)?.get() else { throw Failure("Safari gave no answer.") }
    if let e = r["error"] as? String { throw Failure(e) }
    return r["result"] as? [String: Any] ?? [:]
  }

  private func finish(_ id: String, _ r: Result<[String: Any], Error>) {
    guard let c = waiting.removeValue(forKey: id) else { return }
    answers[id] = r
    c.resume()
  }

  private func useRun(of profile: String?) {
    let new = profile.flatMap { profiles[$0] }
    guard new != run else { return }
    run = new
    tabs = [:]; seen = [:]
    for id in Array(waiting.keys) { finish(id, .failure(Failure("Safari's connection was reset. Use tabs_context to start again."))) }
  }

  /// Safari quit. Its tab numbers mean nothing any more.
  func disconnected() { profiles = [:]; connectBy = .distantPast; useRun(of: nil) }

  /// Handles a message from the extension and returns the answer for it.
  func fromExtension(_ m: [String: Any]) -> [String: Any] {
    guard let profile = m["profile"] as? String, let run = m["run"] as? String, let type = m["type"] as? String else { return [:] }
    if type == "hello" {
      profiles[profile] = run
      let isClaude = policy.settings.profile == profile
      if isClaude { useRun(of: profile); lastHeard = Date(); everySite = m["everySite"] as? Bool ?? everySite }
      return ["ok": true, "isClaudeProfile": isClaude]
    }
    guard profiles[profile] == run else { return ["reconnect": true] }
    let isClaude = policy.settings.profile == profile
    if isClaude || type == "useProfile" { lastHeard = Date() }
    let tab = (m["tabId"] as? NSNumber)?.intValue
    switch type {
    case "reply": if isClaude, let id = m["id"] as? String { finish(id, .success(m)) }
    case "closed": if isClaude, let tab { tabs[tab] = nil }
    // Everything below comes from the user's clicks on the toolbar button and settings page.
    case "sidebar": if isClaude { toggleSidebar(m["fullScreen"] as? Bool ?? false) }
    case "useProfile": policy.settings.profile = profile; useRun(of: profile)
    case "share": if isClaude, let tab { tabs[tab] = Tab(shared: true); record("", "share tab", "by user") }
    case "unshare": if isClaude, let tab { tabs[tab] = nil; record("", "unshare tab", "by user") }
    case "rule":
      if let s = m["url"] as? String, let site = URL(string: s).flatMap(PolicyEngine.site) { policy.settings.siteRules[site] = (m["rule"] as? String).flatMap { SiteRule(rawValue: $0) } }
    case "forgetScripts": if let s = m["url"] as? String, let site = URL(string: s).flatMap(PolicyEngine.site) { policy.settings.scriptSites.remove(site) }
    case "forgetUploads": if let s = m["url"] as? String, let site = URL(string: s).flatMap(PolicyEngine.site) { policy.settings.uploadSites.remove(site) }
    case "stop": stop()
    case "resume": policy.stopped = false
    case "askNewSites": if let on = m["on"] as? Bool { policy.settings.askNewSites = on }
    case "clearLog": clearLog()
    case "autoUpdate": if let on = m["on"] as? Bool { policy.settings.autoUpdate = on }
    case "assistant": if let a = (m["who"] as? String).flatMap(Assistant.init) { policy.settings.assistant = a }
    case "installSkill", "removeSkill": if let a = (m["who"] as? String).flatMap(Assistant.init) { changeSkill(a, m["type"] as? String == "installSkill") }
    case "checkUpdate": Task { await updater?.check() }
    case "installUpdate": showUpdate()
    case "config":
      return ["ok": true, "version": Version.current, "autoUpdate": policy.settings.autoUpdate, "assistant": policy.settings.assistant.rawValue, "update": updateState, "skills": skills(), "askNewSites": policy.settings.askNewSites, "rules": policy.settings.siteRules.mapValues(\.rawValue), "scriptSites": policy.settings.scriptSites.sorted(), "uploadSites": policy.settings.uploadSites.sorted(),
              "log": readLog().suffix(200).reversed().map { ["time": $0.time.timeIntervalSince1970 * 1000, "site": $0.site, "action": $0.action, "outcome": $0.outcome] as [String: Any] }]
    case "state": break
    default: return [:]
    }
    // Read again: the message may just have chosen this profile.
    let isClaudeNow = policy.settings.profile == profile
    var state: [String: Any] = ["ok": true, "stopped": policy.stopped, "isClaudeProfile": isClaudeNow]
    if let tab, isClaudeNow { state["tab"] = tabs[tab].map { $0.shared ? "shared" : "claude" } ?? "private" }
    if let s = m["url"] as? String, let site = URL(string: s).flatMap(PolicyEngine.site) { state["site"] = site; state["rule"] = policy.rule(for: site)?.rawValue ?? "default" }
    return state
  }

  private var updateState: [String: Any] {
    switch updater?.state {
    case nil: ["kind": "none"]
    case .idle: ["kind": "idle"]
    case .checking: ["kind": "checking"]
    case .current: ["kind": "current"]
    case .available(let v): ["kind": "available", "version": v]
    case .installing: ["kind": "installing"]
    case .failed(let why): ["kind": "failed", "why": why]
    }
  }

  func stop() {
    policy.stopped = true
    question?.cancel()
    for id in Array(waiting.keys) { finish(id, .failure(Failure("The user stopped Claude."))) }
    record("", "stop", "by user")
  }
}
