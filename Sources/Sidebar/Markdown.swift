import Foundation

/// Splits an answer into the few blocks the sidebar draws. Pictures are never loaded, because a page could use their address to leak data.
enum Markdown {
  enum Block: Equatable { case paragraph(String), heading(String), bullet(String, mark: String, depth: Int), code(String), quote(String), rule }

  static func blocks(_ text: String) -> [Block] {
    var out: [Block] = [], paragraph: [String] = [], code: [String]?
    func flush() { if !paragraph.isEmpty { out.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] } }
    for line in text.components(separatedBy: "\n") {
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("```") {
        if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
      } else if code != nil { code!.append(line) }
      else if t.isEmpty { flush() }
      else if let m = t.prefixMatch(of: /#{1,6}\s+/) { flush(); out.append(.heading(String(t[m.range.upperBound...]))) }
      else if t.wholeMatch(of: /(-{3,}|\*{3,}|_{3,})/) != nil { flush(); out.append(.rule) }
      else if let m = t.prefixMatch(of: /([-*+]|\d{1,3}[.)])\s+/) {
        flush()
        let mark = String(m.1), depth = min(line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2, 4)
        out.append(.bullet(String(t[m.range.upperBound...]), mark: mark.first!.isNumber ? mark : "•", depth: depth))
      }
      else if t.hasPrefix(">") { flush(); out.append(.quote(t.dropFirst().trimmingCharacters(in: .whitespaces))) }
      else { paragraph.append(t) }
    }
    if let c = code { out.append(.code(c.joined(separator: "\n"))) }  // still being written
    flush()
    return out
  }

  /// Bold, italics, code and links inside one block.
  static func inline(_ s: String) -> AttributedString {
    var a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible))) ?? AttributedString(s)
    for r in a.runs where r.link != nil && !isWeb(r.link!) { a[r.range].link = nil }
    return a
  }
  static func isWeb(_ u: URL) -> Bool { ["http", "https"].contains(u.scheme?.lowercased()) && u.host() != nil }
}
