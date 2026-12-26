@testable import Configuration
import Foundation
import Logger
@testable import ProjectDrivers
import Shared
import SystemPackage
import TestShared
import XCTest

/// The local packages the Swift package driver leaves out of the scan: those outside the directory of the root package,
/// named by the workspace state of the build.
final class SPMLocalPackagesTest: XCTestCase {
    private struct UnusedShell: Shell {
        func exec(_ args: [String]) throws -> String {
            throw PeripheryError.shellCommandFailed(cmd: args, status: 1, output: "unexpected command")
        }
    }

    private var directory: FilePath!
    private var root: FilePath!

    override func setUpWithError() throws {
        directory = try XCTUnwrap(FilePath(makeTemporaryDirectory("periphery-local-packages").path).resolvingSymlinks())
        root = directory.appending("work/root")
        try makeDirectory(root)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: directory.string)
    }

    private func makeDirectory(_ path: FilePath) throws {
        try FileManager.default.createDirectory(atPath: path.string, withIntermediateDirectories: true)
    }

    private func makeFile(_ path: FilePath) throws -> FilePath {
        try makeDirectory(path.removingLastComponent())
        try Data().write(to: path.url)
        return path
    }

    private func writeState(_ json: String, in scratchPath: FilePath) throws {
        try makeDirectory(scratchPath)
        try json.write(toFile: scratchPath.appending("workspace-state.json").string, atomically: true, encoding: .utf8)
    }

    /// Writes the state of a build whose graph has these packages, by kind and path.
    private func writeState(_ packages: [(kind: String, path: FilePath)], in scratchPath: FilePath? = nil) throws {
        let dependencies = packages.map { kind, path in
            """
            {"packageRef": {"identity": "p", "kind": "\(kind)", "location": "\(path)", "name": "P"},
             "state": {"name": "\(kind)", "path": "\(path)"}, "subpath": "p"}
            """
        }
        try writeState(#"{"object": {"artifacts": [], "dependencies": [\#(dependencies.joined(separator: ","))]}, "version": 7}"#, in: scratchPath ?? root.appending(".build"))
    }

    private func localPackages(
        buildArguments: [String] = [],
        indexStorePaths: [FilePath] = [],
        everyVariant: Bool = false,
        mayHaveLocalPackages: Bool = true,
        including: [FilePath] = [],
        beforeReading: (SPMProjectDriver) throws -> Void = { _ in }
    ) throws -> (packages: LocalPackages, warnings: [String]) {
        let configuration = Configuration()
        configuration.buildArguments = buildArguments
        configuration.indexStorePath = indexStorePaths
        configuration.includeLocalPackages = including
        if everyVariant {
            configuration.everyVariant = true
            configuration.variantConfigurations = ["all"]
        }
        let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        let package = SPM.Package(path: root, configuration: configuration, shell: UnusedShell(), logger: logger)
        let driver = SPMProjectDriver(pkg: package, configuration: configuration, logger: logger)
        try beforeReading(driver)
        let scratchPaths = try driver.scratchPaths(indexStorePaths: Set(indexStorePaths), mayHaveLocalPackages: mayHaveLocalPackages).all
        return try driver.localPackages(scratchPaths: scratchPaths, mayHaveLocalPackages: mayHaveLocalPackages)
    }

    private func assertScanned(_ files: FilePath..., packages: LocalPackages, line: UInt = #line) {
        for file in files {
            XCTAssertFalse(Configuration().isIndexExcluded(file, buildDirectories: [], localPackages: packages), file.string, line: line)
        }
    }

    private func assertLeftOut(_ files: FilePath..., packages: LocalPackages, line: UInt = #line) {
        for file in files {
            XCTAssertTrue(Configuration().isIndexExcluded(file, buildDirectories: [], localPackages: packages), file.string, line: line)
        }
    }

    func testPackageOutsideTheRoot_isLeftOut_andPackageUnderItIsScanned() throws {
        try writeState([("fileSystem", directory.appending("work/dep")), ("fileSystem", root.appending("Local/In"))])

        let result = try localPackages()

        XCTAssertEqual(result.warnings, [])
        assertLeftOut(directory.appending("work/dep/Sources/Dep/Dep.swift"), packages: result.packages)
        assertScanned(
            root.appending("Sources/App/main.swift"),
            root.appending("Local/In/Sources/In/In.swift"),
            directory.appending("work/dep-other/File.swift"),
            packages: result.packages
        )
    }

    func testPackageHoldingTheRoot_isLeftOut_exceptTheRootAndThePackagesUnderIt() throws {
        try writeState([("fileSystem", directory), ("fileSystem", root.appending("Local/In"))])

        let packages = try localPackages().packages

        assertLeftOut(directory.appending("Sources/Library/Library.swift"), directory.appending("work/Other.swift"), packages: packages)
        assertScanned(root.appending("Sources/App/main.swift"), root.appending("Local/In/Sources/In/In.swift"), packages: packages)
    }

    func testFileOfAPackageOutsideTheRoot_isNotExcludedByPattern() throws {
        try writeState([("fileSystem", directory.appending("work/dep"))])
        let packages = try localPackages().packages
        let configuration = Configuration()
        configuration.indexExclude = ["**/*.swift"]
        configuration.buildFilenameMatchers()

        XCTAssertFalse(configuration.isIndexExcludedByPattern(directory.appending("work/dep/Dep.swift"), buildDirectories: [], localPackages: packages))
        XCTAssertTrue(configuration.isIndexExcludedByPattern(root.appending("App.swift"), buildDirectories: [], localPackages: packages))
    }

    func testPackageThroughASymbolicLink_isLeftOutAsWrittenAndResolved() throws {
        let file = try makeFile(directory.appending("elsewhere/dep/Dep.swift"))
        let link = directory.appending("work/link")
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: directory.appending("elsewhere/dep").string)
        try writeState([("fileSystem", link)])

        let packages = try localPackages().packages

        assertLeftOut(file, link.appending("Dep.swift"), packages: packages)
    }

    func testFilesNamedThroughASymbolicLinkToTheirParent_areJudgedByTheirResolvedPath() throws {
        let link = directory.appending("alias")
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: directory.appending("work").string)
        _ = try makeFile(directory.appending("work/Library.swift"))
        _ = try makeFile(root.appending("App.swift"))
        try writeState([("fileSystem", link)])

        let packages = try localPackages().packages

        assertLeftOut(link.appending("Library.swift"), directory.appending("work/Library.swift"), packages: packages)
        assertScanned(link.appending("root/App.swift"), root.appending("App.swift"), packages: packages)
    }

    func testPackageLinkedUnderTheRoot_isScanned() throws {
        let file = try makeFile(directory.appending("elsewhere/dep/Dep.swift"))
        let link = root.appending("Linked")
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: directory.appending("elsewhere/dep").string)
        try writeState([("fileSystem", link), ("fileSystem", directory.appending("work/dep"))])

        assertScanned(file, link.appending("Dep.swift"), packages: try localPackages().packages)
    }

    func testDependenciesThatAreFetched_areNotLocalPackages() throws {
        let repository = directory.appending("work/repository")
        try writeState([("localSourceControl", repository), ("remoteSourceControl", repository), ("registry", repository)])

        XCTAssertEqual(try localPackages().packages.outside, [])
    }

    func testConfiguredIndexStore_readsTheStateOfItsBuild() throws {
        let scratch = directory.appending("scratch")
        let derivedData = directory.appending("DerivedData")
        try writeState([("fileSystem", directory.appending("work/a"))], in: scratch)
        try writeState([("fileSystem", directory.appending("work/b"))], in: derivedData.appending("SourcePackages"))

        let result = try localPackages(indexStorePaths: [scratch.appending("out"), derivedData.appending("Index.noindex/DataStore")])

        XCTAssertEqual(result.warnings, [])
        assertLeftOut(directory.appending("work/a/A.swift"), directory.appending("work/b/B.swift"), packages: result.packages)
    }

    func testScratchPathHoldingThePackage_isStillReadForTheLocalPackages() throws {
        try writeState([("fileSystem", directory.appending("work/dep"))], in: directory)

        let result = try localPackages(buildArguments: ["--scratch-path", directory.string])

        assertLeftOut(directory.appending("work/dep/Dep.swift"), packages: result.packages)
        assertScanned(root.appending("App.swift"), packages: result.packages)
    }

    func testEveryVariant_readsTheStateOfEachVariant() throws {
        let result = try localPackages(everyVariant: true) { driver in
            for (index, build) in try driver.builds().enumerated() {
                try self.writeState([("fileSystem", self.directory.appending("work/dep\(index)"))], in: XCTUnwrap(build.scratchPath))
            }
        }

        XCTAssertEqual(result.warnings, [])
        assertLeftOut(directory.appending("work/dep0/Dep.swift"), directory.appending("work/dep1/Dep.swift"), packages: result.packages)
    }

    func testMissingState_warnsNamingTheScratchPath() throws {
        let warnings = try localPackages().warnings

        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.contains("'\(root.appending(".build"))'") ?? false, "\(warnings)")
    }

    private func assertRefused(_ paths: [FilePath], indexStorePaths: [FilePath] = [], naming expected: String..., line: UInt = #line) {
        XCTAssertThrowsError(try localPackages(indexStorePaths: indexStorePaths, including: paths), line: line) { error in
            guard case let PeripheryError.usageError(message) = error else { return XCTFail("\(error)", line: line) }

            for text in ["'include_local_packages'"] + expected {
                XCTAssertTrue(message.contains(text), message, line: line)
            }
        }
    }

    func testIncludedPackage_isScannedAlone() throws {
        let (dep, deep) = (directory.appending("work/dep"), directory.appending("work/deep"))
        try writeState([("fileSystem", dep), ("fileSystem", deep)])

        for path in ["../dep", "../dep/", "./../dep", dep] {
            let packages = try localPackages(including: [path]).packages

            assertScanned(dep.appending("Dep.swift"), root.appending("App.swift"), packages: packages)
            assertLeftOut(deep.appending("Deep.swift"), packages: packages)
        }
    }

    func testIncludedPackageUnderTheRoot_isAcceptedWithoutEffect() throws {
        try writeState([("fileSystem", root.appending("Local/In")), ("fileSystem", directory.appending("work/dep"))])

        XCTAssertEqual(try localPackages(including: ["Local/In"]).packages.outside, try localPackages().packages.outside)
    }

    func testIncludedPackageHoldingTheRoot_isScanned_exceptTheOtherPackagesItHolds() throws {
        try writeState([("fileSystem", directory), ("fileSystem", directory.appending("work/dep"))])

        let packages = try localPackages(including: ["../.."]).packages

        assertScanned(directory.appending("Sources/Library/Library.swift"), root.appending("App.swift"), packages: packages)
        assertLeftOut(directory.appending("work/dep/Dep.swift"), packages: packages)
    }

    func testIncludedPackageThroughASymbolicLink_matchesTheResolvedPath() throws {
        let target = directory.appending("elsewhere/dep")
        let file = try makeFile(target.appending("Dep.swift"))
        let link = directory.appending("work/link")
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: target.string)

        for (written, listed) in [(link, target), (target, link), (link, link)] {
            try writeState([("fileSystem", written)])

            assertScanned(file, written.appending("Dep.swift"), packages: try localPackages(including: [listed]).packages)
        }
    }

    func testIncludedPathThatIsNoLocalPackage_isRefusedNamingItAndTheKnownOnes() throws {
        let dep = directory.appending("work/dep")
        try writeState([("fileSystem", dep), ("remoteSourceControl", directory.appending("work/remote"))])

        assertRefused(["../dep", "../deb"], naming: "'../deb'", "'\(dep)'")
        assertRefused(["../dep/Sources"], naming: "'../dep/Sources'")
        assertRefused(["../remote"], naming: "'../remote'")
        try writeState([(kind: String, path: FilePath)]())
        assertRefused(["../dep"], naming: "'../dep'", "none")
    }

    func testIncludedPackageWithoutState_isRefused() {
        assertRefused(["../dep"], naming: "'../dep'", "'\(root.appending(".build"))'")
        assertRefused(["../dep"], indexStorePaths: [directory.appending("store")], naming: "'../dep'", "index store")
    }

    func testIncludedPackage_isKnownWhenOneBuildHasIt() throws {
        let packages = try localPackages(everyVariant: true, including: ["../dep"]) { driver in
            let scratchPaths = try driver.builds().compactMap(\.scratchPath)
            try self.writeState([("fileSystem", self.directory.appending("work/dep"))], in: XCTUnwrap(scratchPaths.first))
            try self.writeState([(kind: String, path: FilePath)](), in: XCTUnwrap(scratchPaths.last))
        }.packages

        assertScanned(directory.appending("work/dep/Dep.swift"), packages: packages)
    }

    func testIncludedPackage_isCheckedAgainstTheDependenciesThatAreUnderstood() throws {
        let state = root.appending(".build/workspace-state.json")
        try writeState("not JSON", in: root.appending(".build"))
        assertRefused(["../dep"], naming: "'../dep'", "cannot read '\(state)'")

        try writeState([("fileSystem", directory.appending("work/dep")), ("unheardOf", directory.appending("work/strange"))])
        assertScanned(directory.appending("work/dep/Dep.swift"), packages: try localPackages(including: ["../dep"]).packages)
        assertRefused(["../strange"], naming: "'../strange'", "unknown kind 'unheardOf'")
    }

    func testUnreadableState_warnsNamingTheFile() throws {
        for state in ["not JSON", "{}", #"{"object": {"dependencies": [{"state": {}}]}}"#] {
            try writeState(state, in: root.appending(".build"))

            let result = try localPackages()

            XCTAssertEqual(result.packages.outside, [], state)
            XCTAssertEqual(result.warnings.count, 1, state)
            XCTAssertTrue(result.warnings.first?.contains("cannot read '\(root.appending(".build/workspace-state.json"))'") ?? false, "\(result.warnings)")
        }
    }

    func testDependencyThatIsNotUnderstood_isWarnedAbout_andTheOthersAreKept() throws {
        try writeState(#"""
        {"object": {"dependencies": [
            {"packageRef": {"identity": "strange", "kind": "unheardOf"}, "state": {"path": "/strange"}},
            {"packageRef": {"identity": "relative", "kind": "fileSystem"}, "state": {"path": "../relative"}},
            {"packageRef": {"identity": "pathless", "kind": "fileSystem"}},
            {"packageRef": {"identity": "dep", "kind": "fileSystem"}, "state": {"path": "\#(directory.appending("work/dep"))"}}
        ]}}
        """#, in: root.appending(".build"))

        let result = try localPackages()

        XCTAssertEqual(result.packages.outside, [directory.appending("work/dep")])
        XCTAssertEqual(result.warnings.count, 3)
        for (warning, name) in zip(result.warnings, ["'strange' has the unknown kind 'unheardOf'", "'relative'", "'pathless'"]) {
            XCTAssertTrue(warning.contains(name), warning)
        }
    }

    func testWithoutLocalPackages_aStateMissingOrUnreadableIsNotWarnedAbout() throws {
        XCTAssertEqual(try localPackages(mayHaveLocalPackages: false).warnings, [])

        try writeState("not JSON", in: root.appending(".build"))
        XCTAssertEqual(try localPackages(mayHaveLocalPackages: false).warnings, [])
    }

    func testDescription_tellsWhetherThePackageMayHaveLocalPackages() throws {
        func mayHaveLocalPackages(_ dependencies: String) throws -> Bool {
            try JSONDecoder().decode(PackageDescription.self, from: Data(#"{"name": "A", "targets": []\#(dependencies)}"#.utf8)).mayHaveLocalPackages
        }

        XCTAssertFalse(try mayHaveLocalPackages(#", "dependencies": []"#))
        XCTAssertFalse(try mayHaveLocalPackages(#", "dependencies": [{"identity": "b", "type": "sourceControl"}]"#))
        XCTAssertTrue(try mayHaveLocalPackages(#", "dependencies": [{"identity": "b", "type": "sourceControl"}, {"identity": "c", "type": "fileSystem", "path": "/c"}]"#))
        XCTAssertTrue(try mayHaveLocalPackages(""))
    }
}
