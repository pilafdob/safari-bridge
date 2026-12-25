import Foundation
import Synchronization
import PDFKit

/// The user's own installed Codex. We start it as published and never read or keep its sign-in.
struct Codex: AssistantProgram {
  var executable: URL
  var arguments: [String] = []  // before our own, for tests
  var bridge: [String]

  /// Our server's name in Codex. A name of its own, so a server of the user's can't be mixed into it.
  static let server = "cablespan_sidebar"
  static let signIn = "Codex isn't signed in. Open Terminal, run “codex login”, then start a new chat."

  /// Finds Codex, or the copy inside ChatGPT's app, and confirms OpenAI signed it. Takes about a second, so call it off the main thread.
  static func find(bridge: [String]) throws(AssistantProblem) -> Codex {
    let places = [NSHomeDirectory() + "/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex", "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"].filter(FileManager.default.isExecutableFile)
    guard !places.isEmpty else { throw .notInstalled }
    guard let real = places.lazy.flatMap(programs).first(where: isGenuine) else { throw .notGenuine }
    return Codex(executable: real, bridge: bridge)
  }

  /// npm installs a script that starts the real program from the same package. We start that one ourselves.
  static func programs(_ path: String) -> [URL] {
    let real = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    guard real.pathExtension == "js" else { return [real] }
    let package = real.deletingLastPathComponent().deletingLastPathComponent(), inside = "codex-darwin-arm64/vendor/aarch64-apple-darwin/bin/codex"
    return ["node_modules/@openai/\(inside)", "../\(inside)"].map { package.appendingPathComponent($0).standardizedFileURL }
  }

  static func isGenuine(_ file: URL) -> Bool { Installed.isGenuine(file, identifier: "codex", team: "2DC432GLL2") }

  func start(model: String, prompt: String, folder: URL, _ handle: @escaping @MainActor (any AssistantProcess, AssistantEvent) -> Void) throws -> any AssistantProcess {
    try CodexProcess(self, model: model, prompt: prompt, folder: folder, handle)
  }

  // The idea of a home of our own comes from OWLA Butler (github.com/pilafdob/owla-butler), where it has proved itself.
  /// Codex's home for our chats. The user's own instructions, skills, servers and saved chats stay out of it, and it's emptied after each chat.
  static func home(in folder: URL) -> URL { folder.appendingPathComponent("codex") }

  /// Links the user's sign-in into our home. Never a copy: Codex changes the sign-in when it renews it, so a copy would sign the user out.
  static func prepare(_ home: URL, from user: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")) throws {
    clear(home)
    let files = FileManager.default
    try files.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    for name in ["auth.json", "auth.json.lock", "auth.lock"] where files.fileExists(atPath: user.appendingPathComponent(name).path) {
      try? files.createSymbolicLink(at: home.appendingPathComponent(name), withDestinationURL: user.appendingPathComponent(name))
    }
  }

  /// Which chat has the home now. An ended Codex can take a moment to close, and must not empty the home of the chat after it.
  private static let owners = Mutex<[URL: UUID]>([:])
  static func take(_ home: URL) throws -> UUID {
    try owners.withLock { o in let me = UUID(); o[home] = me; try prepare(home); return me }
  }
  static func leave(_ home: URL, _ owner: UUID) { owners.withLock { if $0[home] == owner { clear(home) } } }

