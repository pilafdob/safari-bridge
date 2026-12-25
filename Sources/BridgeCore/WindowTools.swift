import Foundation

/// Where windows go when Claude arranges them.
enum Layout: String {
  case sideBySide = "side_by_side", stacked, grid
  static let most = 6

  /// Fills `area` from left to right and top to bottom. A grid's last row is stretched, so nothing stays empty.
  func frames(_ count: Int, in area: CGRect) -> [CGRect] {
    let columns = switch self { case .sideBySide: count; case .stacked: 1; case .grid: Int(Double(count).squareRoot().rounded(.up)) }
    let rows = (count + columns - 1) / columns, height = (area.height / Double(rows)).rounded(.down)
    return (0..<count).map { i in
      let row = i / columns, inRow = row == rows - 1 ? count - row * columns : columns, width = (area.width / Double(inRow)).rounded(.down)
      return CGRect(x: area.minX + Double(i % columns) * width, y: area.minY + Double(row) * height, width: width, height: height)
    }
  }
}

/// Safari's windows. The sidebar may arrange the user's. Other clients only get windows that hold nothing but Claude's own tabs.
extension BridgeService {
  struct SafariWindow { var id: Int, frame: CGRect, state: String, focused: Bool, tabs: [Int], active: Int? }

  func windowTool(_ args: [String: Any]) async throws -> String {
    let action = args["action"] as? String ?? ""
    switch action {
    case "list": return try await describeWindows()
    case "open":
      let moved = try await tabList(args)
      if moved.isEmpty { let id = try await openTab(newWindow: true); record("", "open window", "done"); return "Opened a window with empty tab \(id).\n" + (try await describeWindows()) }
      try await change(["do": "apart", "tabIds": moved]); record("", "open window", "done")
    case "move_tabs":
      let ids = try await tabList(args); guard !ids.isEmpty else { throw Failure("move_tabs needs tabIds.") }
      let to = try await window(args), index = (args["index"] as? NSNumber)?.intValue ?? -1
      try await change(["do": "move", "tabIds": ids, "windowId": to.id, "index": max(-1, index)]); record("", "move tabs", "done")
    case "arrange":
      guard let layout = Layout(rawValue: args["layout"] as? String ?? "side_by_side") else { throw Failure("layout must be side_by_side, stacked or grid.") }
      var ids: [Int] = []
      // Each tab named gets a window of its own first.
      for tab in try await tabList(args) { let r = try await change(["do": "alone", "tabIds": [tab]]); if let w = (r["windowId"] as? NSNumber)?.intValue, !ids.contains(w) { ids.append(w) } }
      let all = try await windows()
      for n in args["windowIds"] as? [NSNumber] ?? [] { guard all.contains(where: { $0.id == n.intValue }) else { throw noWindow(n.intValue) }; if !ids.contains(n.intValue) { ids.append(n.intValue) } }
      guard (1...Layout.most).contains(ids.count) else { throw Failure("arrange needs tabIds or windowIds, \(Layout.most) windows at most.") }
      let frames = layout.frames(ids.count, in: desk())
      for (id, f) in zip(ids, frames) { try await change(["do": "place", "windowId": id, "left": f.minX, "top": f.minY, "width": f.width, "height": f.height]) }
      record("", "arrange windows", "done")
      if let last = try await windows().first(where: { $0.id == ids.last }) { arranged(last.frame) }
    case "resize":
      let w = try await window(args), area = desk()
      func number(_ k: String, _ now: Double) -> Double { let v = (args[k] as? NSNumber)?.doubleValue ?? now; return v.isFinite ? v.rounded() : now }
      let width = min(max(number("width", w.frame.width), 300), 10_000), height = min(max(number("height", w.frame.height), 200), 10_000)
      // Never fully off the screen, where the user couldn't find it.
      let left = min(max(number("left", w.frame.minX), area.minX - width + 100), area.maxX - 100), top = min(max(number("top", w.frame.minY), area.minY), area.maxY - 100)
      try await change(["do": "place", "windowId": w.id, "left": left, "top": top, "width": width, "height": height]); record("", "resize window", "done")
    case "minimize", "restore": let w = try await window(args); try await change(["do": action, "windowId": w.id]); record("", "\(action) window", "done")
    case "close":
      let w = try await window(args)
      guard !w.tabs.isEmpty, w.tabs.allSatisfy({ tabs[$0]?.shared == false }) else { throw Failure("Window \(w.id) holds tabs of the user's, so Claude can't close it.") }
      try await change(["do": "close", "windowId": w.id, "tabIds": w.tabs]); record("", "close window", "done")
    case "show_tab", "reload", "duplicate", "reader":
      let id = try await ownedTab(args), (url, _) = try await tabInfo(id)
      if let url { try await authorize(url, action, "use this tab") }
      let r = try await change(["do": action, "tabIds": [id]])
      if action == "duplicate" {
        guard let copy = (r["tabId"] as? NSNumber)?.intValue else { throw Failure("Safari didn't copy the tab.") }
        tabs[copy] = Tab(shared: false, sidebarOnly: Caller.isSidebar); return "Tab \(copy) is a copy of tab \(id)."
      }
      return ["show_tab": "Tab \(id) is in front now.", "reload": "Tab \(id) was reloaded.", "reader": "Reader was switched for tab \(id). Not every page has a reader view."][action]!
    default: throw Failure("Unknown action. Use list, open, move_tabs, arrange, resize, minimize, restore, close, show_tab, reload, duplicate or reader.")
    }
    return "Done.\n" + (try await describeWindows())
  }

