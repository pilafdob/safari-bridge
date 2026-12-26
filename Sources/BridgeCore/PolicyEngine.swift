import Foundation

enum SiteRule: String, Codable { case allow, ask, block }

struct Settings: Codable, Equatable {
  var siteRules: [String: SiteRule] = [:]
  var askNewSites = false
  /// The Safari profile Claude works in, chosen by the user from the toolbar button.
  var profile: String?
  /// Sites where the user always lets Claude run its own code. Exact names only, never subdomains.
  var scriptSites: Set<String> = []
  /// Sites where the user always lets Claude upload files. Exact names only, never subdomains.
  var uploadSites: Set<String> = []
  /// Whether the app asks GitHub once a day for a newer version.
  var autoUpdate = true
  /// Who answers in the sidebar.
  var assistant = Assistant.claude
}
extension Settings {
  /// Settings saved by an earlier version lack the newer entries. That isn't damage.
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    siteRules = try c.decode([String: SiteRule].self, forKey: .siteRules); askNewSites = try c.decode(Bool.self, forKey: .askNewSites)
    profile = try c.decodeIfPresent(String.self, forKey: .profile); scriptSites = try c.decodeIfPresent(Set<String>.self, forKey: .scriptSites) ?? []
    uploadSites = try c.decodeIfPresent(Set<String>.self, forKey: .uploadSites) ?? []
    autoUpdate = try c.decodeIfPresent(Bool.self, forKey: .autoUpdate) ?? true
    assistant = (try c.decodeIfPresent(String.self, forKey: .assistant)).flatMap(Assistant.init) ?? .claude
  }
}

enum Decision: Equatable {
  case allow
  case ask(site: String)
  case deny(String)
}

/// What the app keeps on disk. Stop is part of it, so restarting the app can't undo it.
struct Saved: Codable, Equatable { var settings = Settings(); var stopped = false }

/// The only place that decides what Claude may do. Nothing from the model or a page can change its settings.
struct PolicyEngine {
  var settings = Settings()
  var stopped = false
  var saved: Saved {
    get { Saved(settings: settings, stopped: stopped) }
    set { settings = newValue.settings; stopped = newValue.stopped }
  }
  static let stoppedText = "Claude is stopped. The user can let it continue with the \(Product.name) button in Safari's toolbar."

  /// Lower-case host without a trailing dot, or nil if the address isn't a normal web page.
  static func site(of url: URL) -> String? {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.user == nil, url.password == nil,
          var host = url.host(percentEncoded: false)?.lowercased() else { return nil }
    while host.hasSuffix(".") { host.removeLast() }
    return host.isEmpty ? nil : host
  }

  /// A block on any parent domain always wins. Otherwise the most specific rule applies.
  func rule(for site: String) -> SiteRule? {
    var names: [String] = [], rest = Substring(site)
    while true {
      names.append(String(rest))
      guard let dot = rest.firstIndex(of: ".") else { break }
      rest = rest[rest.index(after: dot)...]
    }
    if names.contains(where: { settings.siteRules[$0] == .block }) { return .block }
    return names.lazy.compactMap { settings.siteRules[$0] }.first
  }

  func decide(_ url: URL) -> Decision {
    if stopped { return .deny(Self.stoppedText) }
    guard let site = Self.site(of: url) else { return .deny("Only normal http and https pages can be used.") }
    switch rule(for: site) {
    case .block: return .deny("The user has blocked this site.")
    case .ask: return .ask(site: site)
    case .allow: return .allow
    case nil: return settings.askNewSites ? .ask(site: site) : .allow
    }
  }
}
