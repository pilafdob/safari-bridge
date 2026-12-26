import Foundation

/// One tool call, in words for the user. `title` is built only from the call itself. `pageName` is the page's own word for
/// the element, which a hostile page can choose, so it's always shown apart from the title.
struct Step: Identifiable, Equatable {
  enum State { case waiting, running, done, failed, stopped }
  let id: String
  var title: String, symbol: String
  var state = State.running
  var detail = "", pageName: String?
  var image: Data?

  /// `names` holds what find and read_page called each element, and the names of attached files.
  init(id: String, tool: String, input: [String: Any], names: [String: String] = [:]) {
    self.id = id
    var input = input
    if let paths = input["paths"] as? [String] { input["paths"] = paths.map { names[$0] ?? $0 } }  // an attachment by its real name
    (title, symbol) = Self.words(tool, input)
    if let ref = input["ref"] as? String, let name = names[ref] { pageName = name; title = title.replacing(" on element \(ref)", with: "").replacing("field \(ref)", with: "field") }
  }

  /// Reads `button "Next" [ref_0_12_3]` lines.
  static func names(in text: String) -> [String: String] {
    var out: [String: String] = [:]
    for line in text.split(separator: "\n") {
      guard let m = line.firstMatch(of: /\[(ref_\w+)\]/) else { continue }
      let name = line[..<m.range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " -\t"))
      if !name.isEmpty { out[String(m.1)] = String(name.prefix(120)) }
    }
    return out
  }

  /// Short name without the server prefix, or nil for a tool that isn't ours.
  static func name(_ tool: String) -> String? { tool.hasPrefix(ClaudeCode.toolPrefix) ? String(tool.dropFirst(ClaudeCode.toolPrefix.count)) : nil }

  /// Calls the sidebar lets through without a question: those that only look, those about Claude's own window and empty
  /// tabs, uploads, for which the app itself asks unless the user always allows them on that site, and reading in a folder the user attached. Anything unknown needs a question.
  static func needsNoQuestion(_ tool: String, _ input: [String: Any]) -> Bool {
    switch name(tool) {
    case "tabs_context", "tabs_create", "tabs_close", "get_page_text", "read_page", "find", "read_console_messages", "read_network_requests", "resize_window", "file_upload", "attached_folder": true
    case "safari_windows": !["reload", "duplicate"].contains(input["action"] as? String ?? "reload")
    case "computer": ["screenshot", "zoom", "scroll", "scroll_to", "wait"].contains(input["action"] as? String ?? "")
    default: false
    }
  }

  /// Claude Code writes text results over 50,000 characters to a file. Smaller ones stay in memory.
  static let longestText = 45_000
  static func capped(_ tool: String, _ input: [String: Any]) -> [String: Any] {
    guard ["get_page_text", "read_page"].contains(name(tool)) else { return input }
    var input = input
    input["max_chars"] = min((input["max_chars"] as? NSNumber)?.doubleValue ?? .infinity, Double(longestText))
    return input
  }

  static func words(_ tool: String, _ input: [String: Any]) -> (String, String) {
    func text(_ k: String) -> String { (input[k] as? String ?? (input[k] as? NSNumber).map { "\($0)" } ?? "") }
    func short(_ s: String) -> String { s.count > 300 ? s.prefix(300) + "…" : s }
    let place = text("ref").isEmpty ? (input["coordinate"] as? [NSNumber]).map { " at " + $0.map { "\($0)" }.joined(separator: ", ") } ?? "" : " on element \(text("ref"))"
    switch name(tool) {
    case "tabs_context": return ("Check tabs", "square.on.square")
    case "tabs_create": return ("Open a tab", "plus.square")
    case "tabs_close": return ("Close a tab", "xmark.square")
    case "navigate":
      let url = text("url")
      return (url == "back" ? "Go back" : url == "forward" ? "Go forward" : "Open \(url)", "globe")
    case "get_page_text": return ("Read page text", "doc.text")
    case "read_page": return ("Read page", "doc.text.magnifyingglass")
    case "find": return ("Find “\(short(text("query")))”", "magnifyingglass")
    case "form_input": return ("Set field \(text("ref")) to “\(short(text("value")))”", "character.cursor.ibeam")
    case "javascript_tool": return ("Run code in the page: \(short(text("text")))", "curlybraces")
    case "file_upload": return ("Upload \((input["paths"] as? [String] ?? []).joined(separator: ", "))", "arrow.up.doc")
    case "attached_folder":
      let file = short((text("path") as NSString).lastPathComponent)
      switch text("action") {
      case "search": return (text("query").isEmpty ? "Look for the newest files" : "Search \(file.isEmpty ? "the folder" : file) for “\(short(text("query")))”", "folder")
      case "read": return ("Read \(file)", "doc.text")
      default: return ("Look in \(file.isEmpty ? "the folder" : file)", "folder")
      }
    case "read_console_messages": return ("Read console", "terminal")
    case "read_network_requests": return ("Read network activity", "network")
    case "safari_windows":
      let a = text("action"), words = ["list": "Look at the windows", "open": "Open a window", "move_tabs": "Move tabs", "arrange": "Arrange windows", "resize": "Resize a window", "minimize": "Minimise a window", "restore": "Bring a window back",
                                       "close": "Close Claude's window", "show_tab": "Show a tab", "reload": "Reload the page", "duplicate": "Duplicate the tab", "reader": "Switch reader view"]
      return (words[a] ?? "Use Safari's windows: \(short(a))", "macwindow.on.rectangle")
    case "resize_window": return ("Resize Claude's window", "arrow.up.left.and.arrow.down.right")
    case "computer":
      switch text("action") {
      case "left_click": return ("Click" + place, "cursorarrow.click")
      case "right_click": return ("Right-click" + place, "cursorarrow.click")
      case "double_click": return ("Double-click" + place, "cursorarrow.click.2")
      case "triple_click": return ("Triple-click" + place, "cursorarrow.click.2")
      case "left_click_drag": return ("Drag" + place, "cursorarrow.motionlines")
      case "hover": return ("Point" + place, "cursorarrow")
      case "type": return ("Type “\(short(text("text")))”", "keyboard")
      case "key": return ("Press \(short(text("text")))", "keyboard")
      case "screenshot": return ("Take a screenshot", "camera.viewfinder")
      case "zoom": return ("Zoom in", "plus.magnifyingglass")
      case "scroll": return ("Scroll \(text("scroll_direction"))", "arrow.up.and.down")
      case "scroll_to": return ("Scroll to element", "arrow.up.and.down")
      case "wait": return ("Wait", "clock")
      case let other: return ("Use the mouse or keyboard: \(short(other))", "questionmark.circle")
      }
    default: return ("Use \(short(tool))", "questionmark.circle")
    }
  }
}
