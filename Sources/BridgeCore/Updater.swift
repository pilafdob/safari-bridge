import Foundation
import Security

/// The newest version published on GitHub.
struct Release: Equatable, Sendable {
  static let file = "Cablespan.zip", largest = 100 << 20
  /// What the maker wrote about this version.
  var tag: String, asset: URL, notes: String
  var version: String { String(tag.dropFirst()) }

  /// Reads GitHub's answer. Nil if it has no download we'd accept.
  init?(_ json: Data, repo: String) {
    guard let r = try? JSONSerialization.jsonObject(with: json) as? [String: Any], r["draft"] as? Bool != true, r["prerelease"] as? Bool != true,
          let tag = r["tag_name"] as? String, tag.wholeMatch(of: /v[0-9]+(\.[0-9]+){1,3}/) != nil,
          let a = (r["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == Self.file }),
          let size = a["size"] as? Int, size > 0, size <= Self.largest,
          let text = a["browser_download_url"] as? String, let url = URL(string: text), url.scheme == "https", url.host() == "github.com",
          url.path.lowercased().hasPrefix("/\(repo.lowercased())/releases/download/") else { return nil }
    self.tag = tag; asset = url; notes = String((r["body"] as? String ?? "").prefix(4000))
  }
}

struct UpdateProblem: Error, Equatable { var text: String; init(_ t: String) { text = t } }

/// Where versions come from. Tests put their own here.
struct UpdateSource: Sendable {
  var latest: @Sendable () async throws -> Release
  var download: @Sendable (Release, URL) async throws -> Void

  /// Asks GitHub without signing in and sends nothing about the user.
  static func gitHub(_ repo: String) -> UpdateSource {
    @Sendable func get(_ url: URL) async throws -> (URL, Int) {
      var r = URLRequest(url: url, timeoutInterval: 30); r.setValue("SafariBridge", forHTTPHeaderField: "User-Agent")
      let session = URLSession(configuration: .ephemeral); defer { session.finishTasksAndInvalidate() }
      do { let (file, answer) = try await session.download(for: r); return (file, (answer as? HTTPURLResponse)?.statusCode ?? 0) }
      catch { throw UpdateProblem("GitHub can't be reached right now.") }
    }
    return UpdateSource(latest: {
      let (file, status) = try await get(URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
      defer { try? FileManager.default.removeItem(at: file) }
      let data = try Data(contentsOf: file)
      if status == 404 { throw UpdateProblem("No version has been published yet.") }
      if status != 200 { throw UpdateProblem("GitHub didn't answer properly (\(status)). Try again later.") }
      guard let r = Release(data, repo: repo) else { throw UpdateProblem("The newest version on GitHub has no usable download.") }
      return r
    }, download: { r, to in
      let (file, status) = try await get(r.asset)
      if status == 200 { return try FileManager.default.moveItem(at: file, to: to) }
      try? FileManager.default.removeItem(at: file)
      throw UpdateProblem("The download failed (\(status)). Try again later.")
    })
  }
}

enum Tool {
  /// Runs a program with fixed arguments, never through a shell.
  @discardableResult static func run(_ path: String, _ args: [String]) async throws -> Data {
    try await Task.detached {
      let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args
      p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
      try p.run(); let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
      guard p.terminationStatus == 0 else { throw UpdateProblem("\(URL(fileURLWithPath: path).lastPathComponent) reported a problem.") }
      return d
    }.value
  }
}

/// Looks for a newer version and, when the user asks, puts it in place of this one.
@MainActor final class Updater {
  enum State: Equatable { case idle, checking, current, available(String), installing, failed(String) }
  private(set) var state = State.idle { didSet { changed() } }
  var newVersion: String? { if case .available(let v) = state { v } else { nil } }
  var changed: () -> Void = {}, relaunch: () -> Void = {}
  private let app: URL, version: String, trust: Trust, source: UpdateSource
  private(set) var release: Release?

  init(app: URL, version: String = Version.current, trust: Trust, source: UpdateSource) { self.app = app; self.version = version; self.trust = trust; self.source = source }

  /// `quietly` is for the daily check: a failure then isn't worth telling anyone.
  func check(quietly: Bool = false) async {
    guard state != .checking, state != .installing else { return }
    state = .checking
    do {
      let r = try await source.latest()
      if Version.isNewer(r.version, than: version) { release = r; state = .available(r.version) } else { release = nil; state = .current }
    } catch { state = quietly ? .idle : .failed(Self.words(error)) }
  }

  func install() async {
    guard let release, state != .checking, state != .installing else { return }  // also after a failed try
    state = .installing
    do {
      // On the same disk as the app, so the last step swaps the two in one go. Until then nothing has changed.
      let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let zip = folder.appendingPathComponent(Release.file); try await source.download(release, zip)
      let new = try await Self.unpack(zip, folder, trust, release.version)
      _ = try FileManager.default.replaceItemAt(app, withItemAt: new)
      relaunch()
    } catch { state = .failed(Self.words(error)) }
  }
  private static func words(_ e: Error) -> String { (e as? UpdateProblem)?.text ?? "The update couldn't be installed: \(e.localizedDescription)" }

  /// Unpacks a download and returns the app in it, only if it's ours and the version it claims to be.
  nonisolated static func unpack(_ zip: URL, _ folder: URL, _ trust: Trust, _ version: String) async throws -> URL {
    let out = folder.appendingPathComponent("new"), app = out.appendingPathComponent(Product.name + ".app")
    try await Tool.run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
    try verify(app, trust, version)
    return app
  }

  /// The signature covers every file. It must come from the team that signed this copy, so a stolen GitHub account isn't enough.
  nonisolated static func verify(_ app: URL, _ trust: Trust, _ version: String) throws {
    var code: SecStaticCode?, wanted: SecRequirement?
    let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    guard (try? app.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
          SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
          SecRequirementCreateWithString(trust.requirement(.app) as CFString, [], &wanted) == errSecSuccess, let wanted,
          SecStaticCodeCheckValidity(code, flags, wanted) == errSecSuccess else { throw UpdateProblem("The download isn't signed by the maker of this copy, so it wasn't installed.") }
    let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
    guard info?["CFBundleShortVersionString"] as? String == version else { throw UpdateProblem("The download isn't the version it claims to be, so it wasn't installed.") }
  }
}
