import AppKit
import SwiftUI

/// The public version has a look of its own, so nobody takes it for an Anthropic product. A personal copy, which holds the
/// user's own logo, may look like Claude's chat window. Both use only fonts that come with macOS.
enum Theme {
  static let isPersonal = Bundle.main.url(forResource: "logo", withExtension: "png", subdirectory: "personal") != nil
  static let greeting = isPersonal ? "How can I help you today?" : "What should Claude do in Safari?"
  static let design: Font.Design = isPersonal ? .serif : .default
  static let surface = pair(0xFCFCFC, 0x151515), raised = pair(0xFFFFFF, 0x202020), text = pair(0x0B0B0B, 0xF6F6F6)
  static let secondary = pair(0x5E5E5E, 0xB3B3B3), muted = pair(0x797979, 0x959595)
  static let accent = isPersonal ? Color(nsColor: hex(0xC6613F)) : pair(0x3A3B40, 0xDADADF), onAccent = isPersonal ? .white : pair(0xFFFFFF, 0x151515)
  static let warning = pair(0x9A5B13, 0xE9B15E), danger = pair(0xB3372F, 0xF08A80), link = pair(0x184E95, 0x9FC5F4)
  static let wash = ink(0.05), hover = ink(0.075), line = ink(0.11)
  static let answer = Font.system(size: 15.5, design: design), ui = Font.system(size: 14), small = Font.system(size: 13), tiny = Font.system(size: 11)

  private static func hex(_ v: Int) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
  private static func choose(_ light: NSColor, _ dark: NSColor) -> Color { Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }) }
  private static func pair(_ light: Int, _ dark: Int) -> Color { choose(hex(light), hex(dark)) }
  private static func ink(_ a: CGFloat) -> Color { choose(.black.withAlphaComponent(a), .white.withAlphaComponent(a + 0.02)) }
}

/// Quiet icon button: no frame until the pointer is over it.
struct GhostButton: ButtonStyle {
  func makeBody(configuration c: Configuration) -> some View { Ghost(label: c.label, pressed: c.isPressed) }
  private struct Ghost<L: View>: View {
    let label: L, pressed: Bool
    @StateObject private var pointer = Pointer()
    var body: some View {
      label.font(.system(size: 14)).foregroundStyle(Theme.secondary).frame(width: 30, height: 30).contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 8).fill(pressed || pointer.over ? Theme.hover : .clear)).onHover { pointer.over = $0 }
    }
  }
}
@MainActor final class Pointer: ObservableObject { @Published var over = false }

struct FilledButton: ButtonStyle {
  enum Look { case primary, plain }
  var look = Look.plain
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration c: Configuration) -> some View {
    c.label.font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize().padding(.horizontal, 11).frame(height: 30)
      .foregroundStyle(look == .primary ? Theme.surface : Theme.text)
      .background(RoundedRectangle(cornerRadius: 8).fill(look == .primary ? Theme.text : Theme.wash))
      .opacity(!enabled ? 0.4 : c.isPressed ? 0.75 : 1).contentShape(Rectangle())
  }
}
