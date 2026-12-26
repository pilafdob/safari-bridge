import Foundation
import Security

/// The three programs that may talk to each other, told apart by the identifier in their code signature.
enum Role: String, CaseIterable, Sendable { case app = "app", safariExtension = "app.Extension", helper = "helper" }

/// One running helper. Every Claude Code or Codex session starts its own, so this tells sessions apart.
/// macOS says which process is calling, so a program can't pass itself off as another session.
struct Session: Hashable, Sendable {
  var pid: pid_t, started: UInt64  // a process ID is used again some time, but not with the same start time

  init(pid: pid_t, started: UInt64) { self.pid = pid; self.started = started }
  init?(pid: pid_t) {
    var info = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
    self.init(pid: pid, started: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
  }
  init?(_ socket: Int32) { guard let pid = Trust.pid(socket) else { return nil }; self.init(pid: pid) }
  var isRunning: Bool { Session(pid: pid) == self }
}

/// Recognises our own programs by code signature. Same team as this program, exact identifier, nothing else.
struct Trust: Sendable {
  static let base = "org.safaribridge"
  let team: String
  var base = Trust.base

  /// Uses the team that signed this program, so someone building their own copy needs no code change. Nil if unsigned.
  static let own: Trust? = {
    var me: SecCode?, onDisk: SecStaticCode?, info: CFDictionary?
    guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
          SecCodeCopyStaticCode(me, [], &onDisk) == errSecSuccess, let onDisk,
          SecCodeCopySigningInformation(onDisk, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let team = (info as? [CFString: Any])?[kSecCodeInfoTeamIdentifier] as? String else { return nil }
    return Trust(team: team)
  }()

  /// Only our own programs can open this folder; macOS keeps other apps out.
  var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "\(team).\(base)") }
  var socketPath: String? { folder?.appendingPathComponent("bridge.sock").path }

  func requirement(_ role: Role) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and identifier \"\(base).\(role.rawValue)\""
  }

  /// For the extension only: Safari's sandbox stops it reading the app's files, which the full check below needs.
  /// This asks the kernel for the signed identifier instead. It can't confirm the team, so it also relies on macOS
  /// keeping other programs out of `folder`.
  func isAppAccordingToKernel(_ socket: Int32) -> Bool {
    guard let token = Self.token(socket), let task = SecTaskCreateWithAuditToken(nil, token) else { return false }
    return SecTaskCopySigningIdentifier(task, nil) as String? == "\(base).\(Role.app.rawValue)"
      && (SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil) as? [String])?.contains("\(team).\(base)") == true
  }

  private static func token(_ socket: Int32) -> audit_token_t? {
    var token = audit_token_t(), size = socklen_t(MemoryLayout<audit_token_t>.size)
    return getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 && size == MemoryLayout<audit_token_t>.size ? token : nil
  }

  static func pid(_ socket: Int32) -> pid_t? { token(socket).map { pid_t(bitPattern: $0.val.5) } }

  /// Whether this program started the one on the other end, directly or through Claude Code. Only the sidebar does that.
  /// macOS keeps the record of who started whom, so another program can't claim it.
  static func isStartedByUs(_ socket: Int32) -> Bool {
    guard var pid = pid(socket) else { return false }
    for _ in 0..<8 {
      var info = proc_bsdinfo(); let size = Int32(MemoryLayout<proc_bsdinfo>.size)
      guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
      pid = pid_t(info.pbi_ppid)
      if pid == getpid() { return true }
    }
    return false
  }

  /// Who is on the other end. Uses the audit token, which names one exact process and can't be reused like a process ID.
  func role(of socket: Int32) -> Role? {
    guard team.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil, let token = Self.token(socket) else { return nil }
    let data = withUnsafeBytes(of: token) { Data($0) }
    var code: SecCode?
    guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: data] as CFDictionary, [], &code) == errSecSuccess, let code else { return nil }
    return Role.allCases.first { role in
      var wanted: SecRequirement?
      return SecRequirementCreateWithString(requirement(role) as CFString, [], &wanted) == errSecSuccess && wanted != nil
        && SecCodeCheckValidity(code, [], wanted) == errSecSuccess
    }
  }
}
