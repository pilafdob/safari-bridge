import Foundation
import Testing
@testable import BridgeCore

@MainActor final class StoreTests {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sb-store-\(UUID().uuidString)")
  init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
  deinit { try? FileManager.default.removeItem(at: folder) }

  @Test func settingsAndStopSurviveARestart() {
    let saved = Saved(settings: Settings(siteRules: ["bank.com": .block], askNewSites: true, profile: "p", scriptSites: ["a.com"], uploadSites: ["b.com"]), stopped: true)
    Store(folder).save(saved)
    #expect(Store(folder).load() == saved)
  }

  @Test func settingsFromAnEarlierVersionStillLoad() throws {
    try Data(#"{"stopped":false,"settings":{"siteRules":{"bank.com":"block"},"askNewSites":false,"profile":"p"}}"#.utf8).write(to: folder.appendingPathComponent("settings.json"))
    #expect(Store(folder).load() == Saved(settings: Settings(siteRules: ["bank.com": .block], profile: "p")))
  }

  @Test func startsFreshWithoutAFile() { #expect(Store(folder).load() == Saved()) }

  @Test func damagedSettingsKeepClaudeStopped() throws {
    try Data("{".utf8).write(to: folder.appendingPathComponent("settings.json"))
    #expect(Store(folder).load().stopped)
  }

  @Test func logIsLimitedPrivateAndCanBeCleared() throws {
    let store = Store(folder)
    for i in 0..<(Store.keep + 5) { store.add(LogEntry(site: "s\(i)", action: "navigate", outcome: "allowed")) }
    let again = Store(folder)
    #expect(again.log.count == Store.keep)
    #expect(again.log.last?.site == "s\(Store.keep + 4)")
    let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("activity.json").path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    again.clear()
    #expect(Store(folder).log.isEmpty)
  }
}
