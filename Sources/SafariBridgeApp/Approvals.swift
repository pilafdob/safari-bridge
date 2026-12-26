import AppKit
import SwiftUI

/// Asks the user in a floating Mac window. BridgeService sends one question at a time.
@MainActor final class Approvals {
  private var panel: NSPanel?, answer: CheckedContinuation<Approval, Never>?
  /// No answer counts as no.
  private let patience = Duration.seconds(120)

  func ask(_ q: Question) async -> Approval {
    let limit = Task { try await Task.sleep(for: patience); finish(.deny) }
    defer { limit.cancel() }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { c in
        guard !Task.isCancelled, answer == nil else { return c.resume(returning: .deny) }
        answer = c
        show(q)
      }
    } onCancel: { Task { @MainActor in self.finish(.deny) } }
  }

  private func finish(_ a: Approval) {
    panel?.close(); panel = nil
    answer?.resume(returning: a); answer = nil
  }

  private func show(_ q: Question) {
    let p = NSPanel(contentViewController: NSHostingController(rootView: ApprovalView(q: q, done: { [weak self] in self?.finish($0) }, wait: Wait())))
    p.styleMask = [.titled, .nonactivatingPanel]; p.title = "\(Product.name)"
    p.level = .floating; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    p.center(); p.orderFrontRegardless()
    NSAccessibility.post(element: p, notification: .announcementRequested, userInfo: [.announcement: "\(q.who) wants to \(q.action): \(q.site)", .priority: NSAccessibilityPriorityLevel.high.rawValue])
    panel = p
  }
}

/// The buttons wake up after a moment, so a click or key meant for something else can't answer.
/// A class because @State needs a compiler plugin that only comes with Xcode.
@MainActor final class Wait: ObservableObject { @Published var over = false }

struct ApprovalView: View {
  let q: Question, done: (Approval) -> Void
  @ObservedObject var wait: Wait
  private var always: String { switch q.special?.kind { case .code: "Always Allow Code Here"; case .files: "Always Allow Uploads Here"; case nil: "Always Allow" } }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("\(q.who) wants to \(q.action)").font(.headline)
      // The end of a long name is the part that shows who owns the site.
      Text(q.site).font(.title3.monospaced()).lineLimit(1).truncationMode(.head).help(q.site)
      if let special = q.special {
        ScrollView {
          Text(verbatim: special.detail).font(.callout.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }
        .frame(height: min(200, 34 + 17 * CGFloat(special.detail.count / 45 + special.detail.split(separator: "\n").count - 1)))
        .background(.quaternary, in: .rect(cornerRadius: 6))
      }
      Text((q.special?.warning ?? "\(q.who) would use your login on this site.") + " \"Always Allow\" can be changed in \(Product.name)'s settings in Safari.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button(always) { done(.always) }
        Spacer()
        Button("Allow Once") { done(.once) }
        Button("Deny") { done(.deny) }.keyboardShortcut(.cancelAction)
      }.disabled(!wait.over)
    }
    .padding(20).frame(width: q.special == nil ? 400 : 480)
    .task { try? await Task.sleep(for: .milliseconds(700)); wait.over = true }
  }
}