  private func noWindow(_ id: Int) -> Failure { Failure("Window \(id) isn't one Claude can use. Use the list action to see the ones it can.") }

  /// Safari may give a tab another number when it changes windows, so Claude's access moves along.
  @discardableResult private func change(_ args: [String: Any]) async throws -> [String: Any] {
    let r = try await ask("window", args)
    for (old, new) in r["renamed"] as? [String: NSNumber] ?? [:] { if let old = Int(old), let tab = tabs[old] { tabs[old] = nil; tabs[new.intValue] = tab } }
    return r
  }

  private func tabList(_ args: [String: Any]) async throws -> [Int] {
    let given = args["tabIds"] as? [NSNumber] ?? []; var ids: [Int] = []
    guard given.count <= 50 else { throw Failure("Move 50 tabs at most at a time.") }
    for n in given { let id = try await ownedTab(["tabId": n]); if !ids.contains(id) { ids.append(id) } }
    return ids
  }

  private func window(_ args: [String: Any]) async throws -> SafariWindow {
    guard let id = (args["windowId"] as? NSNumber)?.intValue else { throw Failure("A windowId is needed. Use the list action to get one.") }
    guard let w = try await windows().first(where: { $0.id == id }) else { throw noWindow(id) }
    return w
  }

  /// The windows the client asking may use.
  func windows() async throws -> [SafariWindow] {
    try requireProfile()
    return (try await ask("windows", [:])["windows"] as? [[String: Any]] ?? []).compactMap { w in
      func n(_ k: String) -> Double { (w[k] as? NSNumber)?.doubleValue ?? 0 }
      let ids = (w["tabs"] as? [NSNumber] ?? []).map(\.intValue)
      guard Caller.isSidebar || (!ids.isEmpty && ids.allSatisfy { mine[$0]?.shared == false }) else { return nil }
      return SafariWindow(id: Int(n("id")), frame: CGRect(x: n("left"), y: n("top"), width: n("width"), height: n("height")), state: w["state"] as? String ?? "normal",
                          focused: w["focused"] as? Bool ?? false, tabs: ids, active: (w["active"] as? NSNumber)?.intValue)
    }
  }

  private func describeWindows() async throws -> String {
    // In the sidebar this also refreshes which of the user's tabs may be named here.
    let listed = Caller.isSidebar ? try await describeOpenTabs() : try await describeTabs(), all = try await windows(), area = desk()
    guard !all.isEmpty else { return "There is no window Claude can use." }
    let known = Set(listed.split(separator: "\n").compactMap { Int($0.prefix { $0.isNumber }) })
    let lines = all.map { w in
      let tabs = w.tabs.filter(known.contains).map { "\($0)\($0 == w.active ? " (showing)" : "")" }.joined(separator: ", ")
      return "Window \(w.id): \(Int(w.frame.width))x\(Int(w.frame.height)) at \(Int(w.frame.minX)), \(Int(w.frame.minY))\(w.state == "normal" ? "" : ", \(w.state)")\(w.focused ? ", in front" : ""). Tabs: \(tabs.isEmpty ? "none Claude can use" : tabs)"
    }
    return "Space for windows: \(Int(area.width))x\(Int(area.height)) at \(Int(area.minX)), \(Int(area.minY))\n" + lines.joined(separator: "\n") + "\n\n" + listed
  }
}
