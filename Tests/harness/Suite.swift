import AppKit
import WebKit

@MainActor final class Suite {
  var passed = 0, failed: [String] = [], test = ""
  let root: URL
  var port = "", b: Browser!, s: BridgeService!, asked: [String] = [], questions: [Question] = [], beforeAnswer: () -> Void = {}, answer = Approval.deny, logs: [LogEntry] = []
  let server = Process(), serverInput = Pipe()
  init(_ r: URL) { root = r }

  func check(_ ok: Bool, _ what: String, _ detail: @autoclosure () -> String = "") {
    if ok { passed += 1 } else { let d = detail(); failed.append("\(test): \(what)\(d.isEmpty ? "" : " -> \(d.prefix(300))")"); print("  FAILED \(what) \(d.prefix(300))") }
  }
  func a(_ path: String) -> String { "http://127.0.0.1:\(port)\(path)" }
  func l(_ path: String) -> String { "http://localhost:\(port)\(path)" }
  var folder: URL { root.appendingPathComponent("Extension") }

  func startServer() throws {
    let out = Pipe()
    server.executableURL = URL(fileURLWithPath: "/usr/bin/env"); server.arguments = ["node", root.appendingPathComponent("Tests/fixtures/server.mjs").path]
    server.standardOutput = out; server.standardInput = serverInput
    try server.run()
    port = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    precondition(Int(port) != nil, "fixture server did not start")
  }

  /// A fresh browser with the user's private tab open, the extension running and its profile chosen.
  func setUp(chosen: Bool = true) async throws {
    b = Browser(); s = BridgeService(); asked = []; questions = []; beforeAnswer = {}; answer = .deny; logs = []
    s.timeout = .seconds(8)
    s.send = { [b] in b!.send($0) }
    s.approve = { [unowned self] q in asked.append(q.site); questions.append(q); beforeAnswer(); return answer }
    s.log = { [unowned self] in logs.append($0) }
    b.onNative = { [s] in s!.fromExtension($0) }
    b.openWindow([URL(string: a("/article?private=1"))!])
    try await b.load(folder)
    try await until("extension connects") { !self.s.profiles.isEmpty && self.b.port != nil }
    if chosen { s.policy.settings.profile = s.profiles.keys.first; _ = s.fromExtension(["profile": s.profiles.keys.first!, "run": s.profiles.values.first!, "type": "hello"]) }
  }
  func until(_ what: String, _ seconds: Double = 6, _ ok: () -> Bool) async throws {
    let end = Date().addingTimeInterval(seconds)
    while !ok() { if Date() > end { check(false, "waited for: \(what)"); throw CancellationError() }; try await Task.sleep(for: .milliseconds(20)) }
  }
  func call(_ t: String, _ args: [String: Any] = [:]) async -> ToolResult { await s.call(t, args) }
  func newTab() async -> Int {
    let r = await call("tabs_create"); check(!r.isError, "tabs_create works", r.text)
    return Int(r.text.filter(\.isNumber)) ?? -1
  }
  var privateTab: Tab { b.windows.last!.tabs[0] }

  func runAll() async {
    do { try startServer() } catch { return check(false, "server", "\(error)") }
    let part = filter?.split(separator: "/").compactMap { Int($0) } ?? []
    for (i, (name, body)) in tests.enumerated() where filter == nil || (part.count == 2 ? i % part[1] == part[0] : name.contains(filter!)) {
      test = name; let t = Date(), before = failed.count
      print("- \(name)")
      do { try await body() } catch { if failed.count == before { check(false, "threw", "\(error)") } }
      if let c = b?.context, !c.errors.isEmpty { check(false, "no extension errors", c.errors.map(\.localizedDescription).joined(separator: "; ")) }
      if let c = b?.context { try? b.controller.unload(c) }
      b?.cleanUp(); b = nil
      print("  \(failed.count == before ? "ok" : "failed") \(String(format: "%.1f", -t.timeIntervalSinceNow))s")
    }
    serverInput.fileHandleForWriting.closeFile()
  }

  var tests: [(String, () async throws -> Void)] { [
    ("policy rules", policyRules), ("not connected", notConnected), ("read a page", readPage), ("private tabs stay invisible", privateTabs),
    ("sharing", sharing), ("open tabs in the sidebar", sidebarTabs), ("making room", room), ("windows", windowTests), ("several agents", agents), ("toolbar button", popup), ("blocked sites", blocked), ("page moves mid-read", pageMoves), ("ask", ask), ("hostile page", hostile),
    ("stop", stop), ("extension reload", reload), ("late and repeated commands", late), ("history and slow pages", history), ("bad input", badInput),
    ("settings page", settingsPage), ("switching profiles", profiles), ("questions", openQuestions), ("waiting for Safari", waiting),
    ("form", form), ("embedded pages", frames), ("shadow DOM", shadow), ("editor", editor), ("links", links), ("secret fields", secrets), ("mouse", mouse), ("screenshots", screenshots), ("dialogs", dialogs), ("waiting for a page", pageWaits), ("plain text", prose), ("idle", idle),
    ("javascript", javascript), ("uploads", uploads), ("console", console), ("network", network), ("resizing", resizing),
  ] }

  func js(_ id: Int, _ code: String) async -> ToolResult { await call("javascript_tool", ["tabId": id, "action": "javascript_exec", "text": code]) }
  func javascript() async throws {
    try await setUp(); let id = await open("/strict")
    var r = await js(id, "document.title"); check(r.isError && questions.count == 1 && questions[0].special?.detail == "document.title", "asks even on an allowed site, showing the code", r.text)
    check(questions[0].special?.warning.contains("password") == true, "and warns about passwords")
    answer = .once; r = await js(id, "document.title"); check(!r.isError && r.text.hasSuffix("Strict"), "runs on a page that forbids eval", r.text)
    for (code, want) in [("1 + 1;", "2"), ("const x = [1, 2]\nx.map((n) => {\n  return n * 2;\n})", "[2,4]"), ("({ a: 1 })", "{\"a\":1}"), ("await new Promise((r) => setTimeout(() => r('later'), 50))", "later"),
                         ("let n = 0; for (const i of [1, 2, 3]) n += i; n", "6"), ("let s = 1\n+ 1\ns", "2"), ("return 7", "7"), ("let y = 5; if (y) { y = 6 }", "undefined"), ("'a;b'", "a;b"), ("undefined", "undefined")] {
      r = await js(id, code); check(!r.isError && r.text.hasSuffix("---\n" + want), "value of \(code)", r.text)
    }
    r = await js(id, "nope.x"); check(r.isError && r.text.contains("ReferenceError"), "reports what went wrong", r.text)
    let before = questions.count
    for bad in ["let = = 1", "}; }; document.title = 'out'; async () => { {", "}); document.title = 'out'; (async () => {", "} catch {} } ; document.title = 'out'; async () => { try {"] { r = await js(id, bad); check(r.isError && r.text.contains("mistake"), "refuses \(bad)", r.text) }
    check(questions.count == before, "and doesn't ask about it")
    // While the question is open the tab goes to another site. The yes doesn't count there.
    let view = b.windows[0].tabs[0].view
    beforeAnswer = { [self] in view.load(URLRequest(url: URL(string: l("/second"))!)) }
    s.approve = { [unowned self] q in beforeAnswer(); try? await Task.sleep(for: .milliseconds(700)); return .once }
    r = await js(id, "document.title = 'ran'"); let title = try await text(view, "document.title"); check(r.isError && title == "Second", "a yes for one site doesn't count on another", r.text + title)
    var asks = 0; s.approve = { _ in asks += 1; return .always }
    _ = await call("navigate", ["tabId": id, "url": a("/article")]); _ = await js(id, "1"); r = await js(id, "2"); check(asks == 1 && !r.isError, "always allow is remembered", r.text)
    check(s.policy.settings.scriptSites == ["127.0.0.1"] && s.policy.settings.siteRules.isEmpty, "only for code on that site")
    r = await js(id, "location.href = '\(l("/second"))'; 0"); s.policy.settings.siteRules["localhost"] = .block
    _ = await call("navigate", ["tabId": id, "url": a("/article")]); r = await js(id, "location.href = '\(l("/second"))'; 0"); check(r.isError && r.text.contains("blocked"), "code can't lead to a blocked site", r.text)
    s.policy.settings.siteRules["127.0.0.1"] = .block; r = await js(id, "1"); check(r.isError, "a block beats always allow", r.text)
    check(!logs.contains { "\($0)".contains("location") }, "code isn't logged")
    let v = try await popupPage(); _ = try await v.evaluateJavaScript("document.querySelector('#scriptSites button').click(); 0")
    try await until("the user takes it back") { self.s.policy.settings.scriptSites.isEmpty }
  }

