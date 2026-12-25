// swift-tools-version: 6.2
// Only for `swift test`. The app itself is built by scripts/build.sh, because Swift packages can't make a Safari extension.
import PackageDescription

let package = Package(
  name: "SafariBridge",
  platforms: [.macOS("27.3")],
  targets: [
    .target(name: "BridgeCore", path: "Sources/BridgeCore"),
    .testTarget(name: "BridgeCoreTests", dependencies: ["BridgeCore"], path: "Tests/BridgeCoreTests"),
  ]
)
