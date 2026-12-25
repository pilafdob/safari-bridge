import Foundation
import Security

/// An installed program that can answer in the sidebar.
protocol AssistantProgram: Sendable {
  @MainActor func start(model: String, prompt: String, folder: URL, _ handle: @escaping @MainActor (any AssistantProcess, AssistantEvent) -> Void) throws -> any AssistantProcess
}

/// One running program, which is one chat. Ending it forgets the chat.
@MainActor protocol AssistantProcess: AnyObject {
  func say(_ text: String, _ files: [Attachment])
  func use(model: String)
  /// Ends the answer in progress, and the tool call it's waiting for.
  func interrupt()
  func allow(_ request: String, _ input: [String: Any])
  func deny(_ request: String, _ why: String)
  func end()
  /// When the app quits: also waits up to 3 seconds for the program to finish, so what it wrote can be removed.
  func endNow()
}

enum AssistantProblem: Error, Equatable { case notInstalled, notGenuine }

struct ModelChoice: Equatable, Sendable { var id: String, name: String, about: String }

/// What the program told us, reduced to what the sidebar shows.
enum AssistantEvent: Equatable, Sendable {
  case models([ModelChoice])
  /// `tools` are the tools it could use. Any that isn't ours ends the chat.
  case started(tools: [String], bridgeConnected: Bool)
  case textStarted, text(String), thinking
  case step(id: String, tool: String, input: Data)
  case stepDone(id: String, text: String, isError: Bool, image: Data?)
  case permission(request: String, step: String?, tool: String, input: Data)
  case permissionWithdrawn(request: String)
  case turnEnded(error: String?)
  case exited(message: String)
}

enum Installed {
  /// Whether this file is the named program, unchanged, signed by that company.
  static func isGenuine(_ file: URL, identifier: String, team: String) -> Bool {
    var code: SecStaticCode?, wanted: SecRequirement?
    let rule = "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    return SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess && SecRequirementCreateWithString(rule as CFString, [], &wanted) == errSecSuccess
      && code != nil && wanted != nil && SecStaticCodeCheckValidity(code!, [], wanted) == errSecSuccess
  }

  /// Built from scratch, so an API key or setting in the user's environment can't change who pays or where requests go.
  static func environment(_ more: [String: String] = [:]) -> [String: String] {
    let own = ProcessInfo.processInfo.environment
    var e = ["PATH": "/usr/bin:/bin"]
    for k in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG"] { e[k] = own[k] }
    return e.merging(more) { $1 }
  }
}

/// A program that speaks JSON, one message a line.
@MainActor final class LineProcess {
  private let process = Process(), input = Pipe(), cleanUp: @Sendable () -> Void
  private let writer = DispatchQueue(label: "org.safaribridge.sidebar.write")

  /// `line` and `ended` arrive in order on a thread of their own. `cleanUp` removes what the program leaves behind.
  init(_ executable: URL, _ arguments: [String], _ environment: [String: String], folder: URL, cleanUp: @escaping @Sendable () -> Void,
       line: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable (String) -> Void) throws {
    self.cleanUp = cleanUp
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let output = Pipe(), errors = Pipe()
    process.executableURL = executable; process.arguments = arguments; process.environment = environment
    process.currentDirectoryURL = folder
    process.standardInput = input; process.standardOutput = output; process.standardError = errors
    // Writing to a program that has just quit must fail, not end our app.
    _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    try process.run()

    let tail = ErrorTail(errors.fileHandleForReading), out = output.fileHandleForReading, running = process
    Thread.detachNewThread {
      var rest = Data()
      while let chunk = out.next() {
        rest.append(chunk)
        while let end = rest.firstIndex(of: 0x0A) {
          line(Data(rest[rest.startIndex..<end]))
          rest = Data(rest[rest.index(after: end)...])
        }
      }
      running.waitUntilExit()
      cleanUp()
      ended(tail.text)
    }
  }

  func write(_ m: [String: Any]) {
    guard var line = try? JSONSerialization.data(withJSONObject: m) else { return }
    line.append(0x0A)
    let handle = input.fileHandleForWriting
    writer.async { [line] in try? handle.write(contentsOf: line) }
  }

  func end() {
    try? input.fileHandleForWriting.close()
    if process.isRunning { process.terminate() }
    let p = process
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
  }

  func endNow() {
    end()
    let limit = Date().addingTimeInterval(3)
    while process.isRunning, Date() < limit { usleep(20_000) }
    cleanUp()
  }
}

/// Keeps the end of what a program says on its error output, in memory only.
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
