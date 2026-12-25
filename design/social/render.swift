// Draws the website's pictures, the posts, the story and the reel. From the project folder, after Tests/sidebar/run.sh has
// built the test program: swift design/social/render.swift [stills|reel]. Needs cwebp and ffmpeg from Homebrew.
import AppKit
import WebKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath), only = CommandLine.arguments.dropFirst().first
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cablespan-pictures-\(getpid())")
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

@discardableResult func run(_ tool: String, _ args: [String]) -> Bool {
  let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.currentDirectoryURL = root
  p.standardOutput = FileHandle.nullDevice
  do { try p.run() } catch { print("  FAILED to start \(tool)"); return false }
  p.waitUntilExit(); return p.terminationStatus == 0
}
@MainActor func page(_ url: URL, _ size: CGSize, before: String = "") async -> (WKWebView, NSWindow) {
  let c = WKWebViewConfiguration(); c.setValue(true, forKey: "allowUniversalAccessFromFileURLs")
  if !before.isEmpty { c.userContentController.addUserScript(WKUserScript(source: before, injectionTime: .atDocumentStart, forMainFrameOnly: true)) }
  let v = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: c), w = NSWindow(contentRect: CGRect(x: -6000, y: 0, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
  w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .aqua); w.contentView = v; w.orderBack(nil)
  v.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
  repeat { try? await Task.sleep(for: .milliseconds(100)) } while v.isLoading
  _ = try? await v.callAsyncJavaScript("await Promise.all([...document.images].map(i => { i.loading = 'eager'; return i.decode().catch(() => 0); })); await document.fonts.ready", arguments: [:], contentWorld: .page)
  try? await Task.sleep(for: .milliseconds(200)); return (v, w)
}
/// The picture at exactly this many pixels, whatever the screen's scale.
@MainActor func png(_ v: WKWebView, _ size: CGSize, to file: URL) async {
  let c = WKSnapshotConfiguration(); c.afterScreenUpdates = true
  let i = try! await v.takeSnapshot(configuration: c).cgImage(forProposedRect: nil, context: nil, hints: nil)!
  let g = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  g.interpolationQuality = .high; g.draw(i, in: CGRect(origin: .zero, size: size))
  try! NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!.write(to: file)
}

@MainActor func stills() async {
  run("build/sidebar-test", ["readme", tmp.path, "Extension/logo.png"]) // the real sidebar, drawn by the app's own code
  let post = CGSize(width: 1080, height: 1350), wide = CGSize(width: 1600, height: 1068), phone = CGSize(width: 1000, height: 1124)
  let list: [(String, CGSize, String)] = [
    ("post-1-it-asks-first", post, "site/social"), ("post-2-your-own-safari", post, "site/social"), ("post-3-side-by-side", post, "site/social"), ("post-4-what-it-never-reads", post, "site/social"),
    ("story-ask-the-page", CGSize(width: 1080, height: 1920), "site/social"), ("og", CGSize(width: 1200, height: 630), "site/media"),
    ("windows", wide, "webp"), ("windows-dark", wide, "webp"), ("windows-phone", phone, "webp"), ("windows-phone-dark", phone, "webp")]
  for (name, size, folder) in list {
    let url = URL(string: root.appendingPathComponent("design/social/pictures.html").absoluteString + "?dir=\(tmp.path)#\(name)")!
    let (v, w) = await page(url, size), file = folder == "webp" ? tmp.appendingPathComponent(name + ".png") : root.appendingPathComponent("\(folder)/\(name).png")
    await png(v, size, to: file); w.close()
    if folder == "webp" { run("/opt/homebrew/bin/cwebp", ["-quiet", "-q", "84", file.path, "-o", "site/media/\(name).webp"]) }
    print("  \(name)")
  }
}

/// The website's own demo, played at phone width. Time is simulated, so every run gives the same film.
@MainActor func reel() async {
  let clock = """
    (() => { let now = 0, jobs = [], id = 0; window.setTimeout = (f, ms = 0) => { jobs.push([now + ms, ++id, f]); return id; };
      window.advance = to => { const due = jobs.filter(j => j[0] <= to).sort((a, b) => a[0] - b[0] || a[1] - b[1]); if (!due.length) { now = to; return false; } now = Math.max(now, due[0][0]); jobs = jobs.filter(j => j !== due[0]); due[0][2](); return true; }; })();
    """
  let size = CGSize(width: 1080, height: 1920), css = CGSize(width: 540, height: 960)
  let (v, w) = await page(root.appendingPathComponent("site/index.html"), css, before: clock)
  let script = try! String(contentsOf: root.appendingPathComponent("design/social/reel.js"), encoding: .utf8)
  _ = try! await v.callAsyncJavaScript(script, arguments: [:], contentWorld: .page)
  let fps = 30, seconds = 17.0; var last = "", list = "", shown = 0
  for n in 0..<Int(seconds * Double(fps)) {
    let state = try! await v.callAsyncJavaScript("return await window.film(t)", arguments: ["t": Double(n) * 1000 / Double(fps)], contentWorld: .page) as! String
    if state != last { shown = n; last = state; await png(v, size, to: tmp.appendingPathComponent("f\(shown).png")) }
    list += "file 'f\(shown).png'\nduration \(1 / Double(fps))\n"
  }
  w.close(); let frames = tmp.appendingPathComponent("frames.txt"); try! list.write(to: frames, atomically: true, encoding: .utf8)
  print(run("/opt/homebrew/bin/ffmpeg", ["-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", frames.path, "-vf", "fps=\(fps),scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-c:v", "libx264", "-crf", "18", "-preset", "slow", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-movflags", "+faststart", "-an", "site/social/reel-you-decide.mp4"]) ? "  reel" : "  FAILED reel")
}
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
Task { @MainActor in
  if only != "reel" { await stills() }
  if only != "stills" { await reel() }
  try? FileManager.default.removeItem(at: tmp); exit(0)
}
app.run()
