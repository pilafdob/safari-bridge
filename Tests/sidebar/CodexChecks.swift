import AppKit
import PDFKit

/// Codex with a stand-in. What both have in common is checked with Claude's.
@MainActor func codexChecks(_ here: String) async {
  let folder = temporary(), suite = "org.safaribridge.test.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
  defer { try? FileManager.default.removeItem(at: folder); defaults.removePersistentDomain(forName: suite) }
  func codex(_ mode: String) -> Codex { Codex(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-I", here + "/fake-codex.py", mode], bridge: ["/bin/helper", "--sidebar"]) }
  func fresh(_ mode: String = "normal") -> SidebarModel {
    let fake = codex(mode), claude = ClaudeCode(executable: URL(fileURLWithPath: "/usr/bin/python3"), arguments: ["-I", here + "/fake-claude.py"], bridge: ["/bin/helper"])
    let m = SidebarModel(.codex, find: { $0 == .codex ? fake as any AssistantProgram : claude }, folder: folder, defaults: defaults); m.buttonDelay = .milliseconds(100); m.stopPatience = .seconds(1); m.prepare(); return m
  }
  func ask(_ m: SidebarModel, _ s: String) async { m.newChat(); m.ask(s); _ = await until { m.state == .idle } }

  var m = fresh()
  check("Codex lists its models", await until { m.models.map(\.name) == ["Default", "Big", "Small"] }, m.models)
  m.ask("hello"); _ = await until { m.said == "Hel" }; check("its answer arrives in pieces", m.said == "Hel", m.said); _ = await until { m.state == .idle }
  check("and completes, skipping unknown output", m.said == "Hello **you**" && m.notices.isEmpty, m.items)
  m.ask("whole"); _ = await until { m.state == .idle }; check("an answer that comes in one piece shows once", m.said.hasSuffix("|all at once"), m.said)

  await ask(m, "env")
  let r = (try? JSONSerialization.jsonObject(with: Data(m.said.utf8))) as? [String: Any], env = r?["env"] as? [String: String] ?? [:], args = r?["args"] as? [String] ?? [], start = r?["start"] as? [String: Any] ?? [:]
  let servers = (start["config"] as? [String: Any])?["mcp_servers"] as? [String: [String: Any]] ?? [:]
  check("its chat is never saved, has no shell and asks us about every tool", start["ephemeral"] as? Bool == true && (start["environments"] as? [Any])?.isEmpty == true && start["sandbox"] as? String == "read-only" && start["approvalsReviewer"] as? String == "user" && servers[Codex.server]?["default_tools_approval_mode"] as? String == "prompt", start)
  check("other servers stay off", servers.count == 2 && servers["mine"]?["enabled"] as? Bool == false, servers)
  check("its own tools are off", ["features.shell_tool=false", "features.apps=false", "features.hooks=false", "features.plugins=false", "features.memories=false", "features.computer_use=false", "web_search=\"disabled\"", "analytics.enabled=false"].allSatisfy(args.contains), args)
  check("it gets a home of its own and nothing else from the user's environment", env["CODEX_HOME"] == folder.path + "/codex" && env["TEST_SECRET"] == nil && !env.keys.contains { $0.hasPrefix("OPENAI") }, env.keys.sorted())
  check("with only the sign-in in it", (r?["home"] as? [String] ?? ["?"]).allSatisfy { $0.hasPrefix("auth.") }, r?["home"] as Any)

  await ask(m, "linger"); m.newChat(); _ = await until { !m.models.isEmpty }; try? await Task.sleep(for: .milliseconds(300))
  let mark = Codex.home(in: folder).appendingPathComponent("mark"); try? Data().write(to: mark); try? await Task.sleep(for: .milliseconds(1300))
  check("an ended chat that closes late leaves the next chat's home alone", FileManager.default.fileExists(atPath: mark.path))
  m.newChat(); check("and the next chat's own end empties it", await until { !FileManager.default.fileExists(atPath: mark.path) })

  await ask(m, "model"); check("Default is Codex's own choice", m.said == "[\"big\", null]", m.said)
  m.choose(model: "small"); m.ask("model"); _ = await until { m.state == .idle }; check("another model works mid-chat, with its own effort", m.said.hasSuffix("[\"small\", \"low\"]"), m.said)
  check("each assistant remembers its own model", defaults.string(forKey: "sidebarModel.codex") == "small" && defaults.string(forKey: "sidebarModel") == nil); m.choose(model: "default")

  await ask(m, "read"); check("reading needs no question", m.said == "accept" && m.steps.map(\.title) == ["Read page text"] && m.steps[0].state == .done, m.items)
  m.newChat(); m.ask("act"); _ = await until { m.answerable }
  check("acting asks first and marks the step", m.questions.first?.step.title == "Open https://example.com/?a=1" && m.steps.count == 1 && m.steps[0].state == .waiting, m.items)
  m.answer(.deny); _ = await until { m.state == .idle }; check("Deny refuses", m.said == "decline" && m.steps[0].state == .failed && m.steps[0].detail == "You didn't allow this.", m.items)
  m.ask("act"); _ = await until { m.answerable }; m.answer(.once); _ = await until { m.state == .idle }; check("Allow once allows", m.said.hasSuffix("accept"), m.said)
  m.mode = .act
  for (s, a) in [("other server", "decline"), ("form", "decline"), ("shell ask", "decline"), ("question", "error")] { await ask(m, s); check("even then, refuses: \(s)", m.said == a && m.questions.isEmpty, m.items) }
  for s in ["commandExecution", "fileChange", "webSearch", "somethingNew", "hook"] { await ask(m, s); check("closes on \(s)", m.notices.contains("doesn't allow"), m.items) }
  m.mode = .ask

  m.newChat(); m.ask("ask then stop"); _ = await until { !m.questions.isEmpty }; m.stop(); _ = await until { m.state == .idle }
  check("Stop refuses what's waiting and what comes after", m.questions.isEmpty && m.notices == "Stopped." && !m.steps.contains { $0.state == .done }, m.items)
  m.newChat(); m.ask("long"); _ = await until { m.said == "a" }; m.stop(); _ = await until { m.state == .idle }; check("Stop ends a long answer", m.notices == "Stopped.", m.notices)
  m.ask("hello"); _ = await until { m.state == .idle }; check("and the chat goes on", m.said.hasSuffix("Hello **you**"), m.items)
  await ask(m, "limit"); check("says when the usage limit is reached, and until when", m.notices.contains("usage limit is reached. It resets"), m.notices)
  await ask(m, "expired"); check("says how to sign in again", m.notices.contains("codex login"), m.notices)
  m.newChat(); m.ask("crash"); _ = await until { !m.notices.isEmpty }; check("says when Codex ends, in plain letters", m.notices.contains("Codex ended") && m.notices.contains("ERROR something broke"), m.notices)

  let page = PDFDocument(), drawn = PDFView(); _ = drawn; page.insert(PDFPage(image: NSImage(size: NSSize(width: 100, height: 100), flipped: false) { NSColor.red.setFill(); $0.fill(); return true })!, at: 0)
  m.newChat(); m.show([try! Attachment(name: "scan.pdf", data: page.dataRepresentation()!), try! Attachment(name: "b.txt", data: Data("heron".utf8))]); m.ask("use it"); _ = await until { m.state == .idle }
  check("gets a scanned PDF as a picture, and texts as text", m.said.contains("It's scanned") && m.said.contains("data:image/jpeg;base64,") && m.said.contains("Its text:\\nheron") && m.said.hasSuffix("\"use it\"]"), m.said)
  check("an upload shows the file's own name", m.steps.last?.title == "Upload scan.pdf", m.steps.map(\.title))

  let before = m; m.choose(assistant: .claude); check("switching starts an empty chat", m.items.isEmpty && m.sent.isEmpty); m.ask("hello"); _ = await until { m.state == .idle }
  check("which Claude answers", m.said == "Hello **you**" && m.models.count == 2, m.models); before.shutDown()

  for mode in ["reviewer", "never", "sandbox", "server"] { m = fresh(mode); check("doesn't start with someone else's rules: \(mode)", await until { m.notices.contains("doesn't allow") }, m.items); m.shutDown() }
  m = fresh("noconfig"); check("or without knowing them", await until { m.notices.contains("bad config") }, m.items); m.shutDown()
  m = fresh("nobridge"); check("says when Codex can't reach Safari", await until { m.notices.contains("Codex can't reach") }, m.items); m.shutDown()
  m = fresh("signedout"); _ = await until { m.models.count > 0 }; m.ask("hello"); _ = await until { m.state == .idle }; check("says how to sign in", m.notices.contains("codex login"), m.items); m.shutDown()
  m = SidebarModel(.codex, find: { _ in throw AssistantProblem.notInstalled }, folder: folder, defaults: defaults); m.ask("hello"); _ = await until { m.state == .idle }
  check("says when Codex is missing", m.notices.contains("Codex isn't installed") && m.notices.contains("openai.com/codex"), m.notices)

  // The sign-in is linked, never copied or removed.
  let user = folder.appendingPathComponent("user"), home = folder.appendingPathComponent("home"), sign = user.appendingPathComponent("auth.json")
  try! FileManager.default.createDirectory(at: user, withIntermediateDirectories: true); try! Data("mine".utf8).write(to: sign); try! Data("rules".utf8).write(to: user.appendingPathComponent("AGENTS.md"))
  try! Codex.prepare(home, from: user); let inside = try! FileManager.default.contentsOfDirectory(atPath: home.path)
  check("only a link to the sign-in goes into Codex's home", inside == ["auth.json"] && (try? FileManager.default.destinationOfSymbolicLink(atPath: home.path + "/auth.json")) == sign.path, inside)
  try! Data("log".utf8).write(to: home.appendingPathComponent("logs.sqlite")); Codex.clear(home)
  check("which is emptied, and the user's sign-in stays", (try? FileManager.default.contentsOfDirectory(atPath: home.path)) == [] && (try? String(contentsOf: sign, encoding: .utf8)) == "mine")
  try! Data("only one".utf8).write(to: home.appendingPathComponent("auth.json")); Codex.clear(home); check("a sign-in that is no link is never deleted", FileManager.default.fileExists(atPath: home.path + "/auth.json"))
  check("a program OpenAI didn't sign is refused", !Codex.isGenuine(URL(fileURLWithPath: "/usr/bin/python3")))
  let npm = folder.appendingPathComponent("lib/codex/bin/codex.js"); try! FileManager.default.createDirectory(at: npm.deletingLastPathComponent(), withIntermediateDirectories: true); try! Data().write(to: npm)
  check("finds the real program behind npm's script", Codex.programs(npm.path).map(\.path) == ["codex/node_modules/@openai/codex-darwin-arm64", "codex-darwin-arm64"].map { folder.path + "/lib/\($0)/vendor/aarch64-apple-darwin/bin/codex" }, Codex.programs(npm.path))
}
