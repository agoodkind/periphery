// swift-tools-version:6.0
import Foundation
import PackageDescription

// IndexStore and CIndexStore are vendored from swift-index-store (Apache 2.0, Sources/IndexStore/LICENSE):
// they link the toolchain's libIndexStore, found here as swift-index-store's own manifest does.
#if os(macOS)
    func xcodeDeveloperPath() -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        process.arguments = ["-p"]
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
        } catch {
            fatalError("xcode-select -p failed: \(error)")
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let path = String(bytes: data, encoding: .utf8) else {
            fatalError("xcode-select -p returned a non-UTF-8 path")
        }

        return path.trimmingCharacters(in: .newlines)
    }

    let indexStoreLibDir = "\(xcodeDeveloperPath())/Toolchains/XcodeDefault.xctoolchain/usr/lib"
#else
    func linuxToolchainLibraryDirectory(containing library: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swiftc", "-print-target-info"]
        let stdout = Pipe()
        process.standardOutput = stdout
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "periphery.Package",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "swiftc -print-target-info exited with status \(process.terminationStatus)"]
            )
        }

        let targetInfo = try JSONSerialization.jsonObject(with: stdout.fileHandleForReading.readDataToEndOfFile()) as? [String: Any]
        let paths = targetInfo?["paths"] as? [String: Any]
        var candidates: [String] = (paths?["runtimeLibraryPaths"] as? [String]) ?? []
        if let runtimeResourcePath = paths?["runtimeResourcePath"] as? String {
            let url = URL(fileURLWithPath: runtimeResourcePath).resolvingSymlinksInPath()
            candidates.append(url.path)
            candidates.append(url.deletingLastPathComponent().path)
            candidates.append(url.deletingLastPathComponent().deletingLastPathComponent().path)
        }
        if let directory = candidates.first(where: { FileManager.default.fileExists(atPath: "\($0)/\(library)") }) {
            return directory
        }
        throw NSError(
            domain: "periphery.Package",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Could not locate \(library) from swiftc -print-target-info"]
        )
    }

    let indexStoreLibDir = try linuxToolchainLibraryDirectory(containing: "libIndexStore.so")
#endif

let indexStoreLinkerSettings: [LinkerSetting] = [
    .unsafeFlags(["-L\(indexStoreLibDir)"]),
    .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", indexStoreLibDir]),
]

var dependencies: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-system", from: "1.0.0"),
    .package(url: "https://github.com/jpsim/Yams", from: "6.0.0"),
    .package(url: "https://github.com/tadija/AEXML", from: "4.0.0"),
    .package(url: "https://github.com/apple/swift-argument-parser", from: "1.0.0"),
    .package(url: "https://github.com/apple/swift-syntax", from: "604.0.0"),
]

#if os(macOS)
    dependencies.append(
        .package(
            url: "https://github.com/tuist/xcodeproj",
            from: "9.17.6"
        )
    )
#endif

var frontendDependencies: [PackageDescription.Target.Dependency] = [
    .target(name: "CStdio"),
    .target(name: "Shared"),
    .target(name: "Configuration"),
    .target(name: "Fix"),
    .target(name: "Logger"),
    .target(name: "SourceGraph"),
    .target(name: "Indexer"),
    .target(name: "PeripheryKit"),
    .target(name: "ProjectDrivers"),
    .product(name: "ArgumentParser", package: "swift-argument-parser"),
    .target(name: "FilenameMatcher"),
    .product(name: "SystemPackage", package: "swift-system"),
]

var projectDriverDependencies: [PackageDescription.Target.Dependency] = [
    .target(name: "Extensions"),
    .target(name: "Configuration"),
    .target(name: "Logger"),
    .target(name: "SourceGraph"),
    .target(name: "Shared"),
    .target(name: "Indexer"),
    .target(name: "IndexStore"),
    .product(name: "SystemPackage", package: "swift-system"),
]

#if os(macOS)
    frontendDependencies.append(.target(name: "XcodeSupport"))
    projectDriverDependencies.append(.target(name: "XcodeSupport"))
#endif

/// Targets converted to the Swift 6 language mode; the others still build in the Swift 5 mode.
let swift6: [SwiftSetting] = [.swiftLanguageMode(.v6)]