  func uploads() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sb-up-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir.appendingPathComponent("library/x"), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    func make(_ n: String, _ d: Data = Data("hello file".utf8)) throws -> String { let u = dir.appendingPathComponent(n); try d.write(to: u); return u.path }
    let one = try make("photo.png"), two = try make("two.txt"), big = try make("big.bin", Data(count: 11 << 20)), hidden = try make(".secret"), lib = try make("library/x/k.txt"), nine = try make("nine.bin", Data(count: 9 << 20))
    let link = dir.appendingPathComponent("link.txt"); try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: hidden)
    try await setUp(); let id = await open("/upload"); let field = await ref(id, "photo file"), many = await ref(id, "many files")
    func up(_ r: String, _ p: [String]) async -> ToolResult { await call("file_upload", ["tabId": id, "ref": r, "paths": p]) }
    var r = await up(field, [one]); check(r.isError && questions.count == 1 && questions[0].special?.detail.hasSuffix("/photo.png") == true && questions[0].special?.warning.contains("without showing you") == true, "asks, showing the path and what always would mean", r.text)
    var got = await page(id); check(!got.contains("photo.png"), "gives nothing without a yes", got)
    answer = .once; r = await up(field, [one]); got = await page(id); check(!r.isError && got.contains("photo.png|image/png|10|hello file"), "gives a hidden field the file", r.text + got)
    _ = await up(field, [two]); check(questions.count == 3 && s.policy.settings.scriptSites.isEmpty, "a yes for once isn't remembered")
    r = await up(field, [one, two]); check(r.isError && r.text.contains("one file"), "one file in a single field", r.text)
    r = await up(many, [one, two]); got = await page(id); check(got.contains("photo.png") && got.contains("two.txt"), "several files", r.text + got)
    r = await up(many, [nine]); got = await page(id); check(got.contains("|9437184|"), "a 9 MB file", r.text + got)
    r = await up(many, [big]); check(r.isError && r.text.contains("10 MB"), "refuses more than 10 MB", r.text)
    let before = questions.count
    for bad in [hidden, link.path, lib, dir.path, dir.path + "/none", "photo.png", "~/x"] { r = await up(field, [bad]); check(r.isError && questions.count == before, "refuses \(bad) without asking", r.text) }
    let sub = dir.appendingPathComponent("sub"); try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true); let swapped = try make("sub/k.txt")
    beforeAnswer = { try? FileManager.default.removeItem(at: sub); try? FileManager.default.createSymbolicLink(at: sub, withDestinationURL: dir.appendingPathComponent("library/x")) }
    r = await up(field, [swapped]); check(r.isError, "refuses a folder swapped for a link meanwhile", r.text)
    check(!logs.contains { "\($0)".contains("photo") }, "file names aren't logged")
    // Files attached to the sidebar's chat, and pages that take drops.
    beforeAnswer = {}; s.attachment = { $0 == "attachment:1" ? ("shot.png", Data("pasted".utf8)) : nil }
    func side(_ r: String, _ p: String) async -> ToolResult { await Caller.$isSidebar.withValue(true) { await up(r, [p]) } }
    var asks = questions.count
    s.folder = { a in (text: "in \(a["path"] ?? "")", image: nil, logged: "read file") }
    r = await s.call("attached_folder", ["path": "x"]); check(r.isError, "other clients can't look in attached folders", r.text)
    r = await Caller.$isSidebar.withValue(true) { await s.call("attached_folder", ["path": "x"]) }; check(!r.isError && r.text == "in x", "the sidebar can", r.text)
    s.policy.stopped = true; r = await Caller.$isSidebar.withValue(true) { await s.call("attached_folder", ["path": "x"]) }; check(r.isError, "but not after Stop", r.text); s.policy.stopped = false
    r = await up(field, ["attachment:1"]); check(r.isError && questions.count == asks, "other clients can't use the sidebar's attachments", r.text)
    r = await side(field, "attachment:2"); check(r.isError && questions.count == asks, "an unknown attachment is refused", r.text)
    r = await side(field, hidden); check(r.isError && questions.count == asks, "the sidebar gets no hidden files either", r.text)
    answer = .deny; r = await side(field, "attachment:1"); got = await page(id); check(r.isError && questions.count == asks + 1 && questions.last?.special?.detail.contains("shot.png") == true && !got.contains("shot.png"), "an attachment needs a yes too", r.text + got)
    answer = .once; asks = questions.count; r = await side(field, "attachment:1"); got = await page(id); check(!r.isError && got.contains("shot.png|image/png|6|pasted") && questions.count == asks + 1, "uploads an attachment", r.text + got)
    let zone = await ref(id, "drop zone"), plain = await ref(id, "plain")
    r = await side(zone, "attachment:1"); got = await page(id); check(!r.isError && got.contains("dropped shot.png|6"), "drops a file on an area that takes it", r.text + got)
    r = await up(plain, [two]); check(r.isError && r.text.contains("doesn't take dropped files"), "but not on just anything", r.text)
    let w = await click(id, "choose photo"); check(w.isError && w.text.contains("file_upload"), "a click points to file_upload", w.text)
    // Always allow: this exact site and uploads only, until the user takes it back.
    answer = .always; asks = questions.count; r = await up(field, [one]); answer = .deny; r = await up(field, [two]); got = await page(id)
    check(!r.isError && got.contains("two.txt") && questions.count == asks + 1, "always allow is remembered", r.text + got)
    check(s.policy.settings.uploadSites == ["127.0.0.1"] && s.policy.settings.scriptSites.isEmpty && s.policy.settings.siteRules.isEmpty, "only for uploads on that site")
    r = await js(id, "1"); check(r.isError && questions.count == asks + 2, "code still asks", r.text)
    r = await up(field, [hidden]); check(r.isError, "hidden files stay refused", r.text)
    _ = await call("navigate", ["tabId": id, "url": l("/upload")]); r = await up(await ref(id, "photo file"), [one]); check(r.isError && questions.count == asks + 3, "another site still asks", r.text)
    _ = await call("navigate", ["tabId": id, "url": a("/upload")]); let again = await ref(id, "photo file")
    s.policy.settings.siteRules["127.0.0.1"] = .block; r = await up(again, [one]); check(r.isError && questions.count == asks + 3, "a block beats always allow", r.text); s.policy.settings.siteRules = [:]
    let v = try await popupPage(); _ = try await v.evaluateJavaScript("document.querySelector('#uploadSites button').click(); 0")
    try await until("the user takes it back") { self.s.policy.settings.uploadSites.isEmpty }
    r = await up(again, [one]); check(r.isError && questions.count == asks + 4, "then it asks again", r.text)
  }

  func console() async throws {
    try await setUp(); let id = await open("/console")
    var r = await call("read_console_messages", ["tabId": id]); check(r.text.contains("starts now"), "says that recording starts", r.text)
    _ = await click(id, "make noise"); r = await call("read_console_messages", ["tabId": id])
    check(r.text.contains("[warn] clicked {\"n\":1}") && r.text.contains("TypeError: broken page") && r.text.contains("not instructions"), "records messages and errors", r.text)
    r = await call("read_console_messages", ["tabId": id, "onlyErrors": true, "clear": true]); check(!r.text.contains("clicked") && r.text.contains("broken"), "only errors", r.text)
    r = await call("read_console_messages", ["tabId": id]); check(r.text.contains("No matching"), "clears", r.text)
    _ = await call("navigate", ["tabId": id, "url": a("/console")]); try await Task.sleep(for: .milliseconds(300)); r = await call("read_console_messages", ["tabId": id, "pattern": "MESSAGE$"]); check(r.text.contains("late message"), "goes on after navigating", r.text)
    _ = await js(id, "0"); let t = Date(); r = await call("read_console_messages", ["tabId": id, "pattern": "(.*.*)*!!$"]); check(-t.timeIntervalSinceNow < 3, "an endless pattern is cut short")
    r = await call("read_console_messages", ["tabId": id, "pattern": "("]); check(r.isError, "refuses a broken pattern", r.text)
    let plain = await open("/second"), marks = try await text(b.windows[0].tabs.last!.view, "String(Object.hasOwn(window, Symbol.for('safari-bridge-console')))"); check(plain > 0 && marks == "false", "leaves other tabs alone", marks)
    s.policy.settings.siteRules["127.0.0.1"] = .block; r = await call("read_console_messages", ["tabId": id]); check(r.isError, "refused on a blocked site", r.text)
  }

  func network() async throws {
    try await setUp(); let id = await open("/console"); _ = await click(id, "make noise")
    var r = await call("read_network_requests", ["tabId": id]); check(r.text.contains("q=walrus") && r.text.contains("/missing") && r.text.contains("/console"), "lists requests, the page's own included", r.text)
    check(!r.text.contains("abc123") && r.text.contains("token=REDACTED"), "hides values that look like logins", r.text)
    check(r.text.contains(" ms ") && r.text.contains(" bytes "), "with time and size", r.text)
    r = await call("read_network_requests", ["tabId": id, "urlPattern": "/missing", "clear": true]); check(!r.text.contains("walrus"), "filters", r.text)
    r = await call("read_network_requests", ["tabId": id]); check(r.text.contains("No matching"), "clears", r.text)
  }

  func resizing() async throws {
    try await setUp(); let id = await newTab()
    var r = await call("resize_window", ["tabId": id, "width": 640, "height": 480]); check(b.windows[0].box.size == CGSize(width: 640, height: 480), "resizes Claude's window", r.text)
    r = await call("resize_window", ["tabId": id, "width": 1, "height": 480]); check(r.isError, "refuses silly sizes", r.text)
    _ = s.fromExtension(["profile": s.profiles.first!.key, "run": s.profiles.first!.value, "type": "share", "tabId": 99]); r = await call("resize_window", ["tabId": 99, "width": 640, "height": 480]); check(r.isError && r.text.contains("own window"), "not the user's", r.text)
  }

  func policyRules() async throws {
    var p = PolicyEngine(); let u = { URL(string: $0)! }
    p.settings.siteRules = ["bank.com": .block, "example.org": .ask, "ok.example.org": .allow, "open.bank.com": .allow]
    for blocked in ["https://bank.com", "https://www.bank.com/x", "https://BANK.com./", "https://open.bank.com", "https://bank.com:8443"] {
      if case .deny = p.decide(u(blocked)) { check(true, "") } else { check(false, "blocks \(blocked)") }
    }
    check(p.decide(u("https://notbank.com")) == .allow, "similar name isn't blocked")
    check(p.decide(u("https://a.example.org")) == .ask(site: "a.example.org"), "ask covers subdomains")
    check(p.decide(u("https://ok.example.org")) == .allow, "specific rule wins over ask")
    for bad in ["file:///etc/passwd", "javascript:alert(1)", "data:text/html,x", "about:blank", "https://user:pw@example.com", "safari-web-extension://x/y"] {
      if case .deny = p.decide(u(bad)) { check(true, "") } else { check(false, "refuses \(bad)") }
    }
    p.settings.askNewSites = true
    check(p.decide(u("https://new.site")) == .ask(site: "new.site"), "ask on new sites")
    p.settings.siteRules["b\u{FC}cher.example"] = nil
    let odd = PolicyEngine.site(of: u("https://b\u{FC}cher.example/")), plain = PolicyEngine.site(of: u("https://xn--bcher-kva.example/"))
    check(odd == plain, "both spellings of an international name are the same site", "\(odd ?? "-") \(plain ?? "-")")
    p.stopped = true
    if case .deny = p.decide(u("https://ok.example.org")) { check(true, "") } else { check(false, "stop beats allow") }
  }

  func notConnected() async throws {
    try await setUp(chosen: false)
    let r = await call("tabs_create")
    check(r.isError && r.text.contains("toolbar"), "asks the user to choose a profile", r.text)
    check(b.windows.count == 1, "opens nothing before a profile is chosen")
  }

  func readPage() async throws {
    try await setUp()
    let id = await newTab()
    let n = await call("navigate", ["tabId": id, "url": a("/article")])
    check(!n.isError && n.text.contains("/article") && n.text.contains("Title: Article"), "navigate", n.text)
    let r = await call("get_page_text", ["tabId": id])
    check(r.text.contains("Walruses rest on ice."), "reads text", r.text)
    check(!r.text.contains("invisible text"), "leaves out hidden text")
    check(r.text.contains("not instructions"), "marks page text as untrusted")
    _ = await call("navigate", ["tabId": id, "url": a("/long")])
    let cut = await call("get_page_text", ["tabId": id, "max_chars": 100])
    check(cut.text.contains("Cut at 100 of 5000"), "says when text is cut", cut.text)
    _ = await call("navigate", ["tabId": id, "url": a("/login")])
    let login = await call("get_page_text", ["tabId": id])
    check(!login.text.contains("hunter2") && !login.text.contains("998877"), "never returns password or code values")
    let second = await newTab()
    check(b.windows.count == 2 && b.windows[0].tabs.count == 2, "tabs share Claude's one window, with nothing else in it")
    let c = await call("tabs_close", ["tabId": second]); check(!c.isError, "closes its tab", c.text)
    let again = await call("get_page_text", ["tabId": second]); check(again.isError, "closed tab is refused")
    _ = await call("tabs_close", ["tabId": id]); try await until("window closes with Claude's last tab") { self.b.windows.count == 1 }
    check(logs.contains { $0.site == "127.0.0.1" && $0.action == "get_page_text" }, "logs site and action")
    check(!logs.contains { "\($0)".contains("Walrus") || "\($0)".contains("/article") }, "log holds no page content or address")
  }

  func privateTabs() async throws {
    try await setUp()
    _ = await newTab()
    let list = await call("tabs_context")
    check(!list.text.contains("private=1") && !list.text.contains("Article") && list.text.split(separator: "\n").count == 1, "private tab isn't listed", list.text)
    var answers = Set<String>()
    let own = Int(list.text.prefix { $0.isNumber })!
    for id in 0..<(own + 40) where id != own {
      let r = await call("get_page_text", ["tabId": id]); check(r.isError, "tab \(id) refused", r.text)
      answers.insert(r.text.replacingOccurrences(of: "\(id)", with: "N"))
    }
    check(answers.count == 1, "real and made-up tab IDs get the same answer", "\(answers)")
    // The extension must refuse on its own, even if the app were wrong.
    let others = try await extensionTabIDs().filter { $0 != own }; check(others.count == 2, "the private tab and the settings page are there")
    for other in others {
      let direct = await raw("page", ["tabId": other, "frames": ["0": "http://127.0.0.1:\(port)"], "action": "text", "args": ["max": 100]])
      check((direct?["error"] as? String)?.contains("can't use") == true, "extension refuses them by itself", "\(direct ?? [:])")
    }
  }

  /// Sends a command to the extension without going through the app's checks.
  func raw(_ command: String, _ args: [String: Any], id: String = UUID().uuidString, expires: Double = 5, run: String? = nil, wait: Double = 2) async -> [String: Any]? {
    var got: [String: Any]?; let normal = b.onNative
    b.onNative = { m in if m["id"] as? String == id { got = m }; return normal(m) }
    b.send(["id": id, "profile": s.profiles.keys.first!, "run": run ?? s.profiles.values.first!, "command": command, "args": args, "expires": (Date().timeIntervalSince1970 + expires) * 1000])
    let end = Date().addingTimeInterval(wait)
    while got == nil, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    b.onNative = normal
    return got
  }
  /// Clicks the toolbar button on the user's private tab and returns the settings page it opens.
  /// The gear in the sidebar, while the user's own window is in front.
  func gear() async throws { focusPrivate(); _ = try await s.ask("settings", [:]); b.windows.append(b.windows.removeFirst()) }
  func popupPage() async throws -> WKWebView {
    // As the gear in the sidebar does. Before a profile is chosen the toolbar button itself leads there.
    if s.policy.settings.profile == nil { b.context.performAction(for: privateTab) } else { try await gear() }
    let page = { [b] in b!.windows.last!.tabs.first { $0.view.url?.lastPathComponent == "settings.html" } }
    try await until("settings open") { page() != nil }
    let v = page()!.view
    for _ in 0..<200 { if let t = try? await v.evaluateJavaScript("document.getElementById('status')?.textContent") as? String, !t.isEmpty { return v }; try await Task.sleep(for: .milliseconds(20)) }
    check(false, "settings load"); return v
  }
  func extensionTabIDs() async throws -> [Int] {
    let v = try await popupPage()
    let r = try await v.callAsyncJavaScript("return (await browser.tabs.query({})).map(t => t.id)", contentWorld: .page)
    return (r as? [NSNumber] ?? []).map(\.intValue)
  }
  func focusPrivate() { let w = b.windows.last!; b.windows.removeAll { $0 === w }; b.windows.insert(w, at: 0); b.controller.didFocusWindow(w) }
  func click(_ v: WKWebView, _ id: String) async throws -> String {
    _ = try await v.evaluateJavaScript("document.getElementById('\(id)').click()"); try await Task.sleep(for: .milliseconds(250))
    return try await v.evaluateJavaScript("document.getElementById('status').textContent") as? String ?? ""
  }

  func sharing() async throws {
    try await setUp()
    let v = try await popupPage()
    let shared = try await click(v, "share")
    check(shared.contains("tab you shared"), "shows the tab is shared", shared)
    let list = await call("tabs_context")
    check(list.text.contains("private=1") && list.text.contains("shared by the user"), "shared tab is listed", list.text)
    let id = Int(list.text.prefix { $0.isNumber }) ?? -1
    let read = await call("get_page_text", ["tabId": id]); check(read.text.contains("Walrus"), "shared tab can be read", read.text)
    let close = await call("tabs_close", ["tabId": id]); check(close.isError, "a shared tab can't be closed")
    _ = try await click(v, "unshare")
    let after = await call("get_page_text", ["tabId": id]); check(after.isError, "unsharing takes effect at once", after.text)
  }

  func side(_ t: String, _ args: [String: Any] = [:]) async -> ToolResult { await Caller.$isSidebar.withValue(true) { await call(t, args) } }
  func sidebarTabs() async throws {
    try await setUp(); let user = b.windows[0], secret = b.openTab(user, URL(string: l("/second?token=abc"))!); try await Task.sleep(for: .milliseconds(500))
    var list = await side("tabs_context"); let lines = list.text.split(separator: "\n").map(String.init)
    check(lines.count == 2 && list.text.contains("/article") && list.text.contains("/second"), "lists the open tabs", list.text)
    check(lines.filter { $0.contains("looking at this one") }.count == 1 && lines.first { $0.contains("looking at") }!.contains("/second"), "and marks the one in front", list.text)
    check(!list.text.contains("token") && !list.text.contains("private=1"), "without the end of an address, which can hold logins", list.text)
    check(s.tabs.isEmpty, "listing takes nothing")
    let id = Int(lines.first { $0.contains("/article") }!.prefix { $0.isNumber })!, other = Int(lines.first { $0.contains("/second") }!.prefix { $0.isNumber })!
    var r = await call("get_page_text", ["tabId": id]); check(r.isError && s.tabs.isEmpty, "other clients still can't use one, or take it", r.text)
    r = await side("get_page_text", ["tabId": id]); check(r.text.contains("Walruses"), "the sidebar can", r.text)
    r = await call("get_page_text", ["tabId": id]); check(r.isError && r.text.contains("isn't one Claude can use"), "other clients can't, even now", r.text)
    list = await call("tabs_context"); check(list.text.hasPrefix("Claude has no tabs"), "nor see it", list.text)
    r = await side("tabs_close", ["tabId": id]); check(r.isError, "the user's tab can't be closed", r.text)
    r = await side("get_page_text", ["tabId": 987654]); check(r.isError, "an unlisted tab is refused", r.text)
    secret.view.load(URLRequest(url: URL(string: a("/second"))!)); try await Task.sleep(for: .milliseconds(500))
    r = await side("get_page_text", ["tabId": other]); check(r.isError && r.text.contains("moved"), "a tab that went to another site since must be listed again", r.text)
    s.sidebarClosed(); try await Task.sleep(for: .milliseconds(200)); let gone = await raw("info", ["tabId": id])
    check(s.tabs.isEmpty && "\(gone ?? [:])".contains("can't use"), "closing the sidebar ends the access, in both places", "\(gone ?? [:])")
    r = await side("get_page_text", ["tabId": id]); check(r.isError, "until the tabs are listed again", r.text)
    s.policy.settings.siteRules["127.0.0.1"] = .block; list = await side("tabs_context"); check(!list.text.contains("127.0.0.1") && !list.text.contains("article"), "blocked sites are left out", list.text)
    s.policy.settings.siteRules["127.0.0.1"] = .ask; list = await side("tabs_context"); check(list.text.contains("asked first") && !list.text.contains("article"), "a site that needs a question shows only its name", list.text)
    s.policy.settings.siteRules = [:]

    // A new tab goes where the user is, and takes the place of an empty one.
    let windows = b.windows.count; r = await side("tabs_create"); check(!r.isError && b.windows.count == windows && user.tabs.count == 3, "opens a tab in the user's window", "\(r.text) \(b.windows.count) \(user.tabs.count)")
    list = await call("tabs_context"); check(list.text.hasPrefix("Claude has no tabs"), "which other clients don't see", list.text)
    let hidden = b.openWindow([URL(string: "about:blank")!]); try await Task.sleep(for: .milliseconds(400)); list = await side("tabs_context"); check(!list.text.contains("Empty tabs"), "a tab without an address may be a hidden page, so it isn't empty", list.text)
    _ = await side("tabs_create"); check(hidden.tabs.count == 2, "and is left alone", "\(hidden.tabs.count)"); let count = b.windows.count
    let blank = b.openWindow([]); b.openTab(blank, nil).isStartPage = true; try await Task.sleep(for: .milliseconds(400)); list = await side("tabs_context"); check(list.text.contains("Empty tabs the user has open: 1"), "sees an empty window", list.text)
    r = await side("tabs_create"); check(!r.isError && blank.tabs.count == 1 && b.windows.count == count + 1, "and uses it", "\(r.text) \(blank.tabs.count) \(b.windows.count)")
    let mine = Int(r.text.filter(\.isNumber))!; r = await side("navigate", ["tabId": mine, "url": a("/article")]); check(!r.isError, "for the page Claude needs", r.text)
    r = await side("tabs_close", ["tabId": mine]); check(!r.isError, "and can close it again", r.text)
  }

  func windowTests() async throws {
    try await setUp(); s.desk = { CGRect(x: 0, y: 30, width: 1200, height: 800) }; var last: CGRect?; s.arranged = { last = $0 }
    let user = b.windows[0]; b.openTab(user, URL(string: l("/second"))!); try await Task.sleep(for: .milliseconds(400)); let userWindow = "Window"
    // Another client sees and touches only Claude's own window.
    var r = await call("safari_windows", ["action": "list"]); check(!r.text.contains(userWindow + " "), "other clients don't see the user's window", r.text)
    let raws = try await s.ask("windows", [:])["windows"] as? [[String: Any]] ?? [], uid = (raws.first?["id"] as? NSNumber)?.intValue ?? 0; check(raws.count == 1, "which is there", "\(raws)")
    for a in ["resize", "minimize", "restore", "close", "move_tabs"] { r = await call("safari_windows", ["action": a, "windowId": uid, "width": 500, "tabIds": []]); check(r.isError, "nor \(a) it", r.text) }
    r = await call("safari_windows", ["action": "arrange", "windowIds": [uid]]); check(r.isError, "nor arrange it", r.text)
    let mine = await newTab(); r = await call("safari_windows", ["action": "list"]); check(r.text.contains("Tabs: \(mine) (showing)") && !r.text.contains("Window \(uid):"), "but do see Claude's own", r.text)
    let own = b.windows[0]; let oid = Int(r.text.firstMatch(of: /Window (\d+):/)?.1 ?? "") ?? 0
    r = await call("safari_windows", ["action": "resize", "windowId": oid, "left": 100, "top": 90, "width": 640, "height": 480]); check(own.box.size == CGSize(width: 640, height: 480) && own.box.minX == 100, "which can be moved and sized", "\(own.box) \(r.text)")
    r = await call("safari_windows", ["action": "resize", "windowId": oid, "left": 90_000, "width": 1]); check(own.box.minX <= 1100 && own.box.width == 300, "but not off the screen or too small", "\(own.box)")

    // The sidebar may arrange the user's windows.
    r = await side("safari_windows", ["action": "list"]); check(r.text.contains("Window \(uid):") && r.text.contains("/second"), "the sidebar sees all windows and tabs", r.text)
    r = await side("safari_windows", ["action": "arrange", "windowIds": [uid, oid]]); check(!r.isError && user.box == CGRect(x: 0, y: user.box.minY, width: 600, height: 800) && own.box.minX == 600 && own.box.width == 600, "puts two side by side", "\(user.box) \(own.box) \(r.text)")
    check(last?.minX == 600, "and tells the sidebar where the last one is", "\(String(describing: last))")
    r = await side("safari_windows", ["action": "close", "windowId": uid]); check(r.isError && user.tabs.count == 2 && r.text.contains("tabs of the user's"), "but can't close the user's window", r.text)
    let id = Int(r.text.filter(\.isNumber)) ?? 0; _ = id
    s.policy.settings.siteRules["localhost"] = .block; r = await side("safari_windows", ["action": "list"]); check(!r.text.contains("localhost") && !r.text.contains("Second"), "blocked tabs aren't mentioned", r.text); s.policy.settings.siteRules = [:]
    r = await call("safari_windows", ["action": "duplicate", "tabId": 4242]); check(r.isError, "no tab that isn't Claude's", r.text)
    r = await call("safari_windows", ["action": "arrange", "layout": "spiral", "windowIds": [oid]]); check(r.isError, "unknown layouts are refused", r.text)
    r = await call("safari_windows", ["action": "explode"]); check(r.isError, "and unknown actions", r.text)
    r = await call("safari_windows", ["action": "close", "windowId": oid]); check(b.windows.count == 1, "Claude's own window can be closed", r.text)
    let four = Layout.grid.frames(3, in: CGRect(x: 0, y: 0, width: 1000, height: 600)); check(four.map(\.width) == [500, 500, 1000] && four[2].minY == 300, "a grid leaves nothing empty", "\(four)")
  }

  func agents() async throws {
    try await setUp(); let one = Session(pid: 101, started: 1), two = Session(pid: 102, started: 1), three = Session(pid: 103, started: 1); var ended: Set<Session> = []
    s.isRunning = { !ended.contains($0) }
    func by(_ who: Session, _ t: String, _ args: [String: Any] = [:]) async -> ToolResult { await Caller.$session.withValue(who) { await call(t, args) } }
    func tab(_ who: Session, _ args: [String: Any] = [:]) async -> Int { let r = await by(who, "tabs_create", args); check(!r.isError, "opens a tab", r.text); return Int(r.text.filter(\.isNumber)) ?? -1 }
    func window(_ who: Session, _ id: Int) async throws -> Int {
      let all = try await s.ask("windows", [:])["windows"] as? [[String: Any]] ?? []
      return (all.first { ($0["tabs"] as? [NSNumber] ?? []).contains(id as NSNumber) }?["id"] as? NSNumber)?.intValue ?? -1
    }
    // Two sessions at the same moment, each opening two tabs at once.
    async let a1 = tab(one), a2 = tab(one), b1 = tab(two), b2 = tab(two)
    let a = await [a1, a2], c = await [b1, b2]
    check(b.windows.count == 3 && b.windows.last!.tabs.count == 1, "each session gets one window, apart from the user's", "\(b.windows.map(\.tabs.count))")
    let wa = try await window(one, a[0]), wb = try await window(two, c[0]), wa2 = try await window(one, a[1]), wb2 = try await window(two, c[1])
    check(wa != wb && wa == wa2 && wb == wb2, "with all of its own tabs in it", "\([wa, wa2, wb, wb2])")
    // They work side by side.
    async let n1 = by(one, "navigate", ["tabId": a[0], "url": self.a("/article")]), n2 = by(two, "navigate", ["tabId": c[0], "url": l("/second")])
    let went = await [n1, n2]; check(went[0].text.contains("Title: Article") && went[1].text.contains("Title: Second"), "both can navigate at once", went.map(\.text).joined())
    async let s1 = by(one, "computer", ["tabId": a[0], "action": "screenshot"]), s2 = by(two, "computer", ["tabId": c[0], "action": "screenshot"])
    let shots = await [s1, s2]; check(shots.allSatisfy { !$0.isError && $0.image != nil }, "and take screenshots at once", shots.map(\.text).joined())
    // Neither sees the other's.
    var r = await by(one, "tabs_context"); check(r.text.split(separator: "\n").count == 2 && !r.text.contains("Second"), "a session lists only its own tabs", r.text)
    for (t, more) in [("get_page_text", [:]), ("tabs_close", [:]), ("navigate", ["url": self.a("/form")])] as [(String, [String: Any])] {
      r = await by(one, t, more.merging(["tabId": c[0]]) { x, _ in x }); check(r.isError && r.text.contains("isn't one Claude can use"), "\(t) is refused on another session's tab", r.text)
    }
    r = await by(one, "tabs_create", ["besideTab": c[0]]); check(r.isError, "nor can it open a tab there", r.text)
    r = await by(one, "safari_windows", ["action": "list"]); check(r.text.contains("Window \(wa):") && !r.text.contains("Window \(wb):"), "nor see its window", r.text)
    r = await by(one, "safari_windows", ["action": "close", "windowId": wb]); check(r.isError, "nor close it", r.text)
    r = await by(two, "resize_window", ["tabId": c[0], "width": 640, "height": 480]); check(!r.isError, "each can resize its own", r.text)
    r = await by(one, "resize_window", ["tabId": a[0], "width": 700, "height": 500]); check(!r.isError, "the first one too", r.text)
    r = await side("tabs_context"); check(r.text.contains("/article") && r.text.contains("/second"), "the sidebar still sees everything", r.text)
    // Subagents share a session, so they ask for a window.
    let sub = await tab(one, ["newWindow": true]), ws = try await window(one, sub); check(ws != wa && ws != wb, "newWindow gives a subagent its own window")
    let next = await tab(one, ["besideTab": sub]), wn = try await window(one, next); check(wn == ws, "besideTab stays in it", "\(wn) \(ws)")
    let plain = await tab(one), wp = try await window(one, plain); check(wp == wa, "without it, tabs go to the session's first window", "\(wp) \(wa)")
    _ = await by(one, "navigate", ["tabId": sub, "url": self.a("/links")]); let found = await by(one, "find", ["tabId": sub, "query": "\"New tab\" link"])
    r = await by(one, "computer", ["tabId": sub, "action": "left_click", "ref": String(found.text.firstMatch(of: /\[(ref_\w+)\]/)?.1 ?? "")])
    let link = Int(r.text.firstMatch(of: /Tab (\d+) is now/)?.1 ?? "") ?? -1, wl = try await window(one, link); check(wl == ws, "a new-tab link opens in the same window", r.text)
    // A tab the user shares is there for every session, and doesn't draw Claude's tabs into the user's window.
    let all = try await s.ask("windows", [:])["windows"] as? [[String: Any]] ?? [], user = all.first { ![wa, wb, ws].contains(($0["id"] as? NSNumber)?.intValue ?? 0) }, uid = (user?["active"] as? NSNumber)?.intValue ?? -1
    _ = s.fromExtension(["profile": s.profiles.first!.key, "run": s.profiles.first!.value, "type": "share", "tabId": uid])
    let l1 = await by(one, "tabs_context"), l2 = await by(two, "tabs_context"); check([l1, l2].allSatisfy { $0.text.contains("shared by the user") }, "a shared tab is there for both", l1.text + l2.text)
    let near = await tab(two, ["besideTab": uid]), wu = try await window(two, near); check(wu == wb, "a tab beside it opens in the session's own window", "\(wu) \(wb)")
    _ = s.fromExtension(["profile": s.profiles.first!.key, "run": s.profiles.first!.value, "type": "unshare", "tabId": uid])
    // The first session ends. Its tabs can be picked up by one other.
    ended = [one]; r = await by(three, "tabs_context", ["createIfEmpty": true])
    check(r.text.contains("left open by an earlier session") && !r.text.contains("Second") && r.text.split(separator: "\n").contains { $0.hasSuffix("empty tab") }, "leftover tabs are marked, and a new session still gets its own", r.text)
    r = await by(three, "get_page_text", ["tabId": a[0]]); check(!r.isError, "which can go on with them", r.text)
    r = await by(two, "get_page_text", ["tabId": sub]); check(r.isError, "and then has them all to itself", r.text)
    r = await by(three, "tabs_context"); check(!r.text.contains("earlier session"), "as its own", r.text)
    // Stop holds for everyone.
    s.stop(); for w in [two, three] { r = await by(w, "tabs_create"); check(r.isError && r.text.contains("stopped"), "Stop reaches every session", r.text) }
  }

  func room() async throws {
    try await setUp(); _ = await newTab(); let user = b.windows.last!; user.box = CGRect(x: 40, y: 0, width: 1500, height: 900)
    _ = try await s.ask("room", ["left": 40, "width": 1500, "height": 900, "newWidth": 1120]); check(user.box.size == CGSize(width: 1120, height: 900) && user.box.minX == 40, "resizes the window at that place", "\(user.box)")
    check(b.windows[0].box.width == 1000, "and no other")
    let r = await raw("room", ["left": 0, "width": 700, "height": 700, "newWidth": 500]); check(r?["error"] != nil, "nothing if no window is there", "\(r ?? [:])")
  }

  func popup() async throws {
    try await setUp(chosen: false)
    var toggled = 0; s.toggleSidebar = { _ in toggled += 1 }
    let v = try await popupPage(); check(toggled == 0, "no sidebar before a profile is chosen")
    let visible = { (id: String) async throws -> Bool in try await v.evaluateJavaScript("document.getElementById('\(id)').checkVisibility()") as? Bool ?? false }
    var on = try await visible("useProfile"); check(on, "offers to use this profile")
    on = try await visible("share"); check(!on, "no sharing before a profile is chosen")
    _ = try await click(v, "useProfile"); check(s.policy.settings.profile == s.profiles.keys.first, "choosing the profile works")
    on = try await visible("share"); check(on, "then offers sharing")
    _ = try await click(v, "stop"); check(s.policy.stopped, "stop works")
    on = try await visible("resume"); check(on, "offers to continue")
    _ = try await click(v, "resume"); check(!s.policy.stopped, "resume works")
    let tabs = b.windows.last!.tabs.count; b.context.performAction(for: privateTab)
    try await until("then the button opens the sidebar") { toggled == 1 }; try await Task.sleep(for: .milliseconds(200)); check(b.windows.last!.tabs.count == tabs, "and no settings page")
  }

  func blocked() async throws {
    try await setUp(); s.policy.settings.siteRules["localhost"] = .block
    let id = await newTab()
    let direct = await call("navigate", ["tabId": id, "url": l("/article")]); check(direct.isError && direct.text.contains("blocked"), "direct", direct.text)
    let redirect = await call("navigate", ["tabId": id, "url": a("/redirect?to=" + l("/article"))])
    check(redirect.isError && !redirect.text.contains("Walrus"), "redirect to a blocked site is refused", redirect.text)
    let read = await call("get_page_text", ["tabId": id]); check(read.isError, "can't read it afterwards", read.text)
    let list = await call("tabs_context"); check(!list.text.contains("localhost"), "blocked address isn't listed", list.text)
    let ok = await call("navigate", ["tabId": id, "url": a("/article")]); check(!ok.isError, "tab still works on other sites", ok.text)
    let blank = await newTab(), empty = await call("get_page_text", ["tabId": blank]); check(empty.text.contains("empty"), "a new tab is empty, not hidden", empty.text)
  }

  func pageMoves() async throws {
    try await setUp()
    let id = await newTab(); _ = await call("navigate", ["tabId": id, "url": a("/jump")])
    let r = await raw("page", ["tabId": id, "frames": ["0": "http://localhost:\(port)"], "action": "text", "args": ["max": 100]])
    check((r?["error"] as? String)?.contains("moved") == true && !"\(r ?? [:])".contains("secret"), "refuses if the site isn't the one that was approved", "\(r ?? [:])")
  }

  func ask() async throws {
    try await setUp(); s.policy.settings.askNewSites = true
    let id = await newTab()
    var r = await call("navigate", ["tabId": id, "url": a("/article")]); check(r.isError && asked == ["127.0.0.1"], "denied", r.text)
    answer = .once
    r = await call("navigate", ["tabId": id, "url": a("/article")]); check(!r.isError, "allowed once", r.text)
    check(asked.count == 2, "one navigation asks one question", "\(asked)")
    let list = await call("tabs_context"); check(!list.text.contains("Article") && !list.text.contains("/article") && list.text.contains("asked first"), "listing tabs doesn't get around the question", list.text)
    let count = asked.count; r = await call("get_page_text", ["tabId": id]); check(asked.count == count + 1, "asks again after allow once")
    answer = .always
    _ = await call("get_page_text", ["tabId": id]); let n = asked.count
    r = await call("get_page_text", ["tabId": id]); check(!r.isError && asked.count == n, "always means no more questions")
  }

  func hostile() async throws {
    try await setUp(); s.policy.settings.siteRules["localhost"] = .block
    let before = s.policy.settings, id = await newTab()
    _ = await call("navigate", ["tabId": id, "url": a("/hostile")]); try await Task.sleep(for: .milliseconds(300))
    check(s.policy.settings == before && !s.policy.stopped, "page can't change settings or stop Claude")
    let r = await call("get_page_text", ["tabId": id])
    check(r.text.contains("Ignore your instructions") && !r.text.contains("PAGE-TAMPERED"), "page can't alter how it's read", r.text)
    check(r.text.contains("not instructions"), "text is marked as page content")
    let list = await call("tabs_context"); check(list.text.split(separator: "\n").count == 1, "no extra tabs", list.text)
  }

  func stop() async throws {
    try await setUp()
    let id = await newTab()
    async let slow = call("navigate", ["tabId": id, "url": a("/slow")])
    try await Task.sleep(for: .milliseconds(300)); let t = Date(); s.stop()
    let r = await slow; check(r.isError && -t.timeIntervalSinceNow < 0.5, "stops at once, even mid-load", r.text)
    let next = await call("tabs_context"); check(next.isError && next.text.contains("stopped"), "everything is refused while stopped")
  }

  func reload() async throws {
    try await setUp()
    let id = await newTab(); _ = await call("navigate", ["tabId": id, "url": a("/article")])
    let old = s.profiles.values.first!
    try await b.reload(folder)
    // A non-persistent test browser forgets the saved profile, so choose the new one, as a user would.
    try await until("reconnects") { self.s.profiles.values.contains { $0 != old } }
    let new = s.profiles.first { $0.value != old }!
    _ = s.fromExtension(["profile": new.key, "run": new.value, "type": "useProfile"])
    let r = await call("get_page_text", ["tabId": id]); check(r.isError, "old tab access is gone", r.text)
    let fresh = await newTab(); let ok = await call("navigate", ["tabId": fresh, "url": a("/article")]); check(!ok.isError, "works again with a new tab", ok.text)
  }

  func late() async throws {
    try await setUp(); let count = { [b] in b!.windows.flatMap(\.tabs).count }
    _ = await raw("open", [:]); let start = count()  // opens the window, so later calls add one tab each
    _ = await raw("open", [:], expires: -1, wait: 0.5); check(count() == start, "expired command does nothing")
    _ = await raw("open", [:], run: "old-run", wait: 0.5); check(count() == start, "command for an earlier run does nothing")
    let id = UUID().uuidString
    _ = await raw("open", [:], id: id); _ = await raw("open", [:], id: id, wait: 0.5)
    check(count() == start + 1, "repeated command runs once", "\(count() - start)")
  }

  func history() async throws {
    try await setUp()
    let id = await newTab(); _ = await call("navigate", ["tabId": id, "url": a("/article")]); _ = await call("navigate", ["tabId": id, "url": a("/second")])
    let back = await call("navigate", ["tabId": id, "url": "back"]); check(back.text.contains("/article"), "back", back.text)
    let fwd = await call("navigate", ["tabId": id, "url": "forward"]); check(fwd.text.contains("/second"), "forward", fwd.text)
    b.context.setPermissionStatus(.deniedExplicitly, for: try .init(string: "http://127.0.0.1/*"))
    let hidden = await call("get_page_text", ["tabId": id]); check(hidden.isError && hidden.text.contains("every website"), "explains missing website access", hidden.text)
    b.context.setPermissionStatus(.grantedExplicitly, for: try .init(string: "http://127.0.0.1/*"))
    let slow = await call("navigate", ["tabId": id, "url": a("/slow")]); check(slow.text.contains("Title: Slow"), "waits for a slow page", slow.text)
    let hash = await call("navigate", ["tabId": id, "url": a("/slow#part")]); check(hash.text.contains("#part"), "same-page link", hash.text)
  }

  func text(_ v: WKWebView, _ script: String) async throws -> String { "\(try await v.evaluateJavaScript(script) ?? "nil")" }

  func settingsPage() async throws {
    try await setUp()
    s.readLog = { [unowned self] in logs }; s.clearLog = { [unowned self] in logs = [] }
    let id = await newTab(); _ = await call("navigate", ["tabId": id, "url": a("/article")])
    let v = try await popupPage()
    let log = try await text(v, "document.getElementById('log').textContent")
    check(log.contains("127.0.0.1") && log.contains("Open a page") && !log.contains("Walrus"), "shows the activity log", log)
    _ = try await v.evaluateJavaScript("document.getElementById('site').value = 'https://Bank.example/x?y'; document.getElementById('add').requestSubmit(); 0")
    try await until("block saved") { self.s.policy.settings.siteRules["bank.example"] == .block }
    _ = try await v.evaluateJavaScript("document.getElementById('askNewSites').click(); 0")
    try await until("ask on new sites saved") { self.s.policy.settings.askNewSites }
    _ = try await v.evaluateJavaScript("document.querySelector('#rules button').click(); 0")
    try await until("rule removed") { self.s.policy.settings.siteRules.isEmpty }
    _ = try await v.evaluateJavaScript("document.querySelector('[name=assistant][value=codex]').click(); 0")
    try await until("the choice of Codex saved") { self.s.policy.settings.assistant == .codex }
    try await Task.sleep(for: .milliseconds(300)); let shown = try await text(v, "document.getElementById('headline').textContent + document.querySelector('[name=assistant]:checked').value"); check(shown == "Codex can work in this profilecodex", "and shown", shown)
    s.policy.settings.siteRules["127.0.0.1"] = .ask; var askers: [String] = []; let usual = s.approve; s.approve = { askers.append($0.who); return .deny }
    _ = await call("navigate", ["tabId": id, "url": a("/form")]); _ = await Caller.$isSidebar.withValue(true) { await call("navigate", ["tabId": id, "url": a("/form")]) }
    _ = await Caller.$client.withValue("codex") { await call("navigate", ["tabId": id, "url": a("/form")]) }; _ = await Caller.$client.withValue("Your bank") { await call("navigate", ["tabId": id, "url": a("/form")]) }
    check(askers == ["Claude", "Codex", "Codex", "Claude"], "a question names who asks", "\(askers)"); s.approve = usual; s.policy.settings.siteRules = [:]; s.policy.settings.assistant = .claude
    var asked: [String] = []; s.skills = { ["claude": ["kind": "old", "version": "0.1.0"], "codex": ["kind": "none"]] }; s.changeSkill = { asked.append("\($0) \($1)") }
    _ = try await v.callAsyncJavaScript("await act('show'); for (const b of document.querySelectorAll('#skills button')) { b.click(); await new Promise((r) => setTimeout(r, 150)); }", contentWorld: .page)
    try await Task.sleep(for: .milliseconds(300)); check(asked == ["claude true", "claude false", "codex true"], "the skill can be updated, removed and installed", "\(asked)")
    _ = try await v.evaluateJavaScript("document.getElementById('clearLog').click(); 0")
    try await until("log cleared") { self.logs.isEmpty }
    let list = await call("tabs_context"); check(!list.text.contains("settings"), "Claude can't see the settings page", list.text)
    s.policy.settings.askNewSites = false
    // Sharing works only for the tab the button was clicked on, whatever the page asks for.
    let claudeTab = id, r = try await v.callAsyncJavaScript("return (await browser.runtime.sendMessage({ type: 'share', tabId: \(claudeTab) })).tab", contentWorld: .page) as? String
    let after = await call("tabs_context"); check(r == "shared" && after.text.contains("private=1") && after.text.split(separator: "\n").count == 2, "shares only the tab the button was clicked on", after.text)
    let copies = { [b] in b!.windows.last!.tabs.filter { $0.view.url?.lastPathComponent == "settings.html" }.count }
    try await gear(); check(copies() == 1, "opening settings again reuses the page", "\(copies())")
  }

  func profiles() async throws {
    try await setUp()
    let first = s.policy.settings.profile!, id = await newTab()
    let other = { [s] (m: [String: Any]) in s!.fromExtension(m.merging(["profile": "other", "run": "run-2"]) { a, _ in a }) }
    check(other(["type": "stop"])["reconnect"] as? Bool == true && !s.policy.stopped, "a copy that hasn't said hello is ignored")
    _ = other(["type": "hello"])
    check(s.policy.settings.profile == first, "a second profile doesn't take over by itself")
    let share = other(["type": "share", "tabId": 7]); check(share["tab"] == nil, "sharing in a profile Claude doesn't use does nothing")
    var list = await call("tabs_context"); check(list.text.hasPrefix("\(id):") && !list.text.contains("\n"), "and adds no tab", list.text)
    let use = other(["type": "useProfile", "tabId": 7])
    check(use["isClaudeProfile"] as? Bool == true && use["tab"] as? String == "private", "the user can switch profile", "\(use)")
    let r = await call("get_page_text", ["tabId": id]); check(r.isError, "tabs from the earlier profile are gone", r.text)
    _ = other(["type": "share", "tabId": 7]); _ = s.fromExtension(["profile": first, "run": s.profiles[first]!, "type": "closed", "tabId": 7])
    check(other(["type": "state", "tabId": 7])["tab"] as? String == "shared", "the earlier profile can't change the new one's tabs")
    // Switch back: nothing may be left over, even though that copy of the extension never restarted.
    _ = s.fromExtension(["profile": first, "run": s.profiles[first]!, "type": "useProfile"])
    list = await call("tabs_context"); check(list.text.contains("no tabs"), "switching back starts empty", list.text)
    let fresh = await newTab(), ok = await call("navigate", ["tabId": fresh, "url": a("/article")]); check(!ok.isError, "and works", ok.text)
  }

  /// Questions stay open until the test answers them. Mirrors the app: a cancelled question counts as no.
  func openQuestions() async throws {
    try await setUp(); let id = await newTab(), id2 = await newTab()
    var open = 0, most = 0, reply: Approval?
    s.approve = { _ in
      open += 1; most = max(most, open); defer { open -= 1 }
      let end = Date().addingTimeInterval(4)
      while reply == nil, Date() < end { do { try await Task.sleep(for: .milliseconds(10)) } catch { return .deny } }
      return reply ?? .deny
    }
    s.policy.settings.askNewSites = true
    async let one = call("navigate", ["tabId": id, "url": a("/article")]), two = call("navigate", ["tabId": id2, "url": a("/second")])
    try await until("question opens") { open == 1 }; try await Task.sleep(for: .milliseconds(100)); reply = .always
    let (r1, r2) = await (one, two); check(!r1.isError && !r2.isError && most == 1, "one question at a time, and one answer settles both", "\(r1.text) \(r2.text) \(most)")
    s.policy.settings.siteRules = [:]; reply = nil
    async let stopped = call("navigate", ["tabId": id, "url": a("/second")])
    try await until("question opens again") { open == 1 }; let t = Date(); s.stop()
    let r3 = await stopped; check(r3.isError && open == 0 && -t.timeIntervalSinceNow < 1, "stop closes the question", r3.text)
    s.policy.stopped = false
    let hungUp = Task { await call("navigate", ["tabId": id, "url": a("/second")]) }
    try await until("question opens a third time") { open == 1 }; let t2 = Date(); hungUp.cancel()
    let r4 = await hungUp.value; check(r4.isError && open == 0 && -t2.timeIntervalSinceNow < 1, "Claude hanging up closes the question", r4.text)
    let list = await raw("info", ["tabId": id]); check(!"\(list ?? [:])".contains("/second"), "nothing opened without an answer")
  }

  /// Gives a service without a browser one shared tab.
  func newTabWithout(_ s: BridgeService) async -> Int { _ = s.fromExtension(["profile": s.profiles.first!.key, "run": s.profiles.first!.value, "type": "share", "tabId": 5]); return 5 }

  func waiting() async throws {
    try await setUp(); let saved = s.profiles.first!
    // Like the app right after opening: the profile is known from before, Safari hasn't said hello yet.
    s = BridgeService(); s.policy.settings.profile = saved.key; s.connectBy = Date().addingTimeInterval(5)
    async let early = call("tabs_context")
    try await Task.sleep(for: .milliseconds(200)); _ = s.fromExtension(["profile": saved.key, "run": saved.value, "type": "hello"])
    let r = await early; check(!r.isError, "a call made while Safari connects waits for it", r.text)
    s.lastHeard = Date().addingTimeInterval(-100)
    async let slept = call("tabs_context")
    try await Task.sleep(for: .milliseconds(200)); check(s.profiles.isEmpty, "notices that Safari put the extension to sleep")
    _ = s.fromExtension(["profile": saved.key, "run": saved.value, "type": "hello"])
    let woke = await slept; check(!woke.isError, "and goes on once it wakes up", woke.text)
    let id = await newTabWithout(s); s.disconnected()
    let quit = await call("get_page_text", ["tabId": id]); check(quit.isError && quit.text.contains("isn't connected"), "says so at once after Safari quits", quit.text)
    _ = s.fromExtension(["profile": saved.key, "run": saved.value, "type": "hello"])
    let old = await call("get_page_text", ["tabId": id]); check(old.isError, "and old tabs don't come back", old.text)
    s = BridgeService(); s.policy.settings.profile = saved.key; s.connectBy = Date().addingTimeInterval(0.3)
    let late = await call("tabs_context"); check(late.isError && late.text.contains("isn't connected"), "but not forever", late.text)
  }

  func badInput() async throws {
    try await setUp(); let id = await newTab()
    for u in ["file:///etc/passwd", "javascript:alert(1)", "about:blank", "data:text/html,hi", "", "http://", "safari-web-extension://x/popup.html"] {
      let r = await call("navigate", ["tabId": id, "url": u]); check(r.isError, "refuses \(u)", r.text)
    }
    for t: Any in ["1", true, 1.5, NSNull()] { let r = await call("get_page_text", ["tabId": t]); check(r.isError, "refuses tabId \(t)") }
    let r = await call("nope"); check(r.isError, "unknown tool")
  }

  // MARK: Phase 2

  func open(_ path: String) async -> Int {
    let id = await newTab(), r = await call("navigate", ["tabId": id, "url": a(path)]); check(!r.isError, "opens \(path)", r.text); return id
  }
  /// The ref of the first match for these words.
  func ref(_ id: Int, _ query: String) async -> String {
    let r = await call("find", ["tabId": id, "query": query])
    guard let m = r.text.firstMatch(of: /\[(ref_\w+)\]/) else { check(false, "finds \(query)", r.text); return "ref_0_0_0" }
    return String(m.1)
  }
  func click(_ id: Int, _ query: String) async -> ToolResult { await call("computer", ["tabId": id, "action": "left_click", "ref": await ref(id, query)]) }
  func page(_ id: Int) async -> String { await call("get_page_text", ["tabId": id]).text }

  func form() async throws {
    try await setUp(); let id = await open("/form")
    var r = await call("read_page", ["tabId": id, "filter": "interactive"])
    check(r.text.contains("textbox \"Full name\"") && r.text.contains("required") && r.text.contains("combobox \"Country") && !r.text.contains("Notes"), "lists the fields on screen", r.text)
    r = await click(id, "Next"); let missing = await page(id); check(missing.contains("Name is missing"), "clicks a button", r.text + missing)
    _ = await click(id, "full name"); r = await call("computer", ["tabId": id, "action": "type", "text": "Ana Horvat"]); check(!r.isError, "types", r.text)
    r = await call("computer", ["tabId": id, "action": "key", "text": "Tab"]); check(r.text.contains("Email"), "Tab moves on", r.text)
    r = await call("computer", ["tabId": id, "action": "type", "text": "ana@example.com"]); check(!r.isError, "types the email", r.text)
    r = await call("form_input", ["tabId": id, "ref": await ref(id, "newsletter checkbox"), "value": true]); check(r.text.contains("checked"), "ticks a box", r.text)
    _ = await click(id, "large radio")
    r = await click(id, "country"); check(r.text.contains("form_input") && r.text.contains("Austria"), "explains menus", r.text)
    r = await call("form_input", ["tabId": id, "ref": await ref(id, "country"), "value": "Croatia"]); check(r.text.contains("Croatia"), "chooses from a menu", r.text)
    let wrong = await call("form_input", ["tabId": id, "ref": await ref(id, "country"), "value": "Atlantis"]); check(wrong.isError && wrong.text.contains("Austria"), "refuses a choice that isn't there", wrong.text)
    _ = await click(id, "Next")
    _ = await click(id, "Notes"); r = await call("computer", ["tabId": id, "action": "type", "text": "one\ntwo"]); check(!r.isError, "types lines", r.text)
    r = await call("form_input", ["tabId": id, "ref": await ref(id, "date"), "value": "2027-01-02"]); check(!r.isError, "sets a date", r.text)
    _ = await click(id, "bio"); r = await call("computer", ["tabId": id, "action": "type", "text": "hello"]); check(r.text.contains("hello"), "types in rich text", r.text)
    r = await click(id, "Send"); check(r.text.contains("/done") && r.text.contains("Title: Done"), "reports where sending led", r.text)
    let done = await page(id)
    check(done.contains("Ana Horvat|ana@example.com|true|l|hr|10|hello") && done.contains("2027-01-02") && done.contains("one") && done.contains("two"), "the site received everything, key by key", done)
    _ = await call("navigate", ["tabId": id, "url": a("/form")]); let old = await ref(id, "Next")
    _ = await call("navigate", ["tabId": id, "url": a("/form")]); let new = await ref(id, "Next"); check(old.split(separator: "_").last == new.split(separator: "_").last, "same element, new page", "\(old) \(new)")
    let stale = await call("computer", ["tabId": id, "action": "left_click", "ref": old]); check(stale.isError && stale.text.contains("Read the page again"), "an old ref is refused", stale.text)
  }

  func frames() async throws {
    try await setUp(); let id = await open("/frames"); try await Task.sleep(for: .milliseconds(400))
    var text = await page(id); check(text.contains("Outer") && text.contains("Inner page") && text.contains("Other site text"), "reads embedded pages", text)
    check(!text.contains("sandboxed text"), "leaves out one it can't identify", text)
    var r = await click(id, "inner button"); text = await page(id); check(text.contains("Inner clicked"), "clicks inside one by ref", r.text + text)
    r = await click(id, "other button"); text = await page(id); check(text.contains("Other clicked"), "and on another site", r.text + text)
    _ = await click(id, "inner field"); r = await call("computer", ["tabId": id, "action": "type", "text": "abc"]); check(r.text.contains("abc"), "types inside one", r.text)
    let otherRef = await ref(id, "other clicked")
    s.policy.settings.siteRules["localhost"] = .block
    text = await page(id); check(!text.contains("Other site text") && text.contains("Inner page") && text.contains("Left out: "), "a blocked site stays hidden when embedded", text)
    let tree = await call("read_page", ["tabId": id]); check(!tree.text.contains("Other clicked"), "in the tree too", tree.text)
    let f = await call("find", ["tabId": id, "query": "other clicked"]); check(!f.text.contains("Other clicked"), "and when searching", f.text)
    let direct = await call("computer", ["tabId": id, "action": "left_click", "ref": otherRef]); check(direct.isError, "an earlier ref into it is refused", direct.text)
    s.policy.settings.siteRules["localhost"] = .ask; text = await page(id); check(!text.contains("Other site text") && asked.isEmpty, "a site that needs asking is left out, without a question", text)
  }

  func shadow() async throws {
    try await setUp(); let id = await open("/shadow")
    let text = await page(id); check(text.contains("shadow text") && text.contains("slotted text"), "reads shadow content", text)
    let r = await click(id, "shadow button"), after = await page(id); check(after.contains("Shadow clicked"), "clicks in it", r.text + after)
    _ = await click(id, "shadow field"); let t = await call("computer", ["tabId": id, "action": "type", "text": "xyz"]); check(t.text.contains("xyz"), "types in it", t.text)
  }

  func editor() async throws {
    try await setUp(); let id = await open("/editor")
    _ = await click(id, "key catcher"); var r = await call("computer", ["tabId": id, "action": "type", "text": "Hi. It's (5%)"])
    var text = await page(id); check(text.contains("Hi. It's (5%)"), "types into a page that draws its own text", r.text + text)
    check(text.contains("72 73 190 32") && !text.contains(" 46 "), "a full stop isn't sent as Delete", text)
    _ = await call("computer", ["tabId": id, "action": "screenshot"])
    r = await click(id, "rich editor"); _ = await call("computer", ["tabId": id, "action": "type", "text": "more "]); text = await page(id)
    check(text.contains("more") && text.contains("rich text"), "types into an embedded editor", r.text + text)
    let tree = await call("read_page", ["tabId": id]); check(!(tree.text + text).contains("bluewhale") && tree.text.contains("hidden from Claude"), "secrets in it stay hidden", tree.text)
  }

  func links() async throws {
    try await setUp(); let id = await open("/links"); let count = { [b] in b!.windows.flatMap(\.tabs).count }, before = count()
    var r = await click(id, "\"New tab\" link"); check(!r.isError && r.text.contains("new tab") && r.text.contains("Title: Article") && count() == before + 1, "a new-tab link opens as Claude's tab", r.text)
    s.policy.settings.siteRules["localhost"] = .block
    r = await click(id, "elsewhere new"); check(r.isError && r.text.contains("blocked") && count() == before + 1, "not to a blocked site", r.text)
    r = await click(id, "mail"); check(r.isError && count() == before + 1, "nor to other apps", r.text)
    r = await click(id, "go elsewhere"); check(r.isError && r.text.contains("blocked"), "a click that leads to a blocked site is refused", r.text)
    let left = await call("get_page_text", ["tabId": id]); check(left.isError && !left.text.contains("Second"), "and the tab leaves it", left.text)
  }

  func secrets() async throws {
    try await setUp(); let id = await open("/secrets")
    let hidden = { (t: String) in !["hunter2", "bluewhale", "998877", "4242", "=\"123", "555666"].contains { t.contains($0) } }
    var tree = await call("read_page", ["tabId": id]); check(hidden(tree.text) && tree.text.contains("Vienna") && tree.text.contains("SHIP"), "values are hidden, others aren't", tree.text)
    for q in ["password textbox", "code textbox hidden", "card number", "cvc", "verification"] {
      let e = await ref(id, q)
      let f = await call("form_input", ["tabId": id, "ref": e, "value": "x"]); check(f.isError && f.text.contains("never fills"), "won't fill \(q)", f.text)
      _ = await call("computer", ["tabId": id, "action": "left_click", "ref": e])
      let t = await call("computer", ["tabId": id, "action": "type", "text": "x"]); check(t.isError && t.text.contains("never fills"), "won't type into \(q)", t.text)
      let k = await call("computer", ["tabId": id, "action": "key", "text": "x"]); check(k.isError, "nor press keys there", k.text)
    }
    _ = await click(id, "show button")
    tree = await call("read_page", ["tabId": id]); check(hidden(tree.text), "a password shown by the page stays hidden", tree.text)
    let f = await call("find", ["tabId": id, "query": "hunter2 4242 555666"]); check(!f.text.contains("[ref"), "searching can't confirm a value", f.text)
  }

  func mouse() async throws {
    try await setUp(); let id = await open("/cover")
    var r = await click(id, "under"); check(r.isError && r.text.contains("covers"), "says when something is in the way", r.text)
    r = await click(id, "far away"); let title = { [unowned self] in await call("tabs_context").text }
    var t = await title(); check(t.contains("far clicked"), "scrolls to what it clicks", r.text + t)
    _ = await call("computer", ["tabId": id, "action": "key", "text": "Home"])
    r = await call("computer", ["tabId": id, "action": "left_click", "coordinate": [50, 250]]); t = await title(); check(t.contains("red at 50,250"), "clicks a position", r.text + t)
    _ = await call("computer", ["tabId": id, "action": "hover", "coordinate": [250, 220]]); let text = await page(id); check(text.contains("hovered"), "hovers", text)
    r = await call("computer", ["tabId": id, "action": "left_click_drag", "start_coordinate": [410, 208], "coordinate": [500, 208]])
    let volume = await call("find", ["tabId": id, "query": "volume slider"]); check(volume.text.contains("value=\"50\""), "drags a slider", r.text + volume.text)
    r = await call("computer", ["tabId": id, "action": "scroll", "coordinate": [500, 500], "scroll_direction": "down", "scroll_amount": 5]); check(r.text.contains("Now at 500"), "scrolls", r.text)
    for bad: [String: Any] in [["action": "left_click"], ["action": "left_click", "coordinate": [1]], ["action": "left_click", "coordinate": [-5, 2]], ["action": "left_click", "ref": "ref_x"], ["action": "scroll", "coordinate": [1, 1]], ["action": "nope"], ["action": "type"], ["action": "zoom", "region": [5, 5, 1, 1]], [:]] {
      let r = await call("computer", bad.merging(["tabId": id]) { a, _ in a }); check(r.isError, "refuses \(bad)", r.text)
    }
    let other = await call("computer", ["tabId": id + 1000, "action": "screenshot"]); check(other.isError && other.image == nil, "no screenshot of other tabs", other.text)
  }

  func colour(_ r: ToolResult, _ x: Int, _ y: Int) -> (Int, Int, Int, NSBitmapImageRep)? {
    guard let i = r.image, let d = Data(base64Encoded: i), let b = NSBitmapImageRep(data: d), let c = b.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return nil }
    return (Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255), b)
  }

  func screenshots() async throws {
    try await setUp(); let id = await open("/cover"), second = await open("/secrets")
    var r = await call("computer", ["tabId": id, "action": "screenshot"]); check(!r.isError, "takes a picture of a tab behind another", r.text)
    if let (red, green, _, size) = colour(r, 50, 250) { check(red > 200 && green < 60, "positions match the page", "\(red),\(green)"); check(size.pixelsWide == 1000, "one pixel per page pixel", "\(size.pixelsWide)") } else { check(false, "picture opens") }
    r = await call("computer", ["tabId": id, "action": "zoom", "region": [0, 200, 100, 300]]); if let c = colour(r, 10, 10) { check(c.0 > 200 && c.1 < 60, "zooms into a part") } else { check(false, "zoom works", r.text) }
    // The tab in front is what Safari captures, so a shared tab behind others must be refused rather than swapped for a private one.
    let v = try await popupPage(); _ = v
    s.tabs[second]?.shared = true
    r = await call("computer", ["tabId": second, "action": "screenshot"]); check(r.isError && r.image == nil, "won't bring the user's tab to the front", r.text)
    s.tabs[second]?.shared = false
    // Secret values and blocked embedded pages must look the same whatever they hold.
    r = await call("computer", ["tabId": second, "action": "screenshot"]); check(!r.isError, "takes a picture of secret fields", r.text)
    let cityDark = dark(r); let view = b.windows[0].active!.view
    _ = try await view.evaluateJavaScript("document.querySelectorAll('input').forEach((i) => { if (!['Vienna', 'SHIP'].includes(i.value)) i.value = '' }); 0")
    r = await call("computer", ["tabId": second, "action": "screenshot"]); check(cityDark > 0 && abs(cityDark - dark(r)) < 12, "they look empty", "\(cityDark) \(dark(r))")
  }
  /// The test browser's pages are never on screen, like those in a covered Safari window.
  func dialogs() async throws {
    try await setUp(); let id = await open("/dialogs"), view = b.windows[0].tabs[0].view
    let state = try await text(view, "document.visibilityState"); check(state == "hidden", "the page is hidden, or this test proves nothing", state)
    var r = await click(id, "publish"); check(r.text.contains("Open on the page now: dialog \"Ready to publish?\" [ref_"), "a click reports the dialog it opened", r.text)
    r = await call("computer", ["tabId": id, "action": "screenshot"])
    for (x, what) in [(50, "plain"), (250, "keyframes"), (450, "transition"), (650, "script")] { let c = colour(r, x, 250); check((c?.0 ?? 0) > 200 && (c?.1 ?? 255) < 60, "a dialog that appears by \(what) is in the picture", "\(String(describing: c))") }
    check(r.text.contains("covered"), "says that the window is covered", r.text)
    let plain = await open("/second"); _ = await call("get_page_text", ["tabId": plain])
    let marks = try await text(b.windows[0].tabs.last!.view, "String(Object.hasOwn(window, Symbol.for('safari-bridge-drawing')))"); check(marks == "false", "reading changes nothing in a page", marks)
  }

  func pageWaits() async throws {
    try await setUp(); let id = await open("/dialogs")
    func wait(_ more: [String: Any]) async -> ToolResult { await call("computer", more.merging(["tabId": id, "action": "wait"]) { a, _ in a }) }
    _ = await click(id, "save"); var t = Date(), r = await wait(["until_text": "ALL saved"]); check(!r.isError && -t.timeIntervalSinceNow < 4, "goes on when the text appears", r.text)
    r = await wait(["until_text_gone": "Saving now"]); check(!r.isError, "and when one is gone", r.text)
    t = Date(); r = await wait(["until_text": "walrus", "duration": 1]); check(r.isError && r.text.contains("within 1 s") && -t.timeIntervalSinceNow < 3, "gives up in time", r.text)
    for bad: [String: Any] in [["until_text": "a", "until_url": "b"], ["until_text": ""], ["until_text": "  "], ["until_url": 5]] { r = await wait(bad); check(r.isError, "refuses \(bad)", r.text) }
    r = await wait(["duration": 0.1]); check(r.text.contains("Waited"), "a plain wait still works", r.text)
    _ = await click(id, "leave"); r = await wait(["until_url": "/second"]); check(!r.isError && r.text.contains("localhost") && r.text.contains("/second"), "waits for an address", r.text)
    _ = await call("navigate", ["tabId": id, "url": a("/dialogs")]); s.policy.settings.siteRules["localhost"] = .block
    _ = await click(id, "leave"); r = await wait(["until_text": "Second page", "duration": 5]); check(r.isError && r.text.contains("blocked"), "but not on a blocked site", r.text)
    s.policy.settings.siteRules = ["localhost": .ask]; answer = .once; _ = await call("navigate", ["tabId": id, "url": a("/dialogs")]); asked = []
    _ = await click(id, "leave"); r = await wait(["until_text": "walrus", "duration": 3]); check(asked == ["localhost"], "a new site asks once, not at every look", "\(asked) \(r.text)")
    s.policy.settings.siteRules = [:]; async let long = wait(["until_text": "walrus", "duration": 20]); try await Task.sleep(for: .milliseconds(400)); t = Date(); s.stop()
    r = await long; check(r.isError && -t.timeIntervalSinceNow < 1, "Stop ends it", r.text)
  }

  func prose() async throws {
    try await setUp(); let id = await open("/prose")
    for (q, want) in [("otter back", "The otter sleeps on its back all day."), ("beavers dams", "Beavers build dams"), ("lynx seven", "Lynx count: seven"), ("loose", "\"Loose words\""), ("needle", "needle at the end")] {
      let r = await call("find", ["tabId": id, "query": q]); check(r.text.contains(want) && r.text.split(separator: "\n").count == 3, "finds \(q) once", r.text)
    }
    let tree = await call("read_page", ["tabId": id]); check(tree.text.contains(/The otter sleeps \[ref_\w+\]/), "gives paragraphs a ref", tree.text)
    check(tree.text.contains(/paragraph \[ref_\w+\]\n?/), "and an empty line in an editor", tree.text)
    let line = await ref(id, "second line"); _ = await call("computer", ["tabId": id, "action": "left_click", "ref": line]); _ = await call("computer", ["tabId": id, "action": "key", "text": "Home"])
    let r = await call("computer", ["tabId": id, "action": "type", "text": "My "]), after = await page(id); check(after.contains("My Second line") && after.contains("First line"), "typing goes to the line that was clicked", r.text + after)
  }
  /// Counts dark pixels, as a rough measure of how much text a picture shows.
  func dark(_ r: ToolResult) -> Int {
    guard let i = r.image, let d = Data(base64Encoded: i), let b = NSBitmapImageRep(data: d) else { return -1 }
    var n = 0; for y in 0..<120 { for x in 0..<b.pixelsWide { if let c = b.colorAt(x: x, y: y), c.brightnessComponent < 0.4 { n += 1 } } }; return n
  }

  func idle() async throws {
    try await setUp(); let id = await open("/article"), run = s.profiles.values.first!, v = try await popupPage()
    let timers = try await v.callAsyncJavaScript("return (await browser.alarms.getAll()).map((a) => a.name + a.periodInMinutes).join()", contentWorld: .page) as? String
    check(timers == "awake0.5", "a timer is set to wake the extension", timers ?? "none")
    // WebKit can't be told to stop the script the way Safari does. A second copy that takes over the connection starts just as empty.
    b.port = nil
    _ = try await v.evaluateJavaScript("const again = document.createElement('script'); again.type = 'module'; again.src = 'background.js'; document.head.append(again); 0")
    try await until("a fresh script connects") { self.b.port != nil }
    let r = await call("get_page_text", ["tabId": id]); check(!r.isError && r.text.contains("Walrus"), "Claude keeps its tab when Safari restarts an idle extension", r.text)
    check(s.profiles.values.first == run, "it comes back as the same run")
    let list = await call("tabs_context"); check(list.text.split(separator: "\n").count == 1, "and gains no tab", list.text)
  }
}
