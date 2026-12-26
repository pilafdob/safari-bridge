import Foundation
import Synchronization

// Stands in for the app, the extension or the helper in Tests/connection.sh. Always uses the test identity, never the real one.
// Usage: peer <team> serve <socket> | peer <team> call|call-unchecked|hangup <socket> <text>
setvbuf(stdout, nil, _IOLBF, 0)
let a = CommandLine.arguments, trust = Trust(team: a[1], base: "org.safaribridge.test"), path = a[3]
switch a[2] {
case "serve":
  let last = Mutex<Session?>(nil)
  let server = try SocketServer(path, trust) { role, data in
    let text = String(decoding: data, as: UTF8.self)
    // Says which process is calling, and whether the one before is still running.
    if text == "session" { let me = Caller.session, before = last.withLock { let b = $0; $0 = me; return b }; return Data("\(me?.pid ?? 0) \(me?.isRunning ?? false) \(before?.isRunning ?? false)".utf8) }
    if text == "wait" { do { try await Task.sleep(for: .seconds(20)) } catch { print("cancelled") } }
    return Data("\(role.rawValue):\(text)".utf8)
  }
  print("ready")
  while readLine() != nil {}  // stops with the test script
  withExtendedLifetime(server) {}
default:
  do {
    let c: Connection
    if a[2] == "call-unchecked" {
      c = Connection(socket(AF_UNIX, SOCK_STREAM, 0))
      guard try Connection.address(path, { connect(c.fd, $0, $1) }) == 0 else { throw WireError.notRunning }
    } else { c = try Connection.toApp(path, trust) }
    try c.write(Data(a[4].utf8))
    if a[2] == "hangup" { usleep(300_000); exit(0) }
    let answer = String(decoding: try c.read(), as: UTF8.self), mine = "\(getpid()) "
    print(a[4] == "session" ? answer.hasPrefix(mine) ? "me " + answer.dropFirst(mine.count) : answer : answer)
  } catch { print("refused: \(error)") }
}
