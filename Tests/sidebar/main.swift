import AppKit
import SwiftUI

// sidebar-test checks <Tests/sidebar>                 everything with a stand-in for Claude Code, no network
// sidebar-test live <Tests/sidebar> <site address>    the user's real Claude Code with a stand-in bridge on the test site
// sidebar-test real <helper> <site address> <folder>  the same in real Safari with the real helper, on screen
// sidebar-test readme <folder> <logo>                 draws the four moments shown in the README
// sidebar-test pictures <folder> <logo>               draws the sidebar to PNG files
// sidebar-test demo <bridge program> [arguments]      opens the sidebar beside the front Safari window

setvbuf(stdout, nil, _IONBF, 0)
let arguments = Array(CommandLine.arguments.dropFirst())
var bad = 0
@MainActor func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> Any = "") {
  print("  \(ok ? "ok" : "FAILED") \(name)" + (ok ? "" : " -> \(String("\(detail())".prefix(500)))")); if !ok { bad += 1; if bad == 8 { print("Too many failures, stopping."); exit(1) } }
}
@MainActor func until(_ seconds: Double = 5, _ done: () -> Bool) async -> Bool {
  let end = Date().addingTimeInterval(seconds)
  while !done() { if Date() > end { return false }; try? await Task.sleep(for: .milliseconds(20)) }
  return true
}
extension SidebarModel {
  var said: String { items.compactMap { if case .claude(let s) = $0.kind { s } else { nil } }.joined(separator: "|") }
  var notices: String { items.compactMap { if case .notice(let s, _) = $0.kind { s } else { nil } }.joined(separator: "|") }
  var steps: [Step] { items.flatMap { item -> [Step] in if case .steps(let s) = item.kind { s } else { [] } } }
  func ask(_ s: String) { draft = s; send() }
}
func temporary() -> URL { FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("org.safaribridge.test.\(UUID().uuidString)") }

let app = NSApplication.shared
var demo: SidebarPanel?
app.setActivationPolicy(.accessory)
Task { @MainActor in
  switch arguments.first {
  case "checks": await checks(arguments[1]); await panelChecks(arguments[1])
  case "live": await live(arguments[1], arguments[2])
  case "real": await real(arguments[1], arguments[2], arguments[3])
  case "pictures": await pictures(arguments[1], logo: arguments[2])
  case "readme": await pictures(arguments[1], logo: arguments[2], readme: true)
  case "demo":
    let bridge = Array(arguments.dropFirst())
    let panel = SidebarPanel(SidebarModel { try ClaudeCode.find(bridge: bridge) }); demo = panel
    panel.model.logo = NSImage(contentsOfFile: "Extension/logo.png")
    let close = panel.model.close; panel.model.close = { close(); panel.model.shutDown(); NSApp.terminate(nil) }
    return panel.show()
  default: print("See the top of main.swift"); exit(2)
  }
  print(bad == 0 ? "PASS sidebar \(arguments[0])" : "FAIL sidebar \(arguments[0])"); exit(bad == 0 ? 0 : 1)
}
app.run()
