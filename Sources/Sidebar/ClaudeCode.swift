import Foundation

/// The user's own installed Claude Code. We start it as published and never read or keep its sign-in.
struct ClaudeCode: AssistantProgram {
  var executable: URL
  var arguments: [String] = []  // before our own, for tests
  /// The program that offers the Safari tools, normally our signed helper.
  var bridge: [String]

  static let server = "safari"
  static var toolPrefix: String { "mcp__\(server)__" }

  /// Finds Claude Code and confirms Anthropic signed it. Takes about a second, so call it off the main thread.
  static func find(bridge: [String]) throws(AssistantProblem) -> ClaudeCode {
    let places = [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    guard let path = places.first(where: FileManager.default.isExecutableFile) else { throw .notInstalled }
    let real = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    guard isGenuine(real) else { throw .notGenuine }
    return ClaudeCode(executable: real, bridge: bridge)
  }

  static func isGenuine(_ file: URL) -> Bool { Installed.isGenuine(file, identifier: "com.anthropic.claude-code", team: "Q6L2SF6YDW") }

  func start(model: String, prompt: String, folder: URL, _ handle: @escaping @MainActor (any AssistantProcess, AssistantEvent) -> Void) throws -> any AssistantProcess {
    try ClaudeProcess(self, model: model, prompt: prompt, folder: folder, handle)
  }

  /// An empty folder of our own. Always the same one, so what Claude Code logs about it can be found and removed.
  static var folder: URL { FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("org.safaribridge.sidebar") }

  /// Claude Code's connection log for our folder. It holds the text of failed tool calls, so it's removed after each chat.
  static func log(for folder: URL) -> URL {
    let real = (try? folder.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath) ?? folder.path
    let name = String(real.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/claude-cli-nodejs/\(name)")
  }

  func allArguments(model: String, prompt: String) -> [String] {
    let servers: [String: Any] = ["mcpServers": [Self.server: ["command": bridge[0], "args": Array(bridge.dropFirst())] as [String: Any]]]
    let config = String(decoding: (try? JSONSerialization.data(withJSONObject: servers, options: .withoutEscapingSlashes)) ?? Data(), as: UTF8.self)
    return arguments + [
      "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
      "--no-session-persistence",                          // nothing is saved to ~/.claude/projects
      "--tools", "", "--strict-mcp-config", "--mcp-config", config,  // our Safari tools and nothing else
      "--setting-sources", "", "--disable-slash-commands", "--no-chrome",
      "--permission-mode", "manual", "--permission-prompt-tool", "stdio",  // every tool call is put to us first
      "--model", model, "--system-prompt", prompt,
    ]
  }

  static var environment: [String: String] {
    var e = ["MAX_MCP_OUTPUT_TOKENS": "200000"]
    for k in ["CLAUDE_CODE_SKIP_PROMPT_HISTORY", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "DISABLE_TELEMETRY", "DISABLE_ERROR_REPORTING",
              "CLAUDE_CODE_DISABLE_AUTO_MEMORY", "CLAUDE_CODE_DISABLE_CLAUDE_MDS", "CLAUDE_CODE_DISABLE_ARTIFACT"] { e[k] = "1" }
    return Installed.environment(e)
  }
}
