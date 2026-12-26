#if os(macOS)
    import Configuration
    import Foundation
    @testable import Indexer
    import IndexStore
    import Logger
    @testable import PeripheryKit
    import Shared
    @testable import SourceGraph
    import SystemPackage
    import TestShared
    import XCTest

    /// One file compiled for two variants where a typealias resolves to a different type, as `UIImage` and `NSImage`
    /// on two platforms: each store holds an extension of its own type at the same location.
    final class VariantExtensionTwinsTest: XCTestCase {
        private static let sources = [
            "main.swift": """
            Alias().used()
            """,
            "Alias.swift": """
            struct VariantA {}
            struct VariantB {}

            #if VARIANT_B
                typealias Alias = VariantB
            #else
                typealias Alias = VariantA
            #endif

            extension Alias {
                func used() {}
            }
            """,
        ]

        private var directory: URL!

        override func setUpWithError() throws {
            directory = try makeTemporaryDirectory("VariantExtensionTwinsTest")
            for (name, contents) in Self.sources {
                _ = try writeFile(contents + "\n", named: name, in: directory)
            }
        }

        override func tearDownWithError() throws {
            try FileManager.default.removeItem(at: directory)
        }

        func testExtensionsOfEachVariantAreUsed() throws {
            let described = try scan().map { result in
                let location = result.declaration.location
                return "\(result.annotation) \(result.declaration.name) \(location.file.path.lastComponent?.string ?? ""):\(location.line)"
            }.sorted()

            XCTAssertEqual(described, [])
        }

        // MARK: - Private

        private func scan() throws -> [ScanResult] {
            let storeA = try compile(into: "storeA", conditions: [])
            let storeB = try compile(into: "storeB", conditions: ["VARIANT_B"])

            let configuration = Configuration()
            // Both stores index the same module: without every_variant, which twin wins depends on the indexing order.
            configuration.everyVariant = true
            configuration.buildFilenameMatchers()
            let logger = Logger(quiet: true, verbose: false, colorMode: .never)
            let swiftVersion = try SwiftVersion(shell: ShellImpl(logger: logger))
            let plan = try IndexPlan(sourceFiles: sourceFiles(in: [storeA, storeB]), indexStorePaths: [storeA, storeB])
            let graph = SourceGraph(configuration: configuration, logger: logger)

            try IndexPipeline(
                plan: plan,
                graph: SourceGraphMutex(graph: graph),
                logger: logger.contextualized(with: "index"),
                configuration: configuration,
                swiftVersion: swiftVersion
            ).perform()
            try SourceGraphMutatorRunner(graph: graph, logger: logger, configuration: configuration, swiftVersion: swiftVersion).perform()

            return ScanResultBuilder.build(for: graph, configuration: configuration)
        }

        private func compile(into name: String, conditions: [String]) throws -> FilePath {
            let store = directory.appendingPathComponent(name)
            let output = directory.appendingPathComponent("\(name)-objects")
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let files = Self.sources.keys.sorted().map { directory.appendingPathComponent($0).path }
            let swiftc = Process()
            swiftc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
            swiftc.currentDirectoryURL = output
            swiftc.arguments = ["swiftc", "-c", "-module-name", "Twins", "-index-store-path", store.path]
                + conditions.flatMap { ["-D", $0] } + files
            try swiftc.run()
            swiftc.waitUntilExit()
            XCTAssertEqual(swiftc.terminationStatus, 0)
            return FilePath(store.path)
        }

        private func sourceFiles(in stores: [FilePath]) throws -> [SourceFile: [IndexUnit]] {
            var unitsByFile: [FilePath: [IndexUnit]] = [:]
            for path in stores {
                let store = try IndexStore(path: path.string)
                for unit in store.readUnits().units where !unit.isSystem && !unit.mainFile.isEmpty {
                    unitsByFile[FilePath(unit.mainFile), default: []].append(IndexUnit(store: store, unit: unit))
                }
            }
            return Dictionary(uniqueKeysWithValues: unitsByFile.map { (SourceFile(path: $0.key, modules: ["Twins"]), $0.value) })
        }
    }
#endif
