/// Who answers in the sidebar. The user chooses in the settings, and each one runs the user's own program and sign-in.
enum Assistant: String, Codable, CaseIterable, Sendable {
  case claude, codex
  var name: String { self == .claude ? "Claude" : "Codex" }
  /// The program it needs on this Mac.
  var program: String { self == .claude ? "Claude Code" : "Codex" }
  /// Where its skill goes. ChatGPT's app and Codex share one folder.
  var place: String { self == .claude ? "Claude Code" : "ChatGPT and Codex" }
  var maker: String { self == .claude ? "Anthropic" : "OpenAI" }
}
