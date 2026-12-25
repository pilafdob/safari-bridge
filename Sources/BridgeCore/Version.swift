import Foundation

/// The one place the version is written. scripts/build.sh reads it from here.
enum Version {
  static let current = "0.1.0"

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
