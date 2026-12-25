import AppKit
import SafariServices
let ext = Bundle.main.bundleIdentifier! + ".Extension"
let args = Array(CommandLine.arguments.dropFirst())
let app = NSApplication.shared
var helper: Helper?
func done(_ s: String, _ c: Int32 = 0) -> Never { print(s); fflush(stdout); exit(c) }
switch args.first {
case "state":
  SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: ext) { s, e in done("enabled=\(s?.isEnabled as Any) error=\(e as Any)") }
case "prefs":
  SFSafariApplication.showPreferencesForExtension(withIdentifier: ext) { e in done("error=\(e as Any)") }
case "send":
  var info: [String: Any] = ["cmd": args[1], "id": args[2]]
  if args.count > 3 { info["windowId"] = Int(args[3])! }
  SFSafariApplication.dispatchMessage(withName: "cmd", toExtensionWithIdentifier: ext, userInfo: info) { e in done("dispatch error=\(e as Any)") }
case "collect":  // print and remove replies; images go to the given path
  let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bundle.main.object(forInfoDictionaryKey: "BridgeGroup") as! String)!
  for f in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
    guard var o = try? JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any] else { continue }
    if let i = (o.removeValue(forKey: "image") as? String)?.split(separator: ",").last { try? Data(base64Encoded: String(i))?.write(to: URL(fileURLWithPath: args[1])) }
    o["storedAt"] = Int(f.lastPathComponent.split(separator: "-")[0])
    print(String(data: try! JSONSerialization.data(withJSONObject: o, options: .sortedKeys), encoding: .utf8)!)
    try? FileManager.default.removeItem(at: f)
  }
  done("")
case "serve":  // stays running: stdin "cmd id [windowId]", stdout one JSON line per reply
  let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Bundle.main.object(forInfoDictionaryKey: "BridgeGroup") as! String)!
  func say(_ o: [String: Any]) { print(String(data: try! JSONSerialization.data(withJSONObject: o, options: .sortedKeys), encoding: .utf8)!); fflush(stdout) }
  Thread.detachNewThread {
    while let l = readLine() {
      let a = l.split(separator: " ").map(String.init)
      if a[0] == "cover" { DispatchQueue.main.async {  // hide everything behind an opaque window for 6 s
        let ws = NSScreen.screens.map { s in let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
          w.isReleasedWhenClosed = false; w.backgroundColor = .darkGray; w.level = .floating; w.collectionBehavior = .canJoinAllSpaces; w.orderFrontRegardless(); return w }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { ws.forEach { $0.close() } } }; continue }
      var info: [String: Any] = ["cmd": a[0], "id": a[1]]; for v in a.dropFirst(2) { if let n = Int(v) { info["windowId"] = n } else { info["target"] = v } }
      DispatchQueue.main.async { SFSafariApplication.dispatchMessage(withName: "cmd", toExtensionWithIdentifier: ext, userInfo: info) { e in if let e { say(["dispatchError": "\(e)"]) } } }
    }
    exit(0)
  }
  Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
    for f in ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
      guard var o = try? JSONSerialization.jsonObject(with: Data(contentsOf: f)) as? [String: Any] else { continue }
      if let i = (o.removeValue(forKey: "image") as? String)?.split(separator: ",").last { try? Data(base64Encoded: String(i))?.write(to: URL(fileURLWithPath: args[1])) }
      say(o); try? FileManager.default.removeItem(at: f)
    }
  }
default:
  helper = MainActor.assumeIsolated { Helper() }
}
app.setActivationPolicy(args.isEmpty ? .accessory : .prohibited)
app.run()
