import SafariServices
import SwiftUI

@MainActor final class SetupModel: ObservableObject {
  @Published var enabled = false
  @Published var connected = false
  @Published var everySite = false
  @Published var profileChosen = false
  var isConnected: () -> Bool = { false }, isEverySite: () -> Bool = { false }, isProfileChosen: () -> Bool = { false }

  func refresh() async {
    enabled = (try? await SFSafariExtensionManager.stateOfSafariExtension(withIdentifier: AppDelegate.extensionID).isEnabled) ?? false
    connected = isConnected(); everySite = isEverySite(); profileChosen = isProfileChosen()
  }
  func openSafariSettings() { SFSafariApplication.showPreferencesForExtension(withIdentifier: AppDelegate.extensionID) { _ in } }
}

struct SetupView: View {
  @ObservedObject var model: SetupModel

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) { Image(nsImage: AppDelegate.logo).resizable().frame(width: 48, height: 48).accessibilityHidden(true); Text("Set up \(Product.name)").font(.title2).bold() }
      step(1, model.enabled, "Turn on the extension", "In Safari's settings, tick \(Product.name) in the profile Claude should use.") {
        Button("Open Safari Extension Settings") { model.openSafariSettings() }
      }
      step(2, model.profileChosen, "Choose the profile", "In the profile Claude should use, click the \(Product.name) button in Safari's toolbar, then \"Let Claude work in this profile\".") { EmptyView() }
      step(3, model.everySite, "Allow every website", "In Safari's extension settings, or on the page the toolbar button opens, set \(Product.name) to allow every website. Your site rules still apply.") { EmptyView() }
      Divider()
      Label(model.connected ? "Safari is connected" : "Safari isn't connected yet", systemImage: model.connected ? "checkmark.circle.fill" : "circle.dotted")
        .foregroundStyle(model.connected ? .green : .secondary)
      Text("The \(Product.name) button in Safari's toolbar opens the chat sidebar. Site rules, activity and Stop are in the settings behind its gear. You can close this window; \(Product.name) keeps running in the background and opens by itself when Claude needs it.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Text("\(Product.name) is an independent project. It isn't made, approved or supported by Anthropic, OpenAI or Apple. Claude is a trademark of Anthropic. Codex is a product of OpenAI. Safari and Mac are trademarks of Apple Inc., registered in the U.S. and other countries and regions.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack { Spacer(); Button("Quit \(Product.name)") { NSApp.terminate(nil) } }
    }
    .padding(24).frame(width: 440)
    .task { while !Task.isCancelled { await model.refresh(); try? await Task.sleep(for: .seconds(1)) } }
  }

  private func step(_ n: Int, _ done: Bool?, _ title: String, _ text: String, @ViewBuilder _ action: () -> some View) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: done == true ? "checkmark.circle.fill" : "\(n).circle").font(.title2).foregroundStyle(done == true ? .green : .secondary)
        .accessibilityLabel(done == true ? "Step \(n), done" : "Step \(n)")
      VStack(alignment: .leading, spacing: 4) {
        Text(title).bold()
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        action()
      }
    }
  }
}
