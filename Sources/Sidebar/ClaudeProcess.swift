import Foundation

struct ModelChoice: Equatable, Sendable { var id: String, name: String, about: String }

/// What Claude Code told us, reduced to what the sidebar shows.
enum ClaudeEvent: Equatable, Sendable {
  case models([ModelChoice])
  case started(tools: [String], bridgeConnected: Bool)
  case textStarted, text(String), thinking
  case step(id: String, tool: String, input: Data)
  case stepDone(id: String, text: String, isError: Bool, image: Data?)
  case permission(request: String, step: String?, tool: String, input: Data)
  case permissionWithdrawn(request: String)
  case turnEnded(error: String?)
  case exited(message: String)

  /// Reads one line of output. Anything unknown is skipped, so a newer Claude Code doesn't break the chat.
  static func read(_ line: Data) -> [ClaudeEvent] {
    guard let m = try? JSONSerialization.jsonObject(with: line) as? [String: Any], let type = m["type"] as? String else { return [] }
    func data(_ v: Any?) -> Data { (try? JSONSerialization.data(withJSONObject: v as? [String: Any] ?? [:])) ?? Data("{}".utf8) }
    let content = (m["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
    switch type {
    case "control_response":
      let models = ((m["response"] as? [String: Any])?["response"] as? [String: Any])?["models"] as? [[String: Any]] ?? []
      let choices = models.compactMap { x in (x["value"] as? String).map { ModelChoice(id: $0, name: x["displayName"] as? String ?? $0, about: x["description"] as? String ?? "") } }
      return choices.isEmpty ? [] : [.models(choices)]
    case "system" where m["subtype"] as? String == "init":
      let servers = m["mcp_servers"] as? [[String: Any]] ?? []
      return [.started(tools: m["tools"] as? [String] ?? [], bridgeConnected: servers.contains { $0["name"] as? String == ClaudeCode.server && $0["status"] as? String == "connected" })]
    case "stream_event":
      guard let e = m["event"] as? [String: Any] else { return [] }
      let block = (e["content_block"] as? [String: Any])?["type"] as? String, delta = e["delta"] as? [String: Any]
      if e["type"] as? String == "content_block_start" { return block == "text" ? [.textStarted] : block == "thinking" ? [.thinking] : [] }
      if delta?["type"] as? String == "text_delta", let t = delta?["text"] as? String { return [.text(t)] }
      return []
    case "assistant":
      return content.compactMap { b in
        guard b["type"] as? String == "tool_use", let id = b["id"] as? String, let tool = b["name"] as? String else { return nil }
        return .step(id: id, tool: tool, input: data(b["input"]))
      }
    case "user":
      return content.compactMap { b in
        guard b["type"] as? String == "tool_result", let id = b["tool_use_id"] as? String else { return nil }
        let parts = b["content"] as? [[String: Any]] ?? []
        let text = b["content"] as? String ?? parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        let image = parts.lazy.compactMap { ($0["source"] as? [String: Any])?["data"] as? String }.first.flatMap { Data(base64Encoded: $0) }
        return .stepDone(id: id, text: text, isError: b["is_error"] as? Bool ?? false, image: image)
      }
    case "control_request":
      guard let id = m["request_id"] as? String, let r = m["request"] as? [String: Any], r["subtype"] as? String == "can_use_tool" else { return [] }
      return [.permission(request: id, step: r["tool_use_id"] as? String, tool: r["tool_name"] as? String ?? "", input: data(r["input"]))]
    case "control_cancel_request": return (m["request_id"] as? String).map { [.permissionWithdrawn(request: $0)] } ?? []
    case "result":
      let failed = m["is_error"] as? Bool ?? false
      let why = m["result"] as? String ?? (m["errors"] as? [String])?.joined(separator: "\n") ?? "Claude couldn't finish."
      return [.turnEnded(error: failed ? why : nil)]
    default: return []
    }
  }
}

/// One running Claude Code, which is one chat. Ending it forgets the chat.
@MainActor final class ClaudeProcess {
  private let process = Process(), input = Pipe(), folder: URL
  private let writer = DispatchQueue(label: "org.safaribridge.sidebar.write")
  private var count = 0

  init(_ claude: ClaudeCode, model: String, prompt: String, folder: URL = ClaudeCode.folder, _ handle: @escaping @MainActor (ClaudeProcess, ClaudeEvent) -> Void) throws {
    self.folder = folder
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let output = Pipe(), errors = Pipe(), log = ClaudeCode.log(for: folder)
    try? FileManager.default.removeItem(at: log)  // left over if the app or the Mac stopped during a chat
    process.executableURL = claude.executable
    process.arguments = claude.allArguments(model: model, prompt: prompt)
    process.environment = ClaudeCode.environment
    process.currentDirectoryURL = folder
    process.standardInput = input; process.standardOutput = output; process.standardError = errors
    // Writing to a Claude Code that has just quit must fail, not end our app.
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try process.run()

    let tail = ErrorTail(errors.fileHandleForReading)
    // The main queue keeps events in order.
    let deliver: @Sendable (ClaudeEvent) -> Void = { [weak self] e in DispatchQueue.main.async { MainActor.assumeIsolated { if let self { handle(self, e) } } } }
    let out = output.fileHandleForReading, running = process
    Thread.detachNewThread {
      var rest = Data()
      while let chunk = out.next() {
        rest.append(chunk)
        while let end = rest.firstIndex(of: 0x0A) {
          for e in ClaudeEvent.read(Data(rest[rest.startIndex..<end])) { deliver(e) }
          rest = Data(rest[rest.index(after: end)...])
        }
      }
      running.waitUntilExit()
      try? FileManager.default.removeItem(at: log)
      deliver(.exited(message: tail.text))
    }
    request(["subtype": "initialize"])
  }

  func say(_ text: String) { write(["type": "user", "message": ["role": "user", "content": text]]) }
  func use(model: String) { request(["subtype": "set_model", "model": model]) }
  /// Ends the answer in progress. Claude Code also cancels the tool call, which reaches the app through the helper.
  func interrupt() { request(["subtype": "interrupt"]) }
  func allow(_ request: String, _ input: [String: Any]) { answer(request, ["behavior": "allow", "updatedInput": input]) }
  func deny(_ request: String, _ why: String) { answer(request, ["behavior": "deny", "message": why]) }

  func end() {
    try? input.fileHandleForWriting.close()
    if process.isRunning { process.terminate() }
    let p = process
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
  }

  /// When the app quits: also waits up to 3 seconds for Claude Code to finish, so its log can be removed.
  func endNow() {
    end()
    let limit = Date().addingTimeInterval(3)
    while process.isRunning, Date() < limit { usleep(20_000) }
    try? FileManager.default.removeItem(at: ClaudeCode.log(for: folder))
  }

  private func request(_ r: [String: Any]) { count += 1; write(["type": "control_request", "request_id": "sidebar-\(count)", "request": r]) }
  private func answer(_ id: String, _ r: [String: Any]) { write(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": r] as [String: Any]]) }
  private func write(_ m: [String: Any]) {
    guard var line = try? JSONSerialization.data(withJSONObject: m) else { return }
    line.append(0x0A)
    let handle = input.fileHandleForWriting
    writer.async { [line] in try? handle.write(contentsOf: line) }
  }
}

/// Keeps the end of what Claude Code says on its error output, in memory only.
private final class ErrorTail: @unchecked Sendable {
  private let lock = NSLock(), done = DispatchSemaphore(value: 0); private var kept = Data()
  init(_ handle: FileHandle) {
    Thread.detachNewThread { [self] in
      while let d = handle.next() { lock.withLock { kept = (kept + d).suffix(2000) } }
      done.signal()
    }
  }
  var text: String {
    _ = done.wait(timeout: .now() + 1)
    return lock.withLock { String(decoding: kept, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
  }
}

private extension FileHandle {
  /// Whatever has arrived, waiting for at least one byte. Nil at the end. (`read(upToCount:)` waits for all of it.)
  func next() -> Data? {
    var buffer = [UInt8](repeating: 0, count: 1 << 16)
    while true {
      let n = Darwin.read(fileDescriptor, &buffer, buffer.count)
      if n > 0 { return Data(buffer[..<n]) }
      if n == 0 || errno != EINTR { return nil }
    }
  }
}
