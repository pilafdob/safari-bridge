import Foundation
import JavaScriptCore
import UniformTypeIdentifiers

/// Page JavaScript, file uploads, console, network and window size.
extension BridgeService {
  /// Claude Code writes results over 50,000 characters to a file. Page content must not touch the disk.
  static let longest = 45_000

  // MARK: Page JavaScript

  static let scriptWarning = "This code runs as part of the page. It can read and do anything there with your login, including password fields that are normally hidden."

  func javascript(_ id: Int, _ args: [String: Any]) async throws -> String {
    guard args["action"] == nil || args["action"] as? String == "javascript_exec" else { throw Failure("action is \"javascript_exec\".") }
    let code = try string(args, "text"), body = try Script.body(code)
    let (url, _) = try await tabInfo(id)
    guard let url else { throw Failure("Tab \(id) is empty. Use navigate first.") }
    let site = try await authorize(url, "javascript_tool", "run its own code on this site", special: Special(kind: .code, warning: Self.scriptWarning, detail: code))
    // The extension refuses if the tab has moved to another site since the user was asked.
    let r = try await ask("script", ["tabId": id, "origin": Self.origin(url), "code": body])
    let moved = try await whereabouts(id, from: url, approved: site)
    if let e = r["threw"] as? String { throw Failure("The code failed: \(e)\(moved)") }
    let text = r["text"] as? String ?? "undefined", max = Self.longest
    return Self.warning + text.prefix(max) + (text.count > max ? "\n---\nCut at \(max) characters." : "") + moved
  }

  // MARK: Uploads

  func upload(_ id: Int, _ args: [String: Any]) async throws -> String {
    let ref = try ref(args, "ref")
    guard let paths = args["paths"] as? [String], (1...20).contains(paths.count) else { throw Failure("paths must list 1 to 20 files.") }
    let files = try paths.map { try attachedFile($0) ?? .onDisk(Upload.check($0)) }
    let (url, _) = try await tabInfo(id)
    guard let url else { throw Failure("Tab \(id) is empty. Use navigate first.") }
    let many = files.count == 1 ? "a file" : "\(files.count) files"
    _ = try await authorize(url, "file_upload", "give this site \(many) from your Mac",
                            special: Special(kind: .files, warning: "The site can keep whatever it receives. If you always allow uploads, \(who) can give this site other files from your Mac without showing you.", detail: files.map(\.shown).joined(separator: "\n")))
    // Read only now, so nothing is opened unless the user agreed, now or for every upload to this site.
    let contents = try await Task.detached { try Upload.read(files) }.value
    let p = try await allowedPages(id, "file_upload", "read this page")
    guard Self.origin(p.url) == Self.origin(url) else { throw Failure("The page moved to another site, so nothing was uploaded.") }
    // An embedded page from another site isn't what the user was asked about.
    let same = p.allowed.filter { $0.value == Self.origin(url) }
    return try await act(id, Pages(url: p.url, site: p.site, allowed: same, leftOut: 0), "files", ["ref": ref, "files": contents])
  }

  /// A file the user attached to the sidebar's chat. Other Claude clients can't name one.
  private func attachedFile(_ name: String) throws -> Upload.Source? {
    guard Caller.isSidebar, name.hasPrefix("attachment:") else { return nil }
    guard let f = attachment(name) else { throw Failure("There is no \(name.debugDescription) in this chat.") }
    return .attached(name: f.name, f.data)
  }

  // MARK: Attached folder

  /// Reads in a folder the user attached to the sidebar's chat. Needs no Safari tab, but Stop holds here too.
  func attachedFolder(_ args: [String: Any]) async throws -> ToolResult {
    try refuseIfStopped()
    guard Caller.isSidebar else { throw Failure("Only \(Product.name)'s sidebar has attached folders.") }
    let r = try await folder(args)
    try refuseIfStopped()
    record("", r.logged, "done")
    return ToolResult(text: r.text, image: r.image?.base64EncodedString())
  }

  // MARK: Console and network