  /// Empties our home. Removing a link leaves the user's file alone. A sign-in that is no link would be the only one there is, so it stays.
  static func clear(_ home: URL) {
    for f in (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
      where f.lastPathComponent != "auth.json" || (try? f.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { try? FileManager.default.removeItem(at: f) }
  }

  /// Codex has no single switch for "only these tools". A newer version ignores a name it no longer knows, and `CodexProcess` watches for anything that slips through.
  static let off = ["shell_tool", "unified_exec", "shell_snapshot", "apps", "plugins", "remote_plugin", "hooks", "memories", "goals", "multi_agent", "view_image", "image_generation", "browser_use", "computer_use",
                    "in_app_browser", "js_repl", "tool_suggest", "skill_mcp_dependency_install", "workspace_dependencies", "sleep_tool"]
  var allArguments: [String] {
    let settings = Self.off.map { "features.\($0)=false" } + [
      "web_search=\"disabled\"", "agents.enabled=false", "skills.bundled.enabled=false", "skills.include_instructions=false", "project_doc_max_bytes=0",
      "include_permissions_instructions=false", "include_apps_instructions=false", "include_collaboration_mode_instructions=false", "include_environment_context=false",
      "history.persistence=\"none\"", "analytics.enabled=false", "feedback.enabled=false", "check_for_update_on_startup=false", "notify=[]",
    ]
    return arguments + ["app-server"] + settings.flatMap { ["-c", $0] }
  }

  /// Every tool call is put to the user, and never to a second model, which the user's own Codex settings may allow.
  static var approvals: NSDictionary { ["granular": ["sandbox_approval": false, "rules": false, "skill_approval": false, "request_permissions": false, "mcp_elicitations": true]] }

  /// What a chat starts with. `others` are servers that settings for the whole Mac may add, which stay off here.
  func thread(prompt: String, folder: URL, others: [String]) -> [String: Any] {
    var servers: [String: Any] = Dictionary(uniqueKeysWithValues: others.map { ($0, ["enabled": false]) })
    servers[Self.server] = ["command": bridge[0], "args": Array(bridge.dropFirst()), "enabled": true, "default_tools_approval_mode": "prompt", "tool_timeout_sec": 600] as [String: Any]
    return ["ephemeral": true,  // nothing is saved to ~/.codex/sessions
            "environments": [Any](),  // no folder and no shell to work in
            "sandbox": "read-only", "approvalPolicy": Self.approvals, "approvalsReviewer": "user", "cwd": folder.path, "baseInstructions": prompt, "config": ["mcp_servers": servers]]
  }
}

/// One running Codex, spoken to as its app server documents it: github.com/openai/codex, app-server.
@MainActor final class CodexProcess: AssistantProcess {
  private struct Call { var id: String, tool: String, input: NSDictionary }
  private let codex: Codex, prompt: String, folder: URL, handle: @MainActor (any AssistantProcess, AssistantEvent) -> Void
  private var lines: LineProcess!, count = 0
  private var thread: String?, turn: String?, isStopping = false, isSignedOut = false
  private var model: String, usual: String?, efforts: [String: String] = [:]
  private var unsent: [[String: Any]]?
  private var calls: [Call] = [], questions: [String: Any] = [:], streamed: Set<String> = []
  /// When the used-up parts of the user's allowance are back.
  private var full: [String: Double] = [:]

  init(_ codex: Codex, model: String, prompt: String, folder: URL, _ handle: @escaping @MainActor (any AssistantProcess, AssistantEvent) -> Void) throws {
    self.codex = codex; self.model = model; self.prompt = prompt; self.folder = folder; self.handle = handle
    let home = Codex.home(in: folder), owner = try Codex.take(home)
    lines = try LineProcess(codex.executable, codex.allArguments, Installed.environment(["CODEX_HOME": home.path]), folder: folder, cleanUp: { Codex.leave(home, owner) },
      line: { [weak self] d in DispatchQueue.main.async { MainActor.assumeIsolated { self?.read(d) } } },
      ended: { [weak self] e in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell(.exited(message: Self.plain(e))) } } })
    request("initialize", ["clientInfo": ["name": "cablespan", "title": Product.name, "version": Version.current], "capabilities": ["experimentalApi": true, "requestAttestation": false]])
  }

  // MARK: What the sidebar asks

