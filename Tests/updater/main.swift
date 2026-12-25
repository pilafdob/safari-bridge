import Foundation
// updater-test <installed app> <zip> <tag>   Updates the app at that path from a local file, as if it came from GitHub.
let a = CommandLine.arguments, app = URL(fileURLWithPath: a[1]), zip = URL(fileURLWithPath: a[2]), tag = a[3]
let json = try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "assets": [["name": Release.file, "size": 1, "browser_download_url": "https://github.com/me/app/releases/download/\(tag)/a.zip"]]])
let source = UpdateSource(latest: { Release(json, repo: "me/app")! }, download: { _, to in try FileManager.default.copyItem(at: zip, to: to) })
let updater = Updater(app: app, version: "0.1.0", trust: Trust.own!, source: source)
var restarted = false; updater.relaunch = { restarted = true }
await updater.check(); print("check:", updater.state); await updater.install(); print(restarted ? "installed" : "not installed: \(updater.state)")