var targets: [PackageDescription.Target] = [
    .executableTarget(
        name: "Frontend",
        dependencies: frontendDependencies,
        swiftSettings: swift6
    ),
    .target(
        name: "FilenameMatcher",
        exclude: ["LICENSE.md"]
    ),
    .target(
        name: "Configuration",
        dependencies: [
            .target(name: "Extensions"),
            .target(name: "Shared"),
            .product(name: "Yams", package: "Yams"),
            .product(name: "SystemPackage", package: "swift-system"),
            .target(name: "FilenameMatcher"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "Extensions",
        dependencies: [
            .product(name: "SystemPackage", package: "swift-system"),
            .target(name: "FilenameMatcher"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "Fix",
        dependencies: [
            .target(name: "Extensions"),
            .target(name: "PeripheryKit"),
            .target(name: "Shared"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        swiftSettings: swift6
    ),
    .target(name: "CStdio"),
    .target(name: "CIndexStore"),
    .target(
        name: "IndexStore",
        dependencies: [.target(name: "CIndexStore")],
        exclude: ["LICENSE", "NOTICE"],
        linkerSettings: indexStoreLinkerSettings
    ),
    .target(name: "Logger", dependencies: [.target(name: "CStdio")], swiftSettings: swift6),
    .target(
        name: "PeripheryKit",
        dependencies: [
            .target(name: "Extensions"),
            .target(name: "Configuration"),
            .target(name: "Logger"),
            .target(name: "SourceGraph"),
            .target(name: "Shared"),
            .product(name: "SystemPackage", package: "swift-system"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
            .product(name: "SwiftParser", package: "swift-syntax"),
            .target(name: "FilenameMatcher"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "Indexer",
        dependencies: [
            .target(name: "SyntaxAnalysis"),
            .target(name: "Configuration"),
            .target(name: "Logger"),
            .target(name: "SourceGraph"),
            .target(name: "Shared"),
            .target(name: "IndexStore"),
            .product(name: "AEXML", package: "AEXML"),
            .product(name: "SystemPackage", package: "swift-system"),
            .target(name: "FilenameMatcher"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "ProjectDrivers",
        dependencies: projectDriverDependencies,
        swiftSettings: swift6
    ),
    .target(
        name: "SyntaxAnalysis",
        dependencies: [
            .target(name: "Extensions"),
            .target(name: "SourceGraph"),
            .target(name: "Shared"),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
            .product(name: "SwiftParser", package: "swift-syntax"),
            .product(name: "SwiftIfConfig", package: "swift-syntax"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "SourceGraph",
        dependencies: [
            .target(name: "Configuration"),
            .target(name: "Logger"),
            .product(name: "SystemPackage", package: "swift-system"),
            .target(name: "Shared"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "Shared",
        dependencies: [
            .target(name: "CStdio"),
            .target(name: "Extensions"),
            .target(name: "Logger"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        swiftSettings: swift6
    ),
    .target(
        name: "TestShared",
        dependencies: [
            .target(name: "PeripheryKit"),
            .target(name: "ProjectDrivers"),
            .target(name: "Configuration"),
            .target(name: "Indexer"),
            .target(name: "Logger"),
            .target(name: "Shared"),
            .target(name: "SourceGraph"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        path: "Tests/Shared"
    ),
    .testTarget(
        name: "PeripheryTests",
        dependencies: [
            .target(name: "TestShared"),
            .product(name: "Yams", package: "Yams"),
            .target(name: "PeripheryKit"),
            .target(name: "Fix"),
            .target(name: "Configuration"),
            .target(name: "Extensions"),
            .target(name: "Indexer"),
            .target(name: "Logger"),
            .target(name: "ProjectDrivers"),
            .target(name: "Shared"),
            .target(name: "SourceGraph"),
            .target(name: "SyntaxAnalysis"),
            .target(name: "IndexStore", condition: .when(platforms: [.macOS])),
            .product(name: "SwiftSyntax", package: "swift-syntax"),
            .product(name: "SwiftParser", package: "swift-syntax"),
            .target(name: "FilenameMatcher"),
            .product(name: "SystemPackage", package: "swift-system"),
        ]
    ),
    .testTarget(
        name: "FrontendTests",
        dependencies: [
            .target(name: "TestShared"),
            .target(name: "Frontend"),
            .target(name: "Configuration"),
            .target(name: "PeripheryKit"),
            .target(name: "Shared"),
            .target(name: "Logger"),
            .target(name: "Extensions"),
            .target(name: "ProjectDrivers"),
            .product(name: "ArgumentParser", package: "swift-argument-parser"),
            .product(name: "SystemPackage", package: "swift-system"),
        ]
    ),
    .testTarget(
        name: "FilenameMatcherTests",
        dependencies: [
            .target(name: "FilenameMatcher"),
        ]
    ),
    .testTarget(
        name: "SPMTests",
        dependencies: [
            .target(name: "TestShared"),
            .target(name: "PeripheryKit"),
            .target(name: "Configuration"),
            .target(name: "Indexer"),
            .target(name: "ProjectDrivers"),
            .target(name: "Shared"),
            .target(name: "SourceGraph"),
            .target(name: "IndexStore"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        exclude: ["CrossBundleProject", "SPMHyphenatedProject", "SPMLocalizedStringProject", "SPMProject", "SPMProjectMacOS"]
    ),
    .testTarget(
        name: "AccessibilityTests",
        dependencies: [
            .target(name: "TestShared"),
            .target(name: "PeripheryKit"),
            .target(name: "Configuration"),
            .product(name: "SystemPackage", package: "swift-system"),
        ],
        exclude: ["AccessibilityProject"]
    ),
]

#if os(macOS)
    targets.append(contentsOf: [
        .target(
            name: "XcodeSupport",
            dependencies: [
                .target(name: "Configuration"),
                .target(name: "Logger"),
                .target(name: "SourceGraph"),
                .target(name: "Shared"),
                .product(name: "XcodeProj", package: "XcodeProj"),
                .product(name: "SystemPackage", package: "swift-system"),
            ],
            swiftSettings: swift6
        ),
        .testTarget(
            name: "XcodeTests",
            dependencies: [
                .target(name: "ProjectDrivers"),
                .target(name: "TestShared"),
                .target(name: "PeripheryKit"),
                .target(name: "XcodeSupport"),
                .target(name: "Configuration"),
                .target(name: "Extensions"),
                .target(name: "Indexer"),
                .target(name: "Logger"),
                .target(name: "Shared"),
                .product(name: "SystemPackage", package: "swift-system"),
            ],
            exclude: ["UIKitProject", "SwiftUIProject", "SyncedGroupProject", "GeneratedSymbolsProject"]
        ),
    ])
#endif

let package = Package(
    name: "Periphery",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "periphery", targets: ["Frontend"]),
        .library(name: "PeripheryKit", targets: ["PeripheryKit"]),
    ],
    dependencies: dependencies,
    targets: targets,
    swiftLanguageModes: [.v5]
)
