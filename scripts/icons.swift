// Draws the logo files from the SVGs in design/. Run it from the project folder after changing one: swift scripts/icons.swift
import AppKit

func png(_ svg: String, _ size: Int, _ out: String) {
  guard let image = NSImage(contentsOfFile: "design/\(svg).svg"),
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { fatalError("can't draw \(svg)") }
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current!.imageInterpolation = .high
  image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}
let set = NSTemporaryDirectory() + "AppIcon-\(getpid()).iconset"
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] { for scale in [1, 2] {
  png(size * scale <= 32 ? "app-icon-small" : "app-icon", size * scale, "\(set)/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png")
} }
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil"); p.arguments = ["-c", "icns", set, "-o", "Sources/SafariBridgeApp/AppIcon.icns"]
try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(atPath: set)
png("logo", 256, "Extension/icon.png")  // Safari's settings and our settings page
png("logo", 128, "Extension/logo.png")  // toolbar and sidebar
png("app-icon", 1024, "plugin/.claude-plugin/icon.png")
print(p.terminationStatus == 0 ? "ICONS OK" : "FAILED")
