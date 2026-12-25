import AppKit
import WebKit

/// A tiny private browser that hosts the real extension in WebKit. Stores nothing and never touches the user's Safari.
@MainActor final class Browser: NSObject, WKWebExtensionControllerDelegate, WKNavigationDelegate {
  let controller = WKWebExtensionController(configuration: .nonPersistent())
  var context: WKWebExtensionContext!
  var windows: [Window] = []
  var port: WKWebExtension.MessagePort?
  var onNative: ([String: Any]) -> [String: Any] = { _ in [:] }
  private let store = WKWebsiteDataStore.nonPersistent()

  func load(_ folder: URL) async throws {
    let ext = try await WKWebExtension(resourceBaseURL: folder)
    for e in ext.errors { print("  manifest: \(e.localizedDescription)") }
    context = WKWebExtensionContext(for: ext)
    for p in ext.requestedPermissions { context.setPermissionStatus(.grantedExplicitly, for: p) }
    for p in ext.requestedPermissionMatchPatterns { context.setPermissionStatus(.grantedExplicitly, for: p) }
    context.isInspectable = true
    controller.delegate = self
    try controller.load(context)
    try await context.loadBackgroundContent()
  }

  /// Like restarting the app: the extension starts again from nothing.
  func reload(_ folder: URL) async throws { try controller.unload(context); port = nil; try await load(folder) }

  func send(_ m: [String: Any]) { port?.sendMessage(["name": "cmd", "userInfo": m]) { _ in } }

  @discardableResult func openWindow(_ urls: [URL]) -> Window {
    let w = Window(self); windows.insert(w, at: 0)
    controller.didOpenWindow(w); controller.didFocusWindow(w)
    for u in urls { openTab(w, u) }
    return w
  }
  @discardableResult func openTab(_ w: Window, _ url: URL?) -> Tab {
    let isPage = url?.scheme?.hasSuffix("extension") == true
    let t = Tab(self, w, config(isPage), isPage); let old = w.active
    w.tabs.append(t); w.active = t
    controller.didOpenTab(t); controller.didActivateTab(t, previousActiveTab: old)
    if let url { t.view.load(URLRequest(url: url)) }
    return t
  }

  func config(_ extensionPage: Bool) -> WKWebViewConfiguration {
    if extensionPage { return context.webViewConfiguration! }
    let c = WKWebViewConfiguration(); c.webExtensionController = controller; c.websiteDataStore = store; return c
  }

  func webView(_ v: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { changed(v) }
  func webView(_ v: WKWebView, didCommit n: WKNavigation!) { changed(v) }
  func webView(_ v: WKWebView, didFinish n: WKNavigation!) { changed(v) }
  func webView(_ v: WKWebView, didFail n: WKNavigation!, withError e: Error) { changed(v) }
  func webView(_ v: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { changed(v) }
  private func changed(_ v: WKWebView) {
    guard let t = windows.flatMap(\.tabs).first(where: { $0.view === v }) else { return }
    controller.didChangeTabProperties([.loading, .URL, .title], for: t)
  }

  // Extension requests
  func webExtensionController(_ c: WKWebExtensionController, openWindowsFor x: WKWebExtensionContext) -> [any WKWebExtensionWindow] { windows }
  func webExtensionController(_ c: WKWebExtensionController, focusedWindowFor x: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { windows.first }
  func webExtensionController(_ c: WKWebExtensionController, openNewWindowUsing k: WKWebExtension.WindowConfiguration, for x: WKWebExtensionContext, completionHandler done: @escaping ((any WKWebExtensionWindow)?, (any Error)?) -> Void) { done(openWindow(k.tabURLs), nil) }
  func webExtensionController(_ c: WKWebExtensionController, openNewTabUsing k: WKWebExtension.TabConfiguration, for x: WKWebExtensionContext, completionHandler done: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
    guard let w = (k.window as? Window) ?? windows.first else { return done(nil, CocoaError(.featureUnsupported)) }
    done(openTab(w, k.url), nil)
  }
  func webExtensionController(_ c: WKWebExtensionController, openOptionsPageFor x: WKWebExtensionContext, completionHandler done: @escaping ((any Error)?) -> Void) {
    openTab(windows.first ?? openWindow([]), x.optionsPageURL); done(nil)
  }
  func webExtensionController(_ c: WKWebExtensionController, sendMessage m: Any, toApplicationWithIdentifier id: String?, for x: WKWebExtensionContext, replyHandler done: @escaping (Any?, (any Error)?) -> Void) { done(onNative(m as? [String: Any] ?? [:]), nil) }
  func webExtensionController(_ c: WKWebExtensionController, connectUsing p: WKWebExtension.MessagePort, for x: WKWebExtensionContext, completionHandler done: @escaping ((any Error)?) -> Void) { port = p; done(nil) }
}

@MainActor final class Window: NSObject, WKWebExtensionWindow {
  unowned let browser: Browser; var tabs: [Tab] = []; var active: Tab?; var box = CGRect(x: 0, y: 0, width: 1000, height: 700)
  func frame(for c: WKWebExtensionContext) -> CGRect { box }
  func screenFrame(for c: WKWebExtensionContext) -> CGRect { CGRect(x: 0, y: 0, width: 2000, height: 1200) }
  func setFrame(_ r: CGRect, for c: WKWebExtensionContext) async throws { box = r }
  init(_ b: Browser) { browser = b }
  func tabs(for c: WKWebExtensionContext) -> [any WKWebExtensionTab] { tabs }
  func activeTab(for c: WKWebExtensionContext) -> (any WKWebExtensionTab)? { active }
}

@MainActor final class Tab: NSObject, WKWebExtensionTab {
  unowned let browser: Browser; weak var window: Window?; var view: WKWebView; var onExtensionPage: Bool
  init(_ b: Browser, _ w: Window, _ c: WKWebViewConfiguration, _ ext: Bool) {
    browser = b; window = w; onExtensionPage = ext; view = WKWebView(frame: .init(x: 0, y: 0, width: 1000, height: 700), configuration: c)
    super.init(); view.navigationDelegate = b
  }
  func window(for c: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { window }
  func indexInWindow(for c: WKWebExtensionContext) -> Int { window?.tabs.firstIndex(of: self) ?? 0 }
  func webView(for c: WKWebExtensionContext) -> WKWebView? { view }
  /// Safari's start page has this address until the tab goes somewhere.
  var isStartPage = false
  func url(for c: WKWebExtensionContext) -> URL? { view.url ?? (isStartPage ? URL(string: "favorites://") : nil) }
  func isSelected(for c: WKWebExtensionContext) -> Bool { window?.active === self }
  func activate(for c: WKWebExtensionContext) async throws {
    let old = window?.active; window?.active = self; browser.controller.didActivateTab(self, previousActiveTab: old)
  }
  /// Safari can't show a website in a tab that held an extension page. It closes that tab and opens a new one, with a new ID.
  func loadURL(_ url: URL, for c: WKWebExtensionContext) async throws {
    let ext = url.scheme?.hasSuffix("extension") == true
    if ext != onExtensionPage, let w = window { browser.openTab(w, url); try await close(for: c); return }
    view.load(URLRequest(url: url))
  }
  func close(for c: WKWebExtensionContext) async throws {
    guard let w = window else { return }
    w.tabs.removeAll { $0 === self }; browser.controller.didCloseTab(self, windowIsClosing: w.tabs.isEmpty)
    if w.active === self { w.active = w.tabs.last }
    if w.tabs.isEmpty { browser.windows.removeAll { $0 === w }; browser.controller.didCloseWindow(w) }
  }
}
