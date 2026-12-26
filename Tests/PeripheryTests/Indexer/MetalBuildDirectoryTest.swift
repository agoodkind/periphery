import Configuration
import Foundation
@testable import Indexer
import Logger
import SourceGraph
import SystemPackage
import TestShared
import XCTest

/// The Metal sources of the dependencies a Swift package checks out in a scratch path that is not hidden, such as
/// `--scratch-path build`, are not the project's own.
final class MetalBuildDirectoryTest: XCTestCase {
    private var root: FilePath!

    override func setUpWithError() throws {
        // The project root is the current directory, whose path has no symbolic link.
        let directory = try makeTemporaryDirectory("periphery-metal-build").path
        let resolved = try XCTUnwrap(realpath(directory, nil))
        defer { free(resolved) }
        root = FilePath(String(cString: resolved))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: root.string)
    }

    private func write(_ source: String, to relativePath: String) throws {
        let path = root.appending(relativePath)
        try FileManager.default.createDirectory(atPath: path.removingLastComponent().string, withIntermediateDirectories: true)
        try source.write(toFile: path.string, atomically: true, encoding: .utf8)
    }

    func testMetalFunctionsInABuildDirectory_areNotDeclared() throws {
        try write("kernel void ownKernel() {}\n", to: "Sources/App/Shaders.metal")
        try write("kernel void dependencyKernel() {}\n", to: "build/checkouts/Dependency/Sources/Dependency/Shaders.metal")
        let configuration = Configuration()
        configuration.detectUnusedMetalFunctions = true
        configuration.buildFilenameMatchers()
        let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        let graph = SourceGraph(configuration: configuration, logger: logger)

        try MetalFunctionIndexer(
            root: root,
            buildDirectories: [root.appending("build")],
            graph: SourceGraphMutex(graph: graph),
            logger: logger.contextualized(with: "test"),
            configuration: configuration
        ).perform()

        XCTAssertEqual(graph.declarations(ofKind: .metalFunction).map(\.name), ["ownKernel"])
    }
}
