import Configuration
import Foundation
@testable import PeripheryKit
import Shared
import SystemPackage
@testable import TestShared
import XCTest

/// A package built for real with a local package beside it, one under it, and one beside it that only these two
/// depend on. `Fetched` has the source of `Beside` and is a repository SwiftPM checks out in the scratch path.
final class SPMLocalPackageOutsideTest: SPMSourceGraphTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-local-package")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    private func write(_ contents: String, to path: String) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }

    private func writePackage(_ module: String, at path: String, dependencies: [(path: String, module: String)] = [], fetched: String? = nil, source: String) throws {
        var packages = dependencies.map { #".package(path: "\#($0.path)")"# }
        var modules = dependencies.map(\.module)
        if let fetched {
            packages.append(#".package(url: "\#(directory.appendingPathComponent(fetched).path)", exact: "1.0.0")"#)
            modules.append(fetched)
        }
        let products = modules.map { #".product(name: "\#($0)", package: "\#($0)")"# }.joined(separator: ", ")
        try write("""
        // swift-tools-version:5.9
        import PackageDescription

        let package = Package(
            name: "\(module)",
            products: [.library(name: "\(module)", targets: ["\(module)"])],
            dependencies: [\(packages.joined(separator: ", "))],
            targets: [.target(name: "\(module)", dependencies: [\(products)])]
        )
        """, to: "\(path)/Package.swift")
        try write(source, to: "\(path)/Sources/\(module)/\(module).swift")
    }

    /// A dependency with a function, a type and a protocol.
    private func dependencySource(_ module: String) -> String {
        """
        public func call\(module)() {}
        public func unused\(module)() {}
        public struct \(module)Value { public init() {} }
        public protocol \(module)Requirement { func required() }
        """
    }

    /// Two files of the root package: one uses the dependency and conforms to its protocol, the other only imports it.
    private func writeUses(of module: String) throws {
        try write("""
        import \(module)

        // periphery:ignore
        func enter\(module)() {
            call\(module)()
            let conforming: any \(module)Requirement = \(module)Conforming()
            conforming.required()
            \(module)Value().extended()
        }

        struct \(module)Conforming: \(module)Requirement {
            func required() {}
            func unusedMember() {}
        }

        extension \(module)Value {
            func extended() {}
            public func unusedExtended() {}
        }
        """, to: "Root/Sources/Root/Uses\(module).swift")
        try write("""
        import \(module)

        // periphery:ignore
        func ignored\(module)() {}
        """, to: "Root/Sources/Root/Imports\(module).swift")
    }

    /// The results in the files of the root package that use the dependency, without its name.
    private func results(using module: String) -> Set<String> {
        Set(Self.results.compactMap { result in
            let location = result.declaration.location
            guard let file = location.file.path.lastComponent?.string, file.hasSuffix("\(module).swift") else { return nil }

            return "\(result.annotation.name) \(result.declaration.name ?? "") \(file):\(location.line)".replacingOccurrences(of: module, with: "")
        })
    }

    private var scannedFiles: Set<String> {
        Set(Self.plan.sourceFiles.keys.compactMap { $0.path.lastComponent?.string })
    }

    func testPackagesOutsideTheRoot_areNotScanned_andAreUsedLikeAFetchedDependency() throws {
        try writePackage("Deep", at: "Deep", source: "public func deep() {}\npublic func unusedDeep() {}")
        try writePackage("Beside", at: "Beside", dependencies: [("../Deep", "Deep")], source: dependencySource("Beside"))
        try write("""
        import Deep

        // periphery:ignore
        func useDeep() { deep() }
        """, to: "Beside/Sources/Beside/BesideUsesDeep.swift")
        try writePackage("Fetched", at: "Fetched", source: dependencySource("Fetched"))
        let repository = FilePath(directory.path).appending("Fetched")
        for arguments in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "commit", "-q", "-m", "init"], ["-c", "tag.gpgsign=false", "tag", "1.0.0"]] {
            _ = try Git.run(arguments, in: repository)
        }
        try writePackage("Under", at: "Root/Local/Under", dependencies: [("../../../Deep", "Deep")], source: """
        import Deep

        public func under() { deep() }
        public func unusedUnder() {}
        """)
        try writePackage("Root", at: "Root", dependencies: [("../Beside", "Beside"), ("Local/Under", "Under")], fetched: "Fetched", source: """
        import Under

        public func unusedRoot() {
            under()
        }
        """)
        try writeUses(of: "Beside")
        try writeUses(of: "Fetched")
        let root = FilePath(directory.path).appending("Root")
        let expectedFiles: Set = ["Root.swift", "Under.swift", "UsesBeside.swift", "ImportsBeside.swift", "UsesFetched.swift", "ImportsFetched.swift"]
        // The clone of the temporary repository does not go to the cache SwiftPM shares between packages.
        let build = Configuration()
        build.buildArguments = ["--disable-dependency-cache"]

        Self.build(projectPath: root, configuration: build)

        XCTAssertEqual(scannedFiles, expectedFiles)
        XCTAssertEqual(Self.plan.indexExcludedModules, [])

        for systemImports in [false, true] {
            let configuration = Configuration()
            configuration.enableUnusedSystemImports = systemImports
            index(configuration: configuration)

            XCTAssertEqual(results(using: "Beside"), results(using: "Fetched"))
            XCTAssertEqual(results(using: "Beside"), ["unused unusedMember() Uses.swift:13", "unused unusedExtended() Uses.swift:18"])
            XCTAssertEqual(
                Set(Self.results.filter { ["Root.swift", "Under.swift"].contains($0.declaration.location.file.path.lastComponent?.string) }.compactMap(\.declaration.name)),
                ["unusedRoot()", "under()", "unusedUnder()"]
            )
        }

        let skipBuild = Configuration()
        skipBuild.skipBuild = true
        Self.build(projectPath: root, configuration: skipBuild)
        XCTAssertEqual(scannedFiles, expectedFiles)

        let configuredStore = Configuration()
        configuredStore.skipBuild = true
        configuredStore.indexStorePath = Array(Self.plan.indexStorePaths)
        Self.build(projectPath: root, configuration: configuredStore)
        XCTAssertEqual(scannedFiles, expectedFiles)

        let including = Configuration()
        including.skipBuild = true
        including.includeLocalPackages = ["../Beside"]
        Self.build(projectPath: root, configuration: including)
        XCTAssertEqual(scannedFiles, expectedFiles.union(["Beside.swift", "BesideUsesDeep.swift"]))
        index()
        let inBeside = Self.results.filter { $0.declaration.location.file.path.lastComponent?.string.hasPrefix("Beside") ?? false }
        XCTAssertEqual(inBeside.compactMap(\.declaration.name), ["unusedBeside()"])
    }
}
