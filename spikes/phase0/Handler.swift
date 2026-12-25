import Foundation
import SafariServices
@objc(Handler) final class Handler: NSObject, NSExtensionRequestHandling {
  func beginRequest(with context: NSExtensionContext) {
    let item = context.inputItems.first as? NSExtensionItem
    let msg = item?.userInfo?[SFExtensionMessageKey] ?? [:]
    let group = Bundle.main.object(forInfoDictionaryKey: "BridgeGroup") as! String
    var stored = false
    if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
       JSONSerialization.isValidJSONObject(msg), let d = try? JSONSerialization.data(withJSONObject: msg) {
      let f = dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4)).json")
      stored = (try? d.write(to: f)) != nil
    }
    let r = NSExtensionItem(); r.userInfo = [SFExtensionMessageKey: ["stored": stored]]
    context.completeRequest(returningItems: [r])
  }
}
