import Configuration
import Foundation
import Logger
@testable import ProjectDrivers
import Shared
import SystemPackage
import TestShared
import XCTest

/// The scratch paths the Swift package driver leaves out of the scan, wherever they are: SwiftPM checks out the
/// dependencies there, and the default `index_exclude` only matches a scratch path named `.build`.
final class SPMScratchPathTest: XCTestCase {
    private struct UnusedShell: Shell {
        func exec(_ args: [String]) throws -> String {
            throw PeripheryError.shellCommandFailed(cmd: args, status: 1, output: "unexpected command")
        }
    }

    private var root: FilePath!

    override func setUpWithError() throws {
        root = try FilePath(makeTemporaryDirectory("periphery-spm-scratch").path)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: root.string)
    }

    private func scratchPaths(
        buildArguments: [String] = [],
        indexStorePaths: [FilePath] = [],
        everyVariant: Bool = false,
        mayHaveLocalPackages: Bool = true
    ) throws -> (paths: Set<FilePath>, warnings: [String]) {
        let configuration = Configuration()
        configuration.buildArguments = buildArguments
        configuration.indexStorePath = indexStorePaths
        if everyVariant {
            configuration.everyVariant = true
            configuration.variantConfigurations = ["all"]
        }
        let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        let driver = SPMProjectDriver(pkg: SPM.Package(configuration: configuration, shell: UnusedShell(), logger: logger), configuration: configuration, logger: logger)
        let result = try driver.scratchPaths(indexStorePaths: Set(indexStorePaths), mayHaveLocalPackages: mayHaveLocalPackages)
        return (result.paths, result.warnings)
    }

    private func realPath(_ path: FilePath) throws -> FilePath {
        let resolved = try XCTUnwrap(realpath(path.string, nil))
        defer { free(resolved) }
        return FilePath(String(cString: resolved))
    }

    /// Writes the workspace state SwiftPM keeps at the root of a scratch path.
    private func makeWorkspace(at path: FilePath) throws {
        try FileManager.default.createDirectory(atPath: path.string, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path.appending("workspace-state.json").string, contents: Data("{}".utf8))
    }

    func testScratchPathOutsideThePackage_isLeftOut() throws {
        let scratch = root.appending("scratch")

        let result = try scratchPaths(buildArguments: ["--scratch-path", scratch.string, "-Xswiftc", "-DFLAG"])

        XCTAssertTrue(result.paths.contains(scratch))
        XCTAssertEqual(result.warnings, [])
    }

    func testScratchPathGivenRelativeToThePackageOrAsBuildPath_isLeftOut() throws {
        let relative = try scratchPaths(buildArguments: ["--scratch-path=../periphery-scratch"])
        let buildPath = try scratchPaths(buildArguments: ["--build-path", root.appending("build").string])

        XCTAssertTrue(relative.paths.contains(FilePath.current.appending("../periphery-scratch").lexicallyNormalized()))
        XCTAssertTrue(buildPath.paths.contains(root.appending("build")))
    }

    func testWithoutAScratchPath_theBuildDirectoryIsLeftOut() throws {
        XCTAssertTrue(try scratchPaths().paths.contains(FilePath.current.appending(".build").lexicallyNormalized()))
    }

    func testScratchPathThroughASymbolicLink_isLeftOutAsWrittenAndResolved() throws {
        let real = root.appending("real")
        let link = root.appending("link")
        try FileManager.default.createDirectory(atPath: real.appending("scratch").string, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: real.string)

        let paths = try scratchPaths(buildArguments: ["--scratch-path", link.appending("scratch").string]).paths

        XCTAssertTrue(paths.contains(link.appending("scratch")))
        XCTAssertTrue(try paths.contains(realPath(real.appending("scratch"))))
    }

    func testEveryVariant_theScratchPathOfEachVariantIsLeftOut() throws {
        let scratch = root.appending("scratch")

        let paths = try scratchPaths(buildArguments: ["--scratch-path", scratch.string], everyVariant: true).paths
        let variants = paths.filter { $0.starts(with: scratch.appending("periphery-variants")) }

        XCTAssertEqual(variants.count, 2)
    }

    func testConfiguredIndexStore_leavesOutTheScratchPathHoldingIt() throws {
        let native = root.appending("native")
        let swiftBuild = root.appending("swiftbuild")
        try makeWorkspace(at: native)
        try makeWorkspace(at: swiftBuild)

        let result = try scratchPaths(indexStorePaths: [
            native.appending("arm64-apple-macosx/debug/index/store"),
            swiftBuild.appending("out"),
        ])

        XCTAssertTrue(result.paths.isSuperset(of: [native, swiftBuild]))
        XCTAssertEqual(result.warnings, [])
    }

    func testConfiguredIndexStoreThroughASymbolicLink_leavesOutTheScratchPathOfItsTarget() throws {
        let scratch = root.appending("scratch")
        let link = root.appending("store")
        try makeWorkspace(at: scratch)
        try FileManager.default.createDirectory(atPath: scratch.appending("out").string, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: scratch.appending("out").string)

        let result = try scratchPaths(indexStorePaths: [link])

        XCTAssertTrue(try result.paths.contains(realPath(scratch)))
        XCTAssertEqual(result.warnings, [])
    }

    func testConfiguredXcodeIndexStore_leavesOutTheSourcePackages() throws {
        let derivedData = root.appending("DerivedData")
        try makeWorkspace(at: derivedData.appending("SourcePackages"))

        let paths = try scratchPaths(indexStorePaths: [derivedData.appending("Index.noindex/DataStore")]).paths

        XCTAssertTrue(paths.contains(derivedData.appending("SourcePackages")))
    }

    func testConfiguredIndexStoreOutsideAScratchPath_warns() throws {
        let store = root.appending("store")

        let result = try scratchPaths(indexStorePaths: [store])

        XCTAssertEqual(result.paths, [])
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings[0].contains("'\(store)'"), result.warnings[0])
        XCTAssertTrue(result.warnings[0].contains("local packages outside the root package"), result.warnings[0])
    }

    func testConfiguredIndexStoreOutsideAScratchPath_withoutLocalPackages_warnsAboutTheCheckoutsOnly() throws {
        let warnings = try scratchPaths(indexStorePaths: [root.appending("store")], mayHaveLocalPackages: false).warnings

        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings[0].contains("The sources of the dependencies checked out"), warnings[0])
        XCTAssertFalse(warnings[0].contains("local packages"), warnings[0])
    }

    func testScratchPathHoldingThePackage_isNotLeftOutAndWarns() throws {
        let parent = FilePath.current.removingLastComponent()

        let result = try scratchPaths(buildArguments: ["--scratch-path", parent.string])

        XCTAssertEqual(result.paths, [])
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings[0].contains("'\(parent)'"), result.warnings[0])
    }
}
