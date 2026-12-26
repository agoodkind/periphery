// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TestOnlyProject",
    targets: [
        .target(name: "AssetSupport"),
        .executableTarget(name: "App", dependencies: ["AssetSupport"]),
        .testTarget(name: "AppTests", dependencies: ["App"]),
    ]
)
