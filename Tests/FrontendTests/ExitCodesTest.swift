import ArgumentParser
@testable import Frontend
import Shared
@testable import TestShared
import XCTest

/// The exit statuses of `--exit-codes v1` and `v2`, and their tables in docs/getting-started.md.
final class ExitCodesTest: XCTestCase {
    func testV1ExitsWithOneForEveryFailureClass() {
        for failureClass in FailureClass.allCases {
            XCTAssertEqual(failureClass.exitStatus(for: .v1), 1, "\(failureClass)")
        }
    }

    func testV2ClassifiesFailures() {
        let cases: [(PeripheryError, Int32)] = [
            (.foundIssues(count: 1), 1),
            (.staleBaselineEntries(count: 1), 1),
            (.usageError("invalid"), 2),
            (.removedBazelOption("--bazel"), 2),
            (.pathDoesNotExist(path: "missing.yml"), 2),
            (.invalidScheme(name: "Nope", project: "App.xcodeproj"), 3),
            (.unknownGitRef(ref: "nope"), 3),
            (.executableNotFound(name: "swift", searchPath: []), 3),
            (.spmIndexStoreNotFound(tried: []), 3),
            (.unreadableBuildSettings(detail: nil), 3),
            (.unreadableBuildSettings(detail: "bad JSON"), 3),
            (.variantConfigurationsAllWithoutProjectConfigurations, 3),
        ]

        for (error, status) in cases {
            XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v2, duringParsing: false), status, "\(error)")
            XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v1, duringParsing: false), 1, "\(error)")
        }
    }

    func testUnrestoredFilesAreListedWithADistinctExitStatus() {
        let error = PeripheryError.fixLeftFilesModified(reason: "Verifying the fixes failed.", paths: ["/p/A.swift", "/p/B.swift"])
        let failureStatuses = Set(FailureClass.allCases.flatMap { [$0.exitStatus(for: .v1), $0.exitStatus(for: .v2)] })

        XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v1, duringParsing: false), 1)
        let status = PeripheryCommand.exitStatus(for: error, mode: .v2, duringParsing: false)
        XCTAssertEqual(status, 4)
        XCTAssertFalse(failureStatuses.contains(status))
        XCTAssertFalse([0, 64].contains(status) || status > 128)
        XCTAssertTrue(error.description.contains("\n  /p/A.swift\n  /p/B.swift"), error.description)
    }

    func testProjectFailuresKeepTheirMessages() {
        XCTAssertEqual(PeripheryError.unreadableBuildSettings(detail: nil).description,
                       "Cannot read the build settings printed by 'xcodebuild -showBuildSettings'.")
        XCTAssertEqual(PeripheryError.unreadableBuildSettings(detail: "bad JSON").description,
                       "Cannot read the build settings printed by 'xcodebuild -showBuildSettings': bad JSON")
        XCTAssertEqual(PeripheryError.variantConfigurationsAllWithoutProjectConfigurations.description,
                       "'variant_configurations' is 'all', but the project lists no build configuration: list the configurations to build.")
    }

    func testV2KeepsTheStatusOfArgumentParserErrorsAndExplicitExitCodes() {
        XCTAssertEqual(PeripheryCommand.exitStatus(for: ValidationError("bad"), mode: .v2, duringParsing: true), 64)
        XCTAssertEqual(PeripheryCommand.exitStatus(for: ExitCode.failure, mode: .v2, duringParsing: false), 1)
        XCTAssertEqual(PeripheryCommand.exitStatus(for: ExitCode(2), mode: .v2, duringParsing: false), 2)
    }

    func testRemovedBazelOptionOnTheCommandLineIsAConfigurationError() throws {
        XCTAssertThrowsError(try PeripheryCommand.parseAsRoot(["scan", "--bazel"])) { error in
            XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v2, duringParsing: true), 2)
            XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v1, duringParsing: true), 1)
        }
    }

    func testDocumentedTablesMatchTheClassification() throws {
        let page = try Documentation.page("getting-started")
        let signals: [Int32: String] = [64: "command line", 129: "SIGHUP", 130: "SIGINT", 131: "SIGQUIT", 143: "SIGTERM"]

        let v1 = try table(after: "### Exit codes v1 (default)", in: page)
        let v2 = try table(after: "### Exit codes v2", in: page)

        XCTAssertEqual(Set(v1.keys), Set([0, 1]).union(signals.keys))
        XCTAssertEqual(Set(v2.keys), Set([0, ExitCodes.v2.fixLeftFilesModifiedStatus]).union(FailureClass.allCases.map { $0.exitStatus(for: .v2) }).union(signals.keys))
        XCTAssertEqual(ExitCodes.v1.fixLeftFilesModifiedStatus, 1)
        XCTAssertTrue(v2[ExitCodes.v2.fixLeftFilesModifiedStatus]?.contains("`periphery fix --apply`") == true)
        for (status, signal) in signals {
            XCTAssertEqual(v1[status], v2[status], "\(status)")
            XCTAssertTrue(v2[status]?.contains(signal) == true, "\(status)")
        }

        let keywords: [FailureClass: String] = [.findings: "`--strict`", .configuration: "configuration", .project: "build"]
        for failureClass in FailureClass.allCases {
            let meaning = try XCTUnwrap(v2[failureClass.exitStatus(for: .v2)], "\(failureClass)")
            XCTAssertTrue(meaning.contains(try XCTUnwrap(keywords[failureClass])), "\(failureClass): \(meaning)")
        }
    }

    // MARK: - Private

    /// The rows of the first table after `heading`, by status.
    private func table(after heading: String, in page: String) throws -> [Int32: String] {
        let start = try XCTUnwrap(page.range(of: "\n\(heading)\n"), heading).upperBound
        var rows: [Int32: String] = [:]
        var inTable = false

        for line in page[start...].split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("|") {
                inTable = true
                let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                if let status = Int32(cells[0]) {
                    rows[status] = cells.dropFirst().joined(separator: "|")
                }
            } else if inTable {
                break
            }
        }
        return rows
    }
}
