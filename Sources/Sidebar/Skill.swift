import Foundation

/// The Cablespan plugin in the user's own Claude Code or Codex. It brings the skill and the tools.
/// The app holds a copy, so the skill always fits the app and nothing is downloaded. Changed only when the user asks for it.
struct Skill: Sendable {
  static let id = "cablespan@cablespan"
  enum Problem: Error { case failed }
  var place: Assistant, program: URL, source: URL
  var environment: [String: String] = [:]  // for tests

  /// Nil if the program isn't here, or isn't its maker's. Takes about a second.
  static func find(_ place: Assistant, _ source: URL) async -> Skill? {
    await Task.detached {
      let program = place == .claude ? try? ClaudeCode.find(bridge: []).executable : try? Codex.find(bridge: []).executable
      return program.map { Skill(place: place, program: $0, source: source) }
    }.value
  }

  /// The installed version, or nil if the user doesn't have it.
  func version() async throws -> String? {
    // Codex's whole list also asks OpenAI's online catalogue, which can hang for minutes.
    Self.version(in: try await run(["plugin", "list", "--json"] + (place == .codex ? ["--marketplace", "cablespan"] : []), 15), place)
  }
  static func version(in json: Data, _ place: Assistant) -> String? {
    let any = try? JSONSerialization.jsonObject(with: json)
    let all = any as? [[String: Any]] ?? (any as? [String: Any])?["installed"] as? [[String: Any]] ?? []
    return all.first { place == .claude ? $0["id"] as? String == id && $0["scope"] as? String == "user" : $0["pluginId"] as? String == id }?["version"] as? String
  }

  /// Installs it, or brings it up to date.
  func install() async throws {
    let old = try await version()
    switch place {
    case .claude:
      _ = try await run(["plugin", "marketplace", "add", source.path], 60)
      _ = try await run(["plugin", "marketplace", "update", "cablespan"], 60)
      _ = try await run(["plugin", old == nil ? "install" : "update", Self.id, "--scope", "user"], 60)
    case .codex:
      _ = try? await run(["plugin", "marketplace", "remove", "cablespan"], 30)  // it refuses a second place with the same name
      _ = try await run(["plugin", "marketplace", "add", source.path], 60)
      _ = try await run(["plugin", "add", Self.id], 60)
    }
    guard try await version() != nil else { throw Problem.failed }
  }

  func remove() async throws {
    _ = try await run(place == .claude ? ["plugin", "uninstall", Self.id, "--scope", "user"] : ["plugin", "remove", Self.id], 60)
    _ = try? await run(["plugin", "marketplace", "remove", "cablespan"], 30)
    guard try await version() == nil else { throw Problem.failed }
  }

  /// Fixed arguments and never a shell. The folder is our empty one, so no project's settings count.
  private func run(_ arguments: [String], _ seconds: Double) async throws -> Data {
    let program = program, more = environment, folder = ClaudeCode.folder.appendingPathExtension("skill")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return try await Task.detached {
      let p = Process(), out = Pipe(), own = ProcessInfo.processInfo.environment
      p.executableURL = program; p.arguments = arguments; p.currentDirectoryURL = folder
      p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin", "DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1", "GIT_TERMINAL_PROMPT": "0"]
        .merging(["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"].compactMap { k in own[k].map { (k, $0) } }) { $1 }.merging(more) { $1 }
      p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
      try p.run()
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if p.isRunning { p.terminate() } }
      let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
      guard p.terminationStatus == 0 else { throw Problem.failed }
      return d
    }.value
  }
}

/// What the settings page shows about the skill, and what its buttons do.
@MainActor final class Skills {
  enum State: Equatable { case checking, missing, none, installed(String), working, failed }
  private(set) var states: [Assistant: State] = [:]
  private let find: @Sendable (Assistant) async -> Skill?
  private var found: [Assistant: Skill] = [:], checked = Date.distantPast, looking: Set<Assistant> = []
  private let pause: Double  // shorter in tests
  init(pause: Double = 10, find: @escaping @Sendable (Assistant) async -> Skill?) { self.find = find; self.pause = pause }

  /// Looks again, at most every ten seconds and never twice at once.
  func look() {
    guard -checked.timeIntervalSinceNow >= pause else { return }
    checked = Date()
    for a in Assistant.allCases { if states[a] == nil { states[a] = .checking }; if looking.insert(a).inserted { Task { await check(a); looking.remove(a) } } }
  }
  private func check(_ a: Assistant) async {
    if found[a] == nil { found[a] = await find(a) }
    let v: State = if let s = found[a] { (try? await s.version()).map { $0.map(State.installed) ?? .none } ?? .failed } else { .missing }
    if states[a] != .working { states[a] = v }
  }

  func change(_ a: Assistant, install: Bool) {
    guard states[a] != .working else { return }
    states[a] = .working
    Task {
      if found[a] == nil { found[a] = await find(a) }
      do {
        guard let s = found[a] else { states[a] = .missing; return }
        if install { try await s.install() } else { try await s.remove() }
        states[a] = try await s.version().map(State.installed) ?? State.none
      } catch { states[a] = .failed }
    }
  }

  /// Where an older skill than `version` is installed.
  func old(than version: String) async -> [Assistant] {
    var old: [Assistant] = []
    for a in Assistant.allCases { await check(a); if case .installed(let v) = states[a], Version.isNewer(version, than: v) { old.append(a) } }
    return old
  }
  /// True if all of them could be updated.
  func update(_ places: [Assistant]) async -> Bool {
    for a in places { change(a, install: true) }
    while places.contains(where: { states[$0] == .working }) { try? await Task.sleep(for: .milliseconds(200)) }
    return places.allSatisfy { states[$0] == .installed(Version.current) }
  }

  var report: [String: Any] {
    Dictionary(uniqueKeysWithValues: Assistant.allCases.map { a in
      let r: [String: String] = switch states[a] ?? .checking {
        case .checking: ["kind": "checking"]
        case .missing: ["kind": "missing"]
        case .none: ["kind": "none"]
        case .working: ["kind": "working"]
        case .failed: ["kind": "failed"]
        case .installed(let v): ["kind": Version.isNewer(Version.current, than: v) ? "old" : "installed", "version": v]
      }
      return (a.rawValue, r)
    })
  }
}
