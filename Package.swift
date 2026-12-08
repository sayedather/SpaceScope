// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "SpaceScope", platforms: [.macOS(.v14)], products: [.executable(name: "SpaceScope", targets: ["SpaceScope"])], targets: [.target(name: "SpaceCore"), .executableTarget(name: "SpaceScope", dependencies: ["SpaceCore"]), .testTarget(name: "SpaceCoreTests", dependencies: ["SpaceCore"])])