  func console(_ id: Int, _ args: [String: Any]) async throws -> String {
    let filter = try (args["pattern"] as? String).map(Filter.init)
    let p = try await allowedPages(id, "read_console_messages", "read this page")
    let r = try await ask("console", ["tabId": id, "origin": Self.origin(p.url), "clear": args["clear"] as? Bool ?? false])
    let all = r["messages"] as? [[String: Any]] ?? [], errors = args["onlyErrors"] as? Bool ?? false
    let lines = all.compactMap { m -> String? in
      let level = m["level"] as? String ?? "log", line = "[\(level)] \(m["text"] as? String ?? "")"
      return (!errors || level == "error") && filter?.matches(line) != false ? line : nil
    }
    let start = r["started"] as? Bool == true ? "Recording starts now. Messages from before this call can't be seen: navigate to the page again to record while it loads." : ""
    guard !lines.isEmpty else { return start.isEmpty ? "No matching messages (\(all.count) recorded on this page)." : start }
    return Self.newest(lines, args)
  }

  func network(_ id: Int, _ args: [String: Any]) async throws -> String {
    let (p, pages) = try await read(id, "read_network_requests", "network", ["clear": args["clear"] as? Bool ?? false])
    let part = args["urlPattern"] as? String
    let all = pages.flatMap { $0["requests"] as? [[String: Any]] ?? [] }.sorted { ($0["at"] as? NSNumber)?.doubleValue ?? 0 < ($1["at"] as? NSNumber)?.doubleValue ?? 0 }
    let lines = all.compactMap { r -> String? in
      let url = r["url"] as? String ?? ""; if let part, !url.contains(part) { return nil }
      let status = (r["status"] as? NSNumber)?.intValue ?? 0, size = (r["size"] as? NSNumber)?.intValue ?? 0
      return "\(status == 0 ? "" : "\(status) ")\(r["type"] as? String ?? "") \((r["ms"] as? NSNumber)?.intValue ?? 0) ms\(size > 0 ? " \(size) bytes" : "") \(url)"
    }
    guard !lines.isEmpty else { return "No matching requests (\(all.count) seen on this page)." + note(p) }
    return Self.newest(lines, args) + "\n---\nSafari doesn't tell the method, status, headers or content." + note(p)
  }

  private static func newest(_ lines: [String], _ args: [String: Any]) -> String {
    let limit = min(max((args["limit"] as? NSNumber)?.intValue ?? 100, 1), 1000)
    var kept: [String] = [], size = 0
    for l in lines.reversed().prefix(limit) { size += l.count + 1; if size > longest { break }; kept.append(l) }
    return warning + kept.reversed().joined(separator: "\n") + (lines.count > kept.count ? "\n---\nOnly the newest \(kept.count) of \(lines.count)." : "")
  }

  // MARK: Window

  func resize(_ id: Int, _ args: [String: Any]) async throws -> String {
    guard tabs[id]?.shared == false else { throw Failure("Tab \(id) is in the user's own window, so Claude can't resize it.") }
    let size = try ["width", "height"].map { name in
      guard let n = (args[name] as? NSNumber)?.doubleValue, n.isFinite, (200...10_000).contains(n) else { throw Failure("\(name) must be between 200 and 10000.") }
      return Int(n)
    }
    let r = try await ask("resize", ["tabId": id, "width": size[0], "height": size[1]])
    record("", "resize_window", "done")
    return "Claude's window is now \((r["width"] as? NSNumber)?.intValue ?? size[0]) by \((r["height"] as? NSNumber)?.intValue ?? size[1])."
  }
}

