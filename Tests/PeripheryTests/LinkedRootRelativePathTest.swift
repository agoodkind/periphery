import Configuration
@testable import Fix
import Foundation
import Logger
@testable import PeripheryKit
import Shared
import SystemPackage
import XCTest

/// The paths shown relative to a directory compare resolved paths when they differ as written, so that a directory
/// reached through a link (or `/tmp` against `/private/tmp`) gives the same relative paths as the real one.
final class LinkedRootRelativePathTest: XCTestCase {
    private var parent: FilePath!

    override func setUpWithError() throws {
        try super.setUpWithError()
        parent = FilePath(NSTemporaryDirectory()).appending("periphery-linked-relative-\(UUID().uuidString)")
        try FileManager.default.createDirectory(atPath: parent.appending("real/Sources/Lib").string, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: parent.appending("real/Sources/Lib/A.swift").string, contents: Data())
        try FileManager.default.createSymbolicLink(atPath: parent.appending("link").string, withDestinationPath: parent.appending("real").string)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(atPath: parent.string)
        parent = nil
        try super.tearDownWithError()
    }

    func testRelativeResults_fileThroughRealPath_baseThroughLink_isRelative() {
        XCTAssertEqual(outputPath(of: "real/Sources/Lib/A.swift", base: "link"), "Sources/Lib/A.swift")
        XCTAssertEqual(outputPath(of: "link/Sources/Lib/A.swift", base: "real"), "Sources/Lib/A.swift")
    }

    func testRelativeResults_fileOutsideTheBase_staysRelativeAsWritten() {
        XCTAssertEqual(outputPath(of: "elsewhere/B.swift", base: "real"), "../elsewhere/B.swift")
    }

    func testFailedRebuild_fileThroughLink_isRelativeToTheRealRoot() {
        let log = "\(parent.appending("link/Sources/Lib/A.swift").string):3:7: error: cannot find 'x' in scope"

        XCTAssertEqual(FailedRebuild.filesWithErrors(in: log, relativeTo: parent.appending("real")), ["Sources/Lib/A.swift"])
    }

    func testFixPlan_diffAndSummary_fileThroughLink_areRelativeToTheRealRoot() {
        let path = parent.appending("link/Sources/Lib/A.swift")
        var plan = FixPlan()
        plan.changes = [FixPlan.Change(
            path: path,
            realPath: RealPath.resolve(path.string),
            original: Array("let a = 1\n".utf8),
            fixed: [],
            removedRanges: [0 ..< 10],
            removedKeys: ["a"],
            removedImports: []
        )]
        plan.skipped = [FixPlan.Skip(path: path, keys: ["b"], imports: [], reason: .changedSinceScan)]
        let root = parent.appending("real")

        XCTAssertTrue(plan.diff(relativeTo: root).contains("--- a/Sources/Lib/A.swift"), plan.diff(relativeTo: root))
        XCTAssertTrue(plan.summary(relativeTo: root, applying: false).contains(" in Sources/Lib/A.swift: "), plan.summary(relativeTo: root, applying: false))
    }

    // MARK: - Private

    private func outputPath(of file: String, base: String) -> String {
        let configuration = Configuration()
        configuration.relativeResults = true
        configuration.relativeResultsBase = parent.appending(base)
        let formatter = CsvFormatter(configuration: configuration, logger: Logger(quiet: true, verbose: false, colorMode: .never))

        return formatter.outputPath(parent.appending(file)).string
    }
}
