// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LocalPackageTestOnly",
    targets: [
        .target(name: "Kit"),
        .executableTarget(name: "App", dependencies: ["Kit"]),
        .executableTarget(name: "Tool", dependencies: ["Kit"]),
        .testTarget(name: "KitTests", dependencies: ["Kit"]),
    ]
)
