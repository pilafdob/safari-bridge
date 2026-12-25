import AppKit
import SafariServices
import SwiftUI

/// Runs quietly in the background: answers Claude's helper and the Safari extension, and shows approval questions.
/// Also holds the chat sidebar, which uses Safari only through the helper, like any other Claude client.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  static let extensionID = "\(Trust.base).\(Role.safariExtension.rawValue)"
  private static let safariID = "com.apple.Safari"
  private let service = BridgeService(), approvals = Approvals(), setup = SetupModel()
  private var server: SocketServer?, window: NSWindow?, sidebar: SidebarPanel?, updateScreen: UpdateScreen?

  func applicationDidFinishLaunching(_ note: Notification) {
    guard let trust = Trust.own, let folder = trust.folder, let path = trust.socketPath else { return quit("This copy of \(Product.name) isn't signed correctly. Build it again with scripts/build.sh.") }
    let store = Store(folder), service = service
    service.policy.saved = store.load()
    service.changed = { [weak self] in store.save($0); self?.sidebar?.model.choose(assistant: $0.settings.assistant); if $0.stopped { self?.sidebar?.model.stop() } }
    service.toggleSidebar = { [weak self] in self?.toggleSidebar(inFullScreen: $0) }
    service.log = { store.add($0) }
    service.readLog = { store.log }
    service.clearLog = { store.clear() }
    service.desk = { [weak self] in self?.sidebar?.desk ?? SidebarPanel.wholeScreen }
    service.arranged = { [weak self] in self?.sidebar?.dock(at: $0) }
    service.approve = { [approvals] in await approvals.ask($0) }
    service.send = { Self.dispatch($0) }
    do {
      server = try SocketServer(path, trust) { role, request in await Self.answer(service, role, request) }
    } catch WireError.system(EADDRINUSE) { return NSApp.terminate(nil) }  // another copy is already running
    catch { return quit("\(Product.name) couldn't open its connection (\(error)).") }

    // Extensions that were already running don't know the app restarted.
    if !NSRunningApplication.runningApplications(withBundleIdentifier: Self.safariID).isEmpty { connect() }
    let events = NSWorkspace.shared.notificationCenter
    events.addObserver(self, selector: #selector(appOpened), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
    events.addObserver(self, selector: #selector(appQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    setup.isConnected = { service.policy.settings.profile.map { service.profiles[$0] != nil } ?? false }
    setup.isEverySite = { service.everySite }
    setup.isProfileChosen = { service.policy.settings.profile != nil }
    startUpdates(trust)
    let source = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Skill"), skills = Skills { await Skill.find($0, source) }
    service.skills = { skills.look(); return skills.report }
    service.changeSkill = { skills.change($0, install: $1) }
    updateScreen = UpdateScreen(service.updater, skills)
    service.showUpdate = { [weak self] in self?.updateScreen?.offer() }
    updateScreen?.welcome(isKnown: service.policy.settings.profile != nil)
    if !CommandLine.arguments.contains("--background") { showSetup() }
  }

  /// Looks for a newer version once a day, if the user hasn't turned that off. Installing always waits for their click.
  private func startUpdates(_ trust: Trust) {
    guard let repo = Bundle.main.object(forInfoDictionaryKey: "SafariBridgeRepo") as? String else { return }
    let app = Bundle.main.bundleURL
    let updater = Updater(app: app, trust: trust, source: .gitHub(repo))
    updater.changed = { [weak self, weak updater] in self?.sidebar?.model.update = updater?.newVersion }
    updater.relaunch = {
      let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
      p.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open -g \"$1\" --args --background", "\(getpid())", app.path]
      try? p.run(); NSApp.terminate(nil)
    }
    service.updater = updater
    Task { [service] in
      while true {
        try? await Task.sleep(for: .seconds(60))
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date ?? .distantPast
        if service.policy.settings.autoUpdate, -last.timeIntervalSinceNow > 86_400 { UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck"); await updater.check(quietly: true) }
      }
    }
  }

  private func toggleSidebar(inFullScreen: Bool) {
    if let sidebar { return sidebar.toggle(inFullScreen: inFullScreen) }
    let app = Bundle.main.bundleURL, helper = app.appendingPathComponent("Contents/Helpers/safari-bridge").path
    let model = SidebarModel(service.policy.settings.assistant, find: { who in who == .claude ? try ClaudeCode.find(bridge: [helper, "--sidebar"]) as any AssistantProgram : try Codex.find(bridge: [helper, "--sidebar"]) })
    model.logo = Self.logo
    model.isStopped = { [service] in service.policy.stopped }
    model.openSettings = { [service] in Task { _ = try? await service.ask("settings", [:]) } }
    let panel = SidebarPanel(model)
    panel.setWidth = { [service] w, width in Task { _ = try? await service.ask("room", ["left": w.minX, "width": w.width, "height": w.height, "newWidth": width]) } }
    panel.closed = { [service] in service.sidebarClosed() }
    service.attachment = { [weak model] in model?.sent[$0].map { ($0.name, $0.data) } }
    service.folder = { [weak model] args in
      let r = AttachedFolder.Request(args)
      do { let a = try await AttachedFolder.answer(r, in: model?.folders ?? []); return (a.text, a.image, r.logged) }
      catch let p as Attachment.Problem { throw BridgeService.Failure(p.text) }
    }
    model.update = service.updater?.newVersion
    model.installUpdate = { [service] in service.showUpdate() }
    sidebar = panel
    panel.toggle(inFullScreen: inFullScreen)
  }
  /// Also ends the sidebar's Claude Code or Codex and removes what it left.
  func applicationWillTerminate(_ note: Notification) { sidebar?.model.shutDown() }

  private func connect() {
    service.connectBy = Date().addingTimeInterval(15)
    Self.dispatch(["command": "hello"])
  }
  private func isSafari(_ note: Notification) -> Bool { (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.safariID }
  @objc private func appOpened(_ note: Notification) { if isSafari(note) { connect() } }
  @objc private func appQuit(_ note: Notification) { if isSafari(note) { service.disconnected() } }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { showSetup(); return false }

  /// Safari starts the extension if it's asleep, and hands the message to every profile's copy.
  private static func dispatch(_ message: [String: Any]) {
    SFSafariApplication.dispatchMessage(withName: "command", toExtensionWithIdentifier: extensionID, userInfo: message) { error in
      if let error { NSLog("\(Product.name) couldn't reach the extension: \(error.localizedDescription)") }
    }
  }

  /// The roles never mix: only the extension may report what the user clicked, and only the helper may call tools.
  /// The logo inside the app. The app's icon is another one.
  static var logo: NSImage { NSImage(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/PlugIns/Extension.appex/Contents/Resources/logo.png")) ?? NSApp.applicationIconImage }

  private static func answer(_ service: BridgeService, _ role: Role, _ request: Data) async -> Data {
    guard let m = try? JSONSerialization.jsonObject(with: request) as? [String: Any] else { return Data("{}".utf8) }
    var answer: [String: Any] = [:]
    switch role {
    case .safariExtension: answer = service.fromExtension(m)
    case .helper:
      let r = await Caller.$client.withValue(m["client"] as? String) { await service.call(m["tool"] as? String ?? "", m["args"] as? [String: Any] ?? [:]) }
      answer = ["text": r.text, "isError": r.isError]
      if let image = r.image { answer["image"] = image }
    case .app: break
    }
    return (try? JSONSerialization.data(withJSONObject: answer)) ?? Data("{}".utf8)
  }

  private func quit(_ why: String) {
    let alert = NSAlert(); alert.messageText = "\(Product.name) can't start"; alert.informativeText = why
    NSApp.activate(); alert.runModal(); NSApp.terminate(nil)
  }

  // The Dock icon and app menu exist only while the window is open.
  private func showSetup() {
    if window == nil {
      let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(model: setup)))
      w.title = "\(Product.name)"; w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.delegate = self
      w.center(); window = w
      let bar = NSMenu(), item = NSMenuItem(), menu = NSMenu()
      menu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
      menu.addItem(withTitle: "Quit \(Product.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
      item.submenu = menu; bar.addItem(item); NSApp.mainMenu = bar
    }
    NSApp.setActivationPolicy(.regular)
    window?.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }
  func windowWillClose(_ note: Notification) { NSApp.setActivationPolicy(.accessory) }
}
