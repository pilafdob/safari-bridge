// Draws the README's pictures. Usage, from the project folder, after Tests/sidebar/run.sh has built the test program: swift scripts/pictures.swift
import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

@MainActor func shot(_ url: URL, _ size: CGSize, before: String = "") async -> CGImage {
  let c = WKWebViewConfiguration(); c.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
  if !before.isEmpty { c.userContentController.addUserScript(WKUserScript(source: before, injectionTime: .atDocumentStart, forMainFrameOnly: true)) }
  let v = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: c), w = NSWindow(contentRect: CGRect(x: -4000, y: 0, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
  w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .aqua); w.contentView = v; w.orderBack(nil)
  v.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
  repeat { try? await Task.sleep(for: .milliseconds(300)) } while v.isLoading
  try? await Task.sleep(for: .milliseconds(400))
  let image = try! await v.takeSnapshot(configuration: nil); w.close()
  return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}
func smaller(_ i: CGImage, _ w: Int) -> CGImage {
  let h = i.height * w / i.width, c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return c.makeImage()!
}
func save(_ frames: [(CGImage, Double)], _ path: String, _ type: UTType = .png) {
  let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, type.identifier as CFString, frames.count, nil)!
  if type == .gif { CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary) }
  for (i, t) in frames { CGImageDestinationAddImage(d, i, type == .gif ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: t]] as CFDictionary : nil) }
  print(CGImageDestinationFinalize(d) ? "  \(path)" : "  FAILED \(path)")
}
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath), tmp = FileManager.default.temporaryDirectory.appendingPathComponent("readme-\(getpid())")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
let p = Process(); p.executableURL = root.appendingPathComponent("build/sidebar-test"); p.arguments = ["readme", tmp.path, "Extension/logo.png"]; try! p.run(); p.waitUntilExit()
func scene(_ n: String) -> URL { URL(string: root.appendingPathComponent("design/readme/scene.html").absoluteString + "?dir=\(tmp.path)#\(n)")! }
// The real settings page, with made-up settings instead of the app's answer.
let settings = """
  window.browser = { runtime: { getManifest: () => ({ name: "Cablespan" }), onMessage: { addListener() {} }, sendMessage: async () => ({ ok: true, isClaudeProfile: true, stopped: false, tab: "private", site: "larchlake.example", askNewSites: true,
    rules: { "larchlake.example": "allow", "mybank.example": "block", "mail.example": "ask" }, scriptSites: [], uploadSites: [], assistant: "claude", skills: { claude: { kind: "installed", version: "0.3.0" }, codex: { kind: "none" } }, update: { kind: "current" }, version: "0.3.0", autoUpdate: true,
    log: [["18:05", "file_upload", "allowed once"], ["18:04", "form_input", "allowed"], ["18:04", "form_input", "allowed"], ["18:03", "get_page_text", "allowed"], ["18:02", "javascript_tool", "refused by user"]].map(([t, action, outcome]) => ({ time: `2026-03-02T${t}:00`, site: "larchlake.example", action, outcome })) }) },
    permissions: { contains: async () => true } };
  """
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
Task { @MainActor in
  let size = CGSize(width: 1200, height: 800); var moments: [CGImage] = []
  for n in 1...3 { moments.append(await shot(scene("\(n)"), size)) }
  save(zip(moments, [2.2, 3.6, 4.6]).map { (smaller($0, 1200), $1) }, "assets/demo.gif", .gif)
  save([(moments[2], 0)], "assets/screenshots/01-chat.png"); save([(moments[1], 0)], "assets/screenshots/02-approve.png")
  save([(await shot(scene("windows"), size), 0)], "assets/screenshots/03-windows.png")
  save([(await shot(root.appendingPathComponent("Extension/settings.html"), CGSize(width: 900, height: 1040), before: settings), 0)], "assets/screenshots/04-settings.png")
  save([(smaller(await shot(scene("social"), CGSize(width: 1200, height: 600)), 1280), 0)], "assets/social-preview.png")
  try? FileManager.default.removeItem(at: tmp); exit(0)
}
app.run()