  func say(_ text: String, _ files: [Attachment]) {
    if isSignedOut { return tell(.turnEnded(error: Codex.signIn)) }
    isStopping = false; unsent = files.flatMap(\.codexParts) + [["type": "text", "text": text]]
    sendWaiting()
  }
  func use(model: String) { self.model = model }
  func interrupt() {
    if unsent != nil { unsent = nil; return tell(.turnEnded(error: nil)) }
    isStopping = true
    if let thread, let turn { request("turn/interrupt", ["threadId": thread, "turnId": turn]) }
  }
  /// Codex runs the call it asked about, so the input can't be changed here.
  func allow(_ request: String, _ input: [String: Any]) { answer(request, "accept") }
  func deny(_ request: String, _ why: String) { answer(request, "decline") }
  func end() { lines.end() }
  func endNow() { lines.endNow() }

  private func sendWaiting() {
    guard let thread, let input = unsent else { return }
    unsent = nil
    var p: [String: Any] = ["threadId": thread, "input": input]
    if let m = model == "default" ? usual : model { p["model"] = m }
    if let e = efforts[model] { p["effort"] = e }
    request("turn/start", p)
  }
  private func tell(_ e: AssistantEvent) { handle(self, e) }
  /// The method is part of the number, so the answer says what it's for.
  private func request(_ method: String, _ params: [String: Any]) { count += 1; lines.write(["id": "\(method)#\(count)", "method": method, "params": params]) }
  private func answer(_ question: String, _ action: String) {
    guard let id = questions.removeValue(forKey: question) else { return }
    lines.write(["id": id, "result": ["action": action, "content": action == "accept" ? [String: Any]() : NSNull(), "_meta": NSNull()] as [String: Any]])
  }

  // MARK: What Codex says

  /// Anything unknown is skipped, so a newer Codex doesn't break the chat.
  private func read(_ line: Data) {
    guard let m = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
    let p = m["params"] as? [String: Any] ?? [:]
    if let method = m["method"] as? String {
      if let id = m["id"] { asked(method, id, p) } else { happened(method, p) }
    } else if let method = (m["id"] as? String)?.split(separator: "#").first { answered(String(method), m["result"] as? [String: Any], (m["error"] as? [String: Any])?["message"] as? String) }
  }

  private func answered(_ method: String, _ r: [String: Any]?, _ error: String?) {
    switch method {
    case "initialize":
      guard r != nil else { return fail(error) }
      lines.write(["method": "initialized"])
      request("account/read", ["refreshToken": false]); request("model/list", ["limit": 100]); request("config/read", ["includeLayers": false])
    case "account/read": isSignedOut = r?["requiresOpenaiAuth"] as? Bool == true && !(r?["account"] is [String: Any])
    case "model/list":
      let models = (r?["data"] as? [[String: Any]] ?? []).filter { $0["hidden"] as? Bool != true }
      for m in models { if let id = m["model"] as? String { efforts[id] = m["defaultReasoningEffort"] as? String } }
      let choices = models.compactMap { m in (m["model"] as? String).map { ModelChoice(id: $0, name: m["displayName"] as? String ?? $0, about: m["description"] as? String ?? "") } }
      if !choices.isEmpty { tell(.models([ModelChoice(id: "default", name: "Default", about: "The one Codex picks")] + choices)) }
    case "config/read":
      // Without the list, other servers could stay on.
      guard let config = r?["config"] as? [String: Any] else { return fail(error) }
      request("thread/start", codex.thread(prompt: prompt, folder: folder, others: (config["mcp_servers"] as? [String: Any] ?? [:]).keys.sorted()))
    case "thread/start":
      guard let r, let id = (r["thread"] as? [String: Any])?["id"] as? String else { return fail(error) }
      // An organisation's rules can override what we asked for. Then we don't go on.
      guard r["approvalsReviewer"] as? String == "user", Codex.approvals.isEqual(r["approvalPolicy"]), (r["sandbox"] as? [String: Any])?["type"] as? String == "readOnly" else { return foreign("other approval rules") }
      thread = id; usual = r["model"] as? String
      sendWaiting()
    case "turn/start":
      if let error { finish(explain(error, nil)) } else if turn == nil { turn = (r?["turn"] as? [String: Any])?["id"] as? String }
    default: break
    }
  }

