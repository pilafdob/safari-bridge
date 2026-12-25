import Foundation

extension AssistantEvent {
  /// Reads one line of output. Anything unknown is skipped, so a newer Claude Code doesn't break the chat.
  static func claude(_ line: Data) -> [AssistantEvent] {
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

/// One running Claude Code.
@MainActor final class ClaudeProcess: AssistantProcess {
  private var lines: LineProcess!, count = 0

  init(_ claude: ClaudeCode, model: String, prompt: String, folder: URL, _ handle: @escaping @MainActor (any AssistantProcess, AssistantEvent) -> Void) throws {
    // The main queue keeps events in order.
    let deliver: @Sendable (AssistantEvent) -> Void = { [weak self] e in DispatchQueue.main.async { MainActor.assumeIsolated { if let self { handle(self, e) } } } }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])  // the log's name depends on it
    let log = ClaudeCode.log(for: folder)
    try? FileManager.default.removeItem(at: log)  // left over if the app or the Mac stopped during a chat
    lines = try LineProcess(claude.executable, claude.allArguments(model: model, prompt: prompt), ClaudeCode.environment, folder: folder, cleanUp: { try? FileManager.default.removeItem(at: log) },
                            line: { AssistantEvent.claude($0).forEach(deliver) }, ended: { deliver(.exited(message: $0)) })
    request(["subtype": "initialize"])
  }

  func say(_ text: String, _ files: [Attachment]) {
    let content: Any = files.isEmpty ? text : files.flatMap(\.blocks) + [["type": "text", "text": text]]
    lines.write(["type": "user", "message": ["role": "user", "content": content] as [String: Any]])
  }
  func use(model: String) { request(["subtype": "set_model", "model": model]) }
  func interrupt() { request(["subtype": "interrupt"]) }
  func allow(_ request: String, _ input: [String: Any]) { answer(request, ["behavior": "allow", "updatedInput": input]) }
  func deny(_ request: String, _ why: String) { answer(request, ["behavior": "deny", "message": why]) }
  func end() { lines.end() }
  func endNow() { lines.endNow() }

  private func request(_ r: [String: Any]) { count += 1; lines.write(["type": "control_request", "request_id": "sidebar-\(count)", "request": r]) }
  private func answer(_ id: String, _ r: [String: Any]) { lines.write(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": r] as [String: Any]]) }
}
