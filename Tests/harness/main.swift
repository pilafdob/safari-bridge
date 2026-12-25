import AppKit
import WebKit

// Runs the real extension and the real BridgeService together. Usage: harness <project folder> [name filter | n/total]
setvbuf(stdout, nil, _IOLBF, 0)
let root = URL(fileURLWithPath: CommandLine.arguments[1]), filter = CommandLine.arguments.dropFirst(2).first
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
Task { @MainActor in
  let s = Suite(root); await s.runAll()
  print(s.failed.isEmpty ? "PASS \(s.passed) checks" : "FAIL \(s.failed.count) of \(s.passed + s.failed.count) checks:\n  " + s.failed.joined(separator: "\n  "))
  exit(s.failed.isEmpty && s.passed > 0 ? 0 : 1)
}
// Not on the main queue, so it still fires if the main thread is stuck.
DispatchQueue.global().asyncAfter(deadline: .now() + 50) { print("FAIL timed out"); exit(2) }
app.run()