  private func happened(_ method: String, _ p: [String: Any]) {
    let item = p["item"] as? [String: Any] ?? [:], id = item["id"] as? String ?? "", type = item["type"] as? String
    switch method {
    case "mcpServer/startupStatus/updated":
      let name = p["name"] as? String ?? "", status = p["status"] as? String
      if name != Codex.server { foreign(name) }
      else if status == "ready" || status == "failed" { tell(.started(tools: [], bridgeConnected: status == "ready")) }
    case "hook/started": foreign("a hook")
    case "turn/started":
      turn = (p["turn"] as? [String: Any])?["id"] as? String
      if isStopping { interrupt() }
    case "item/started":
      switch type {
      case "agentMessage": tell(.textStarted)
      case "reasoning": tell(.thinking)
      case "mcpToolCall":
        let server = item["server"] as? String, tool = item["tool"] as? String ?? "", input = item["arguments"] as? NSDictionary ?? [:]
        if server == "codex" { return }  // Codex's own list of what servers offer
        guard server == Codex.server else { return foreign(server ?? tool) }
        calls.append(Call(id: id, tool: tool, input: input))
        tell(.step(id: id, tool: ClaudeCode.toolPrefix + tool, input: Self.data(input)))
      case "userMessage", "contextCompaction", "plan", "functionCallOutput": break
      default: foreign(type ?? "")  // a command, an edit, a web search or something newer
      }
    case "item/agentMessage/delta":
      streamed.insert(p["itemId"] as? String ?? "")
      if let t = p["delta"] as? String { tell(.text(t)) }
    case "item/completed":
      if type == "agentMessage", streamed.remove(id) == nil, let t = item["text"] as? String, !t.isEmpty { tell(.text(t)) }
      if type == "mcpToolCall", item["server"] as? String == Codex.server {
        calls.removeAll { $0.id == id }
        let parts = (item["result"] as? [String: Any])?["content"] as? [[String: Any]] ?? [], error = (item["error"] as? [String: Any])?["message"] as? String
        let image = parts.lazy.filter { $0["type"] as? String == "image" }.compactMap { $0["data"] as? String }.first.flatMap { Data(base64Encoded: $0) }
        tell(.stepDone(id: id, text: error ?? parts.compactMap { $0["text"] as? String }.joined(separator: "\n"), isError: error != nil || item["status"] as? String == "failed", image: image))
      }
    case "account/rateLimits/updated":
      let limits = p["rateLimits"] as? [String: Any]
      for k in ["primary", "secondary"] { if let w = limits?[k] as? [String: Any] { full[k] = (w["usedPercent"] as? NSNumber)?.doubleValue ?? 0 >= 100 ? (w["resetsAt"] as? NSNumber)?.doubleValue : nil } }
    case "serverRequest/resolved":
      let key = "\(p["requestId"] ?? "")"
      if questions.removeValue(forKey: key) != nil { tell(.permissionWithdrawn(request: key)) }
    case "turn/completed":
      let t = p["turn"] as? [String: Any] ?? [:], e = t["error"] as? [String: Any]
      finish(t["status"] as? String == "failed" ? explain(e?["message"] as? String ?? "Codex couldn't finish.", e?["codexErrorInfo"] as? String) : nil)
    default: break
    }
  }