/// Prepares Claude's code. Nothing runs here: the code is only checked for whether it can be read as one function.
enum Script {
  /// Returns the inside of an async function that gives back the value of the last expression.
  /// Code that closes the function early and goes on outside it is refused, so it can't step around the origin check.
  @MainActor static func body(_ code: String) throws -> String {
    guard let context = JSContext(), let check = context.evaluateScript("(b) => { try { new (Object.getPrototypeOf(async function () {}).constructor)(b); return ''; } catch (e) { return String(e.message); } }") else { throw BridgeService.Failure("The code couldn't be checked.") }
    func problem(_ s: String) -> String { check.call(withArguments: [s])?.toString() ?? "unreadable" }
    let whole = code.trimmingCharacters(in: .whitespacesAndNewlines).replacing(/[;\s]+$/, with: "")
    if problem("return (\(whole)\n)").isEmpty { return "return (\(whole)\n)" }
    let reason = problem(code)
    guard reason.isEmpty else { throw BridgeService.Failure("That code has a mistake: \(reason)") }
    // The last statement, if it is an expression, starts after a line break or semicolon. Both halves must work alone.
    let marks = whole.indices.filter { whole[$0] == ";" || whole[$0].isNewline }.suffix(200)
    for i in marks.reversed() {
      let head = String(whole[...i]), tail = whole[whole.index(after: i)...].trimmingCharacters(in: .whitespaces)
      // A line starting with one of these may go on from the line before.
      guard !tail.isEmpty, whole[i] == ";" || !"([`+-/*.,?:&|<>=%^)}]".contains(tail.first!) && !tail.hasPrefix("in") else { continue }
      if problem(head).isEmpty, problem("return (\(tail)\n)").isEmpty, problem("\(head)return (\(tail)\n)").isEmpty { return "\(head)return (\(tail)\n)" }
    }
    return code
  }
}

/// Files Claude may offer to upload. If the user is asked, they see the real path before anything is read.
enum Upload {
  static let limit = 10 << 20

  enum Source: Sendable {
    case onDisk(URL), attached(name: String, Data)
    /// What the user reads before they say yes.
    var shown: String { switch self { case .onDisk(let f): f.path; case .attached(let name, _): "\(name) (attached to the chat)" } }
  }

  static func check(_ path: String) throws -> URL {
    guard path.hasPrefix("/") else { throw BridgeService.Failure("Each path must be a full path, starting with /.") }
    let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    if let why = PrivatePath.reason(file.path) { throw BridgeService.Failure("\(file.path.debugDescription) is \(why). Claude never uploads those. Ask the user to do it.") }
    if PrivatePath.isMisleading(file.path) { throw BridgeService.Failure("That file name has characters that can't be shown to the user.") }
    var folder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: file.path, isDirectory: &folder), !folder.boolValue else { throw BridgeService.Failure("There is no such file: \(file.path)") }
    return file
  }

  static func read(_ files: [Source]) throws -> [[String: String]] {
    var left = limit
    return try files.map { source in
      guard case .onDisk(let file) = source else {
        guard case .attached(let name, let data) = source, data.count <= left else { throw BridgeService.Failure("The files are larger than 10 MB together.") }
        left -= data.count
        return ["name": name, "type": UTType(filenameExtension: (name as NSString).pathExtension)?.preferredMIMEType ?? "application/octet-stream", "data": data.base64EncodedString()]
      }
      // The path may have been swapped for a link since the user saw it.
      let now = try check(file.path)
      let info = try? now.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      guard now == file, info?.isRegularFile == true else { throw BridgeService.Failure("There is no such file: \(file.path)") }
      guard (info?.fileSize ?? .max) <= left else { throw BridgeService.Failure("The files are larger than 10 MB together.") }
      guard let data = try? Data(contentsOf: file) else { throw BridgeService.Failure("\(Product.name) couldn't read \(file.path). The user can allow the folder in System Settings > Privacy & Security > Files & Folders.") }
      left -= data.count
      guard left >= 0 else { throw BridgeService.Failure("The files are larger than 10 MB together.") }
      return ["name": file.lastPathComponent, "type": UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream", "data": data.base64EncodedString()]
    }
  }
}

/// A search pattern that gives up after a second, because some patterns take practically forever.
private final class Filter {
  private let pattern: NSRegularExpression, end = Date().addingTimeInterval(1)
  init(_ s: String) throws {
    guard s.count <= 1000, let p = try? NSRegularExpression(pattern: s, options: .caseInsensitive) else { throw BridgeService.Failure("That pattern isn't a valid regular expression.") }
    pattern = p
  }
  func matches(_ line: String) -> Bool {
    var found = false
    pattern.enumerateMatches(in: line, options: .reportProgress, range: NSRange(line.startIndex..., in: line)) { m, _, stop in
      if m != nil { found = true; stop.pointee = true } else if Date() > end { stop.pointee = true }
    }
    return found
  }
}
