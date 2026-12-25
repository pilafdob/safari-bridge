import Foundation

/// Installs, updates and removes the skill with the real Claude Code and Codex, in throwaway folders of theirs. Asks no model.
@MainActor func skillChecks(_ here: String) async {
  let folder = temporary(), files = FileManager.default; defer { try? files.removeItem(at: folder) }
  let source = folder.appendingPathComponent("Skill"), manifest = source.appendingPathComponent("plugin/.claude-plugin/plugin.json")
  try! files.createDirectory(at: source, withIntermediateDirectories: true)
  for f in ["plugin", ".claude-plugin"] { try! files.copyItem(at: URL(fileURLWithPath: here + "/../../" + f), to: source.appendingPathComponent(f)) }
  func set(_ v: String) { try! Data(contentsOf: manifest).write(to: manifest); let s = try! String(contentsOf: manifest, encoding: .utf8).replacing(/"version": "[^"]*"/, with: "\"version\": \"\(v)\""); try! Data(s.utf8).write(to: manifest) }
  let homes = Dictionary(uniqueKeysWithValues: Assistant.allCases.map { ($0, folder.appendingPathComponent($0.rawValue)) })
  for h in homes.values { try! files.createDirectory(at: h, withIntermediateDirectories: true) }
  let skills = Skills { a in var s = await Skill.find(a, source); s?.environment = [a == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME": homes[a]!.path]; return s }
  func all(_ s: Skills.State) -> Bool { Assistant.allCases.allSatisfy { skills.states[$0] == s || skills.states[$0] == .missing } }
  func press(_ on: Bool) async { for a in Assistant.allCases where skills.states[a] != .missing { skills.change(a, install: on) }; _ = await until(60) { !skills.states.values.contains(.working) } }

  skills.look(); _ = await until(20) { !skills.states.values.contains(.checking) }
  for a in Assistant.allCases where skills.states[a] == .missing { print("  SKIPPED \(a.program): not on this Mac") }
  check("the skill isn't installed at first", all(.none), skills.states)
  set("0.0.1"); await press(true); check("installs it", all(.installed("0.0.1")), skills.states)
  let old = await skills.old(than: Version.current); check("notices an older one", old.count == skills.states.values.filter { $0 != .missing }.count, old)
  set(Version.current); let done = await skills.update(old); check("updates it", done && all(.installed(Version.current)), skills.states)
  check("the app's copy stays as it was", (try? files.subpathsOfDirectory(atPath: source.path).count) == ["plugin", ".claude-plugin"].reduce(2) { $0 + (try! files.subpathsOfDirectory(atPath: here + "/../../" + $1).count) })
  await press(false); check("removes it", all(.none), skills.states)
}

/// Codex's whole plugin list can hang on OpenAI's online catalogue. This stand-in hangs too, unless it's asked about our own marketplace only.
@MainActor func skillLookChecks() async {
  let folder = temporary(), program = folder.appendingPathComponent("codex"), calls = folder.appendingPathComponent("calls"); defer { try? FileManager.default.removeItem(at: folder) }
  try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  try! Data(#"""
    #!/bin/sh
    echo call >> "$CALLS"
    case "$*" in *"--marketplace cablespan"*) sleep 0.3;; *) exec sleep 20;; esac
    echo '{"installed":[{"pluginId":"cablespan@cablespan","version":"9.8.7"}]}'
    """#.utf8).write(to: program)
  try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
  let skills = Skills(pause: 0) { a in a == .claude ? nil : Skill(place: a, program: program, source: folder, environment: ["CALLS": calls.path]) }
  for _ in 0..<5 { skills.look() }
  check("finds the skill without Codex's online catalogue", await until(5) { skills.states[.codex] == .installed("9.8.7") }, skills.states)
  check("looks once at a time", (try? String(contentsOf: calls, encoding: .utf8)) == "call\n")
}

/// Installs the installed app's copy into the user's own Claude Code and Codex. Only run it when the user asked for that.
@MainActor func skillInstall() async {
  let source = URL(fileURLWithPath: "/Applications/Cablespan.app/Contents/Resources/Skill"), skills = Skills { await Skill.find($0, source) }
  skills.look(); _ = await until(30) { !skills.states.values.contains(.checking) }; print("  before: \(skills.states)")
  for a in Assistant.allCases where skills.states[a] != .missing { skills.change(a, install: true) }
  _ = await until(90) { !skills.states.values.contains(.working) }; print("  after: \(skills.states)")
  check("installed everywhere", skills.states.values.allSatisfy { $0 == .installed(Version.current) || $0 == .missing })
}
