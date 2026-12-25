import Foundation
import Testing
@testable import BridgeCore

struct UpdaterTests {
  @Test(arguments: [("0.10.0", "0.9.9", true), ("1.0", "1.0.0", false), ("0.1.0", "0.1.0", false), ("0.1.0", "0.2.0", false), ("2", "1.9", true),
                    ("1.0-beta", "0.1", false), ("", "0.1", false), ("1..2", "0.1", false), ("99999999999999999999", "0.1", false)])
  func versionsAreComparedAsNumbers(a: String, b: String, newer: Bool) { #expect(Version.isNewer(a, than: b) == newer) }

  private func json(tag: String = "v1.2.0", name: String = Release.file, size: Int = 10, url: String = "https://github.com/Me/App/releases/download/v1.2.0/x.zip", prerelease: Bool = false) -> Data {
    try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": false, "prerelease": prerelease, "assets": [["name": name, "size": size, "browser_download_url": url]]])
  }
  @Test func aNormalReleaseIsRead() { #expect(Release(json(), repo: "me/app")?.version == "1.2.0") }
  @Test func anythingOddIsRefused() {
    for bad in [json(tag: "1.2.0"), json(tag: "v1.2.0; rm"), json(tag: "v1"), json(name: "other.zip"), json(size: 0), json(size: Release.largest + 1), json(prerelease: true),
                json(url: "http://github.com/me/app/releases/download/a.zip"), json(url: "https://example.com/me/app/releases/download/a.zip"), json(url: "https://github.com/other/app/releases/download/a.zip"), Data("[]".utf8)] {
      #expect(Release(bad, repo: "me/app") == nil)
    }
  }
}
