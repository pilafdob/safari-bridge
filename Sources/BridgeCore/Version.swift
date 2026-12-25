import Foundation

/// The one place the version is written. scripts/build.sh reads it from here.
enum Version {
  static let current = "0.3.0"

  /// What the window after an update says about this version. `symbol` is an SF Symbol.
  struct News: Sendable { var symbol: String, title: String, text: String }
  static let news = [
    News(symbol: "arrow.left.arrow.right", title: "Claude or Codex", text: "Choose in the settings who answers in the sidebar. Both follow the same rules and ask the same questions."),
    News(symbol: "puzzlepiece.extension", title: "The skill, where you want it", text: "Install it in Claude Code, or in ChatGPT and Codex, from the settings. Remove it there too."),
    News(symbol: "paperclip", title: "Attach files and folders", text: "Claude reads your files, or finds the right one in a folder, and puts it on a website once you say yes."),
  ]

  /// Compares number by number, so 0.10 is newer than 0.9. Anything that isn't plain numbers is never newer.
  static func isNewer(_ a: String, than b: String) -> Bool {
    guard let a = parts(a), let b = parts(b) else { return false }
    for i in 0..<max(a.count, b.count) { let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0; if x != y { return x > y } }
    return false
  }
  private static func parts(_ s: String) -> [Int]? {
    let p = s.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...4).contains(p.count), p.allSatisfy({ !$0.isEmpty && $0.count < 9 && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else { return nil }
    return p.compactMap { Int($0) }
  }
}

/// Apple doesn't allow "Safari" in a product's name, so the working name Safari Bridge lives on only in file names and identifiers.
enum Product { static let name = "Cablespan" }
