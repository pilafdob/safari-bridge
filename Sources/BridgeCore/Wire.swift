import Foundation
import Synchronization

enum WireError: Error, Equatable { case notRunning, untrusted, closed, tooLarge, badPath, system(Int32) }

/// One Unix socket connection. Each message is a 4-byte length followed by that many bytes.
final class Connection: Sendable {
  static let limit = 32 << 20
  let fd: Int32
  init(_ fd: Int32) {
    self.fd = fd
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
  }
  deinit { Darwin.close(fd) }

  /// Ends the connection. Any read or write in progress stops waiting.
  func end() { shutdown(fd, SHUT_RDWR) }

  func timeout(_ seconds: Int) {
    var t = timeval(tv_sec: seconds, tv_usec: 0)
    for option in [SO_RCVTIMEO, SO_SNDTIMEO] { setsockopt(fd, SOL_SOCKET, option, &t, socklen_t(MemoryLayout<timeval>.size)) }
  }

  func write(_ message: Data) throws {
    guard message.count <= Self.limit else { throw WireError.tooLarge }
    var length = UInt32(message.count).bigEndian
    let all = Data(bytes: &length, count: 4) + message
    try all.withUnsafeBytes { bytes in
      var sent = 0
      while sent < bytes.count {
        let n = Darwin.write(fd, bytes.baseAddress! + sent, bytes.count - sent)
        if n > 0 { sent += n } else if n == 0 || errno != EINTR { throw WireError.closed }
      }
    }
  }

  func read() throws -> Data {
    let length = try exactly(4).reduce(0) { $0 << 8 | Int($1) }
    guard length <= Self.limit else { throw WireError.tooLarge }
    return try exactly(length)
  }

  private func exactly(_ count: Int) throws -> Data {
    var data = Data(count: count), got = 0
    try data.withUnsafeMutableBytes { bytes in
      while got < count {
        let n = Darwin.read(fd, bytes.baseAddress! + got, count - got)
        if n > 0 { got += n } else if n == 0 || errno != EINTR { throw WireError.closed }
      }
    }
    return data
  }

  static func address<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) throws -> T {
    var a = sockaddr_un()
    let bytes = Array(path.utf8)
    guard !bytes.isEmpty, bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { throw WireError.badPath }
    a.sun_family = sa_family_t(AF_UNIX)
    a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
  }

  /// Connects to the app. Nothing is sent until its signature has been checked.
  static func toApp(_ path: String, _ trust: Trust, fromSandbox: Bool = false) throws -> Connection {
    let c = Connection(socket(AF_UNIX, SOCK_STREAM, 0))
    guard c.fd >= 0 else { throw WireError.system(errno) }
    guard try address(path, { connect(c.fd, $0, $1) }) == 0 else {
      throw [ENOENT, ECONNREFUSED].contains(errno) ? WireError.notRunning : WireError.system(errno)
    }
    guard fromSandbox ? trust.isAppAccordingToKernel(c.fd) : trust.role(of: c.fd) == .app else { throw WireError.untrusted }
    return c
  }
}

/// Whether the call being handled came from the app's own sidebar. Set only by `SocketServer`, from the caller's process.
enum Caller {
  @TaskLocal static var isSidebar = false
  /// The session asking. Set only by `SocketServer`, from the caller's process. It decides which of Claude's tabs are its own.
  @TaskLocal static var session: Session?
  /// What the client calls itself. Used for the words the user sees and never for what is allowed.
  @TaskLocal static var client: String?
}

/// The app's end. Each connection carries one request and its answer. Hanging up early cancels the request.
final class SocketServer: Sendable {
  typealias Handler = @Sendable (Role, Data) async -> Data
  private let listener: Connection
  private let open = Mutex(0)

  /// Throws EADDRINUSE if another copy of the app is already answering.
  init(_ path: String, _ trust: Trust, _ handler: @escaping Handler) throws {
    let probe = Connection(socket(AF_UNIX, SOCK_STREAM, 0))
    if try Connection.address(path, { connect(probe.fd, $0, $1) }) == 0 { throw WireError.system(EADDRINUSE) }
    unlink(path)
    listener = Connection(socket(AF_UNIX, SOCK_STREAM, 0))
    guard try Connection.address(path, { bind(listener.fd, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(listener.fd, 32) == 0 else { throw WireError.system(errno) }
    // Blocking socket calls get threads of their own, so they never hold up Swift's shared thread pool.
    Thread.detachNewThread { [self] in
      while true {
        let fd = accept(listener.fd, nil, nil)
        if fd < 0 { if [EINTR, ECONNABORTED].contains(errno) { continue }; if errno == EMFILE { sleep(1); continue }; return }
        let c = Connection(fd)
        guard open.withLock({ if $0 < 64 { $0 += 1; return true }; return false }) else { continue }
        Thread.detachNewThread { [self] in Self.serve(c, trust, handler); open.withLock { $0 -= 1 } }
      }
    }
  }

  private static func serve(_ c: Connection, _ trust: Trust, _ handler: @escaping Handler) {
    guard let role = trust.role(of: c.fd), role != .app else { return }
    c.timeout(10)
    guard let request = try? c.read() else { return }
    c.timeout(0)
    let sidebar = role == .helper && Trust.isStartedByUs(c.fd)
    let session = role == .helper ? Session(c.fd) : nil
    let work = Task {
      let answer = await Caller.$session.withValue(session) { await Caller.$isSidebar.withValue(sidebar) { await handler(role, request) } }
      try? c.write(answer)
      c.end()
    }
    _ = try? c.read()  // returns when either side hangs up
    work.cancel()
  }
}
