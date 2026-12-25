import AppKit
import SwiftUI

/// Shows the update window at the right moments and remembers what the user agreed to across the restart.
@MainActor final class UpdateScreen: NSObject, NSWindowDelegate {
  private static let lastKey = "lastVersion", skillKey = "updateSkillAfterRestart"
  private let updater: Updater?, skills: Skills, defaults = UserDefaults.standard
  private var window: NSWindow?, model: UpdateModel?
  init(_ updater: Updater?, _ skills: Skills) { self.updater = updater; self.skills = skills }

  /// Before the update. Nothing is downloaded until the user clicks Install.
  func offer() {
    guard let updater, let release = updater.release else { return }
    if let model, model.stage != .done, window?.isVisible == true { return front() }
    let m = UpdateModel(.offer, from: Version.current, to: release.version, notes: release.notes)
    m.install = { [weak self, weak m] in
      guard let self, let m, m.stage != .installing else { return }
      m.stage = .installing
      if m.skill == .old { self.defaults.set(m.withSkill, forKey: Self.skillKey) }
      Task {
        await updater.install()  // restarts the app if it works
        if case .failed(let why) = updater.state { self.defaults.removeObject(forKey: Self.skillKey); m.stage = .failed(why) }
      }
    }
    show(m)
    Task { let old = await skills.old(than: release.version); if !old.isEmpty, m.stage == .offer { m.places = old; m.skill = .old } }
  }

  /// After the update: the new version's first start. `isKnown` means the app was already in use before.
  func welcome(isKnown: Bool) {
    let last = defaults.string(forKey: Self.lastKey) ?? (isKnown ? "0.1.0" : Version.current)  // 0.1.0 didn't write it down
    let agreed = defaults.object(forKey: Self.skillKey) as? Bool
    defaults.set(Version.current, forKey: Self.lastKey); defaults.removeObject(forKey: Self.skillKey)
    guard Version.isNewer(Version.current, than: last) else { return }
    let m = UpdateModel(.done, from: last, to: Version.current)
    m.updateSkill = { [weak m, skills] in
      guard let m, m.skill != .updating else { return }
      m.skill = .updating
      Task {
        m.skill = await skills.update(m.places) ? .updated : .failed
      }
    }
    show(m)
    Task {
      let old = await skills.old(than: Version.current); guard !old.isEmpty else { return }
      m.places = old; m.skill = .old
      if agreed == true { m.updateSkill() }
    }
  }

  private func show(_ m: UpdateModel) {
    window?.close(); model = m
    m.close = { [weak self] in self?.window?.close() }
    let host = NSHostingController(rootView: UpdateView(model: m)); host.sizingOptions = .preferredContentSize
    let w = NSWindow(contentViewController: host)
    w.title = "\(Product.name) Update"; w.styleMask = [.titled, .closable, .fullSizeContentView]; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true
    w.isMovableByWindowBackground = true; w.isReleasedWhenClosed = false; w.delegate = self; w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    w.center(); window = w; front()
  }
  private func front() { NSApp.activate(); window?.makeKeyAndOrderFront(nil) }
  /// Closing it in the middle of an update would hide what's going on.
  func windowShouldClose(_ sender: NSWindow) -> Bool { model?.stage != .installing }
}
