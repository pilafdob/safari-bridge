import Foundation

/// Settings and the activity log, kept in the folder only our own programs can open.
@MainActor final class Store {
  static let keep = 1000
  private let state: URL, activity: URL
  private(set) var log: [LogEntry] = []

  init(_ folder: URL) {
    state = folder.appendingPathComponent("settings.json"); activity = folder.appendingPathComponent("activity.json")
    if let d = try? Data(contentsOf: activity) { log = (try? JSONDecoder().decode([LogEntry].self, from: d)) ?? [] }
  }

  /// If the file is damaged, site blocks may be lost, so Claude stays stopped until the user lets it continue.
  func load() -> Saved {
    guard FileManager.default.fileExists(atPath: state.path) else { return Saved() }
    if let d = try? Data(contentsOf: state), let saved = try? JSONDecoder().decode(Saved.self, from: d) { return saved }
    return Saved(stopped: true)
  }
  func save(_ s: Saved) { write(s, state) }

  func add(_ e: LogEntry) { log = log.suffix(Self.keep - 1) + [e]; write(log, activity) }
  func clear() { log = []; write(log, activity) }

  private func write(_ value: some Encodable, _ file: URL) {
    do {
      try JSONEncoder().encode(value).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    } catch { NSLog("\(Product.name) couldn't save \(file.lastPathComponent): \(error.localizedDescription)") }
  }
}
