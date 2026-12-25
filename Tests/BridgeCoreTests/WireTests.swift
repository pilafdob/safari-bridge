import Foundation
import Testing
@testable import BridgeCore

struct WireTests {
  let a: Connection, b: Connection
  init() throws {
    var pair: [Int32] = [0, 0]
    try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    (a, b) = (Connection(pair[0]), Connection(pair[1]))
    a.timeout(5); b.timeout(5)
  }

  @Test(arguments: [0, 1, 4, 255, 65_536, 5_000_000])
  func messagesArriveWhole(size: Int) async throws {
    let message = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    let sender = a
    Thread.detachNewThread { try? sender.write(message); try? sender.write(Data("next".utf8)) }
    #expect(try b.read() == message)
    #expect(try b.read() == Data("next".utf8), "the next message starts in the right place")
  }

  @Test func aCutOffMessageIsAnError() throws {
    let bytes: [UInt8] = [0, 0, 0, 10, 1, 2]
    #expect(Darwin.write(a.fd, bytes, bytes.count) == bytes.count)
    a.end()
    #expect(throws: WireError.closed) { try b.read() }
  }

  @Test func aHugeLengthIsRefusedBeforeReading() throws {
    let bytes: [UInt8] = [255, 255, 255, 255]
    #expect(Darwin.write(a.fd, bytes, 4) == 4)
    #expect(throws: WireError.tooLarge) { try b.read() }
  }

  @Test(arguments: ["", String(repeating: "x", count: 104)])
  func badSocketPathsAreRefused(path: String) {
    #expect(throws: WireError.badPath) { try Connection.address(path) { _, _ in } }
  }

  /// The test program isn't signed by the team, so neither end may accept it.
  @Test func anUnsignedProgramIsRefusedByBothEnds() async throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("sb-\(UUID().uuidString.prefix(8)).sock").path
    defer { unlink(path) }
    let trust = Trust(team: "ABCDE12345")
    let server = try SocketServer(path, trust) { _, _ in Issue.record("the request reached the app"); return Data() }
    #expect(throws: WireError.untrusted) { try Connection.toApp(path, trust) }
    #expect(throws: WireError.untrusted) { try Connection.toApp(path, trust, fromSandbox: true) }
    // Skip the client's own check and talk to the server directly.
    let c = Connection(socket(AF_UNIX, SOCK_STREAM, 0)); c.timeout(5)
    try #require(try Connection.address(path) { connect(c.fd, $0, $1) } == 0)
    try? c.write(Data("{}".utf8))
    #expect(throws: WireError.closed) { try c.read() }
    withExtendedLifetime(server) {}
  }

  /// Only the sidebar's helper counts: a program this one started, also through another one, as Claude Code does.
  @Test(arguments: [("/usr/bin/nc -U \"$0\"; :", true), ("(sleep 0.3; exec /usr/bin/nc -U \"$0\") & exit", false)])
  func onlyProgramsWeStartedAreTheSidebar(script: String, ours: Bool) throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("sb-\(UUID().uuidString.prefix(8)).sock").path
    defer { unlink(path) }
    let listener = Connection(socket(AF_UNIX, SOCK_STREAM, 0)); listener.timeout(5)
    try #require(try Connection.address(path) { bind(listener.fd, $0, $1) } == 0 && listen(listener.fd, 1) == 0)
    let p = Process(), input = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", script, path]; p.standardInput = input
    try p.run(); let fd = accept(listener.fd, nil, nil); try #require(fd >= 0); let c = Connection(fd)
    #expect(Trust.isStartedByUs(c.fd) == ours)
    c.end(); input.fileHandleForWriting.closeFile(); p.waitUntilExit()
  }
}