  /// Codex waits for an answer to these. Only questions about our own tools go to the user.
  private func asked(_ method: String, _ id: Any, _ p: [String: Any]) {
    let about = p["_meta"] as? [String: Any]
    switch method {
    case "mcpServer/elicitation/request":
      let key = "\(id)"; questions[key] = id
      guard p["serverName"] as? String == Codex.server, about?["codex_approval_kind"] as? String == "mcp_tool_call", let tool = about?["tool_name"] as? String else { return answer(key, "decline") }
      let input = about?["tool_params"] as? NSDictionary ?? [:]
      let call = calls.firstIndex { $0.tool == tool && $0.input == input }.map { calls.remove(at: $0) }
      tell(.permission(request: key, step: call?.id, tool: ClaudeCode.toolPrefix + tool, input: Self.data(input)))
    case "item/commandExecution/requestApproval", "item/fileChange/requestApproval": lines.write(["id": id, "result": ["decision": "decline"]])
    default: lines.write(["id": id, "error": ["code": -32601, "message": "Not available in \(Product.name)'s sidebar. Ask in the chat instead."] as [String: Any]])
    }
  }

  private func explain(_ e: String, _ kind: String?) -> String {
    if kind == "unauthorized" || e.contains("401") { return Codex.signIn }
    guard kind == "usageLimitExceeded" || e.firstMatch(of: /(?i)usage limit|rate.?limit|quota/) != nil else { return e }
    let back = full.values.max().map(Date.init(timeIntervalSince1970:)).flatMap { $0 > .now ? $0 : nil }
    return "Your Codex usage limit is reached." + (back.map { " It resets \($0.formatted(date: .abbreviated, time: .shortened))." } ?? "") + " You can pick another model, or Claude in \(Product.name)'s settings."
  }
  private func finish(_ error: String?) {
    turn = nil; isStopping = false; calls = []; questions = [:]; streamed = []
    tell(.turnEnded(error: error))
  }
  /// Something is on that we switched off. The sidebar closes the chat.
  private func foreign(_ what: String) { tell(.started(tools: [what], bridgeConnected: true)) }
  private func fail(_ why: String?) { lines.end(); tell(.exited(message: why ?? "It didn't start properly.")) }
  private static func data(_ d: NSDictionary) -> Data { (try? JSONSerialization.data(withJSONObject: d)) ?? Data("{}".utf8) }
  /// The last thing said, without the colours meant for a terminal.
  private static func plain(_ s: String) -> String { String(s.replacing(/\u{1B}\[[0-9;]*m/, with: "").split(separator: "\n").last ?? "") }
}

extension Attachment {
  /// The parts of a message to Codex that hold it. Codex takes text and pictures only, so a PDF is sent as its text, or as pictures if it's scanned.
  var codexParts: [[String: Any]] {
    func text(_ s: String) -> [String: Any] { ["type": "text", "text": s] }
    func image(_ d: Data) -> [String: Any] { ["type": "image", "url": "data:image/jpeg;base64," + d.base64EncodedString()] }
    let label = "Attached file \(name.debugDescription) (\(key))."
    switch content {
    case .image(let d): return [text(label + " The picture:"), image(d)]
    case .pdf(let d):
      guard let pdf = PDFDocument(data: d) else { return [text(label + " It couldn't be read, but you can upload it.")] }
      if let s = pdf.string, !s.allSatisfy(\.isWhitespace) { return [text(label + " The text of its \(pdf.pageCount) pages\(s.count > Self.longestText ? ", cut at \(Self.longestText) characters" : ""):\n\(s.prefix(Self.longestText))")] }
      let pages = (0..<min(pdf.pageCount, 10)).compactMap { pdf.page(at: $0)?.thumbnail(of: CGSize(width: 1568, height: 1568), for: .cropBox).tiffRepresentation.flatMap { Self.picture($0, 1568, 0.88) } }
      return [text(label + " It's scanned. Pictures of page 1 to \(pages.count) of \(pdf.pageCount):")] + pages.map(image)
    case .text(let s): return [text(label + " Its text:\n" + s)]
    case .folder(let f): return [text(f.label)]
    case .none: return [text(label + " You can't read this kind of file, but you can upload it.")]
    }
  }
}
