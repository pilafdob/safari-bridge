import AppKit

/// The whole chain on the test site: sidebar on screen, the user's Claude Code or Codex, the real helper and app, real Safari.
/// Opens a tab in Claude's window and closes it again. Doesn't take the keyboard.
@MainActor func real(_ helper: String, _ site: String, _ pictures: String, _ who: Assistant) async {
  let suite = "org.safaribridge.test.\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!, folder = temporary()
  defaults.set("haiku", forKey: "sidebarModel"); defaults.set("gpt-6-luna", forKey: "sidebarModel.codex")
  let model = SidebarModel(who, find: { who in who == .claude ? try ClaudeCode.find(bridge: [helper]) as any AssistantProgram : try Codex.find(bridge: [helper]) }, folder: folder, defaults: defaults)
  model.logo = NSImage(contentsOfFile: "Extension/logo.png"); model.openSettings = {}
  let panel = SidebarPanel(model)
  defer { panel.orderOut(nil); model.shutDown(); try? FileManager.default.removeItem(at: folder); defaults.removePersistentDomain(forName: suite) }
  func picture(_ name: String) async {
    try? await Task.sleep(for: .milliseconds(350))
    guard let v = panel.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.layoutSubtreeIfNeeded(); v.cacheDisplay(in: v.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(pictures)/\(name).png"))
  }
  let windows = BrowserWindows.all(of: SidebarPanel.safari)
  if let safari = windows.first(where: \.onScreen) {
    panel.dock(to: safari.number)
    check("the sidebar docks to Safari", await until(3) { panel.isVisible }); print("    Safari \(safari.bounds), sidebar \(SidebarPanel.flipped(panel.frame))")
  } else {
    panel.dock(to: windows.first?.number); print("  SKIPPED docking: Safari isn't on this desktop")
    check("so the sidebar stays hidden", !panel.isVisible); model.prepare()
  }
  check("it doesn't make our app active", !NSApp.isActive)
  check("\(who.program) starts", await until(20) { model.models.count > 1 }, model.notices); await picture("real-welcome")

  model.ask("Open a new tab and go to \(site)/form. Set Full name to Ana Horvat, choose Croatia as the country and click Next. Then take a screenshot and tell me in one sentence which step the form is on.")
  check("asks before opening the site", await until(40) { model.answerable }, model.items)
  check("names it", model.questions.first?.step.title == "Open \(site)/form", model.questions); model.answer(.once)
  check("asks before filling a field, and says which", await until(30) { model.answerable && model.questions.first?.step.pageName != nil }, model.items); await picture("real-question")
  model.answer(.chat)
  check("finishes", await until(60) { model.state == .idle }, model.items)
  check("filled in the form in real Safari", model.said.contains("2"), model.said)
  check("shows the screenshot", model.steps.contains { $0.image != nil }, model.steps.map(\.title))
  for i in model.items { model.expanded.insert(i.id) }; await picture("real-answer")

  model.ask("Use the computer tool to wait 10 seconds in that tab.")
  check("a wait is running", await until(30) { model.steps.last?.title == "Wait" && model.steps.last?.state == .running }, model.steps.last as Any)
  try? await Task.sleep(for: .milliseconds(500)); let t = Date(); model.stop()
  check("Stop ends it", await until(6) { model.state == .idle } && !model.notices.contains("in time"), model.notices); print("    Stop took \(String(format: "%.2f", -t.timeIntervalSinceNow)) s"); await picture("real-stopped")
  model.ask("Close the tab you opened, and no other."); _ = await until(30) { model.state == .idle }
  check("closes its tab", model.steps.last?.title == "Close a tab" && model.steps.last?.state == .done, model.steps.last as Any)
}
