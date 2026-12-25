import Foundation
import Synchronization

// MCP server over stdin and stdout. Passes tool calls to the Safari Bridge app, which decides everything.

let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
/// Only decides which tools are listed. The app finds out for itself who is calling.
let isSidebar = CommandLine.arguments.contains("--sidebar")
/// Codex and ChatGPT say who they are when they connect. The user sees that name in questions; it changes nothing else.
var isCodex = CommandLine.arguments.contains("--codex")
let output = Mutex(FileHandle.standardOutput)
/// Calls in progress by request ID. Hanging up cancels the call in the app.
let running = Mutex<[String: Connection]>([:])

func send(_ message: [String: Any]) {
  guard var line = try? JSONSerialization.data(withJSONObject: message.merging(["jsonrpc": "2.0"]) { a, _ in a }, options: .withoutEscapingSlashes) else { return }
  line.append(0x0A)
  output.withLock { try? $0.write(contentsOf: line) }
}
func reply(_ id: Any, _ result: [String: Any]) { send(["id": id, "result": result]) }
func fail(_ id: Any, _ code: Int, _ message: String) { send(["id": id, "error": ["code": code, "message": message] as [String: Any]]) }
func key(_ id: Any) -> String { id is String ? "s\(id)" : "n\(id)" }

/// The app this helper is packed inside.
let appBundle: URL? = {
  guard var u = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
  for _ in 0..<3 { u.deleteLastPathComponent() }
  return u.pathExtension == "app" ? u : nil
}()

/// After an update the app no longer trusts this program, because its file was replaced. The new one then takes over
/// Claude's connection, so the user doesn't have to restart Claude.
struct Successor {
  private static let path = Bundle.main.executableURL?.resolvingSymlinksInPath().path
  private static func file() -> UInt64? { path.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.systemFileNumber] as? NSNumber }?.uint64Value }
  private static let first = file()
  private let process = Process(), input = Pipe()

  static func remember() { _ = first }
  /// Nil while this program is still the installed one.
  init?(isCodex: Bool) {
    guard let path = Self.path, let now = Self.file(), now != Self.first, FileManager.default.isExecutableFile(atPath: path) else { return nil }
    process.executableURL = URL(fileURLWithPath: path); process.arguments = CommandLine.arguments.dropFirst().filter { $0 != "--codex" } + (isCodex ? ["--codex"] : []); process.standardInput = input  // output goes straight to Claude
    guard (try? process.run()) != nil else { return nil }
  }
  func pass(_ line: String) { try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8)) }
  func finish() { try? input.fileHandleForWriting.close(); process.waitUntilExit() }
}

/// Connects to the app, opening it first if it isn't running.
func connectToApp() throws -> Connection {
  guard let trust = Trust.own, let path = trust.socketPath else { throw WireError.untrusted }
  do { return try Connection.toApp(path, trust) } catch WireError.notRunning {}
  guard let appBundle else { throw WireError.notRunning }
  let open = Process()
  open.executableURL = URL(fileURLWithPath: "/usr/bin/open"); open.arguments = ["-g", appBundle.path, "--args", "--background"]
  open.standardOutput = FileHandle.nullDevice; open.standardError = FileHandle.nullDevice
  try open.run(); open.waitUntilExit()
  for _ in 0..<50 {
    do { return try Connection.toApp(path, trust) } catch WireError.notRunning { usleep(200_000) }
  }
  throw WireError.notRunning
}

/// Runs one tool call and returns the MCP result.
func callTool(_ request: Data, _ key: String) -> [String: Any] {
  let text: String, isError: Bool; var image: String?
  do {
    let app = try connectToApp()
    running.withLock { $0[key] = app }
    defer { running.withLock { $0[key] = nil } }
    try app.write(request)
    let r = try JSONSerialization.jsonObject(with: app.read()) as? [String: Any]
    image = r?["image"] as? String
    (text, isError) = (r?["text"] as? String ?? "The \(Product.name) app gave no answer.", r?["isError"] as? Bool ?? true)
  } catch WireError.notRunning { (text, isError) = ("The \(Product.name) app isn't running and couldn't be opened. Ask the user to open it.", true) }
  catch WireError.untrusted { (text, isError) = ("The \(Product.name) app's signature couldn't be confirmed, so nothing was sent to it. If it was just updated, ask the user to quit and reopen it.", true) }
  catch { (text, isError) = ("The connection to the \(Product.name) app was lost. Use tabs_context to see where things are.", true) }
  let picture = image.map { [["type": "image", "data": $0, "mimeType": "image/jpeg"]] } ?? []
  return ["content": [["type": "text", "text": text]] + picture, "isError": isError]
}

signal(SIGPIPE, SIG_IGN)
Successor.remember()
var successor: Successor?
while let line = readLine() {
  if successor == nil { successor = Successor(isCodex: isCodex) }
  if let successor { successor.pass(line); continue }
  if line.allSatisfy(\.isWhitespace) { continue }
  guard let any = try? JSONSerialization.jsonObject(with: Data(line.utf8)) else { fail(NSNull(), -32700, "Not valid JSON."); continue }
  guard let m = any as? [String: Any], let method = m["method"] as? String else {
    if (any as? [String: Any])?["id"] == nil { fail(NSNull(), -32600, "Not a valid request.") }
    continue
  }
  let params = m["params"] as? [String: Any] ?? [:]
  guard let id = m["id"], id is String || id is NSNumber else {
    // Not on `running` yet means the call hasn't reached the app; it then finishes and Claude ignores the answer.
    if method == "notifications/cancelled", let id = params["requestId"] { running.withLock { $0[key(id)] }?.end() }
    continue
  }
  switch method {
  case "initialize":
    let client = ((params["clientInfo"] as? [String: Any])?["name"] as? String ?? "").lowercased()
    if ["codex", "chatgpt", "openai"].contains(where: client.contains) { isCodex = true }
    let asked = params["protocolVersion"] as? String ?? ""
    reply(id, ["protocolVersion": versions.contains(asked) ? asked : versions[0], "capabilities": ["tools": [String: Any]()],
               "serverInfo": ["name": Product.name.lowercased().replacingOccurrences(of: " ", with: "-"), "version": Version.current],
               "instructions": Tools.guide])
  case "ping": reply(id, [:])
  case "tools/list": reply(id, ["tools": isSidebar ? Tools.sidebarList : Tools.list])
  case "tools/call":
    guard let tool = params["name"] as? String, Tools.sidebarList.contains(where: { $0["name"] as? String == tool }) else { fail(id, -32602, "Unknown tool."); continue }
    guard let request = try? JSONSerialization.data(withJSONObject: ["tool": tool, "client": isCodex ? "codex" : "claude", "args": params["arguments"] as? [String: Any] ?? [:]]),
          let idData = try? JSONSerialization.data(withJSONObject: id, options: .fragmentsAllowed) else { fail(id, -32603, "Couldn't read the request."); continue }
    let k = key(id)
    // Each call waits on its own thread, so several can run at once.
    Thread.detachNewThread {
      let result = callTool(request, k)
      reply((try? JSONSerialization.jsonObject(with: idData, options: .fragmentsAllowed)) ?? NSNull(), result)
    }
  default: fail(id, -32601, "Unknown method.")
  }
}
successor?.finish()
