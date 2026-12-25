import Foundation
import SafariServices

/// Passes each message from the extension's JavaScript to the app and returns the app's answer. Keeps nothing.
@objc(Handler) final class Handler: NSObject, NSExtensionRequestHandling {
  func beginRequest(with context: NSExtensionContext) {
    let message = (context.inputItems.first as? NSExtensionItem)?.userInfo?[SFExtensionMessageKey]
    let reply = NSExtensionItem()
    // An empty answer means the app isn't reachable. The settings page then asks the user to open it.
    reply.userInfo = [SFExtensionMessageKey: message.flatMap(Self.ask) ?? [:]]
    context.completeRequest(returningItems: [reply])
  }

  private static func ask(_ message: Any) -> Any? {
    guard JSONSerialization.isValidJSONObject(message), let data = try? JSONSerialization.data(withJSONObject: message),
          let trust = Trust.own, let path = trust.socketPath, let app = try? Connection.toApp(path, trust, fromSandbox: true) else { return nil }
    app.timeout(10)
    guard (try? app.write(data)) != nil, let answer = try? app.read() else { return nil }
    return try? JSONSerialization.jsonObject(with: answer)
  }
}
