import Configuration
import Foundation
import Logger
@testable import PeripheryKit
import Shared
@testable import SourceGraph
import SystemPackage
import XCTest

/// The version 3 baseline, `{"version": 3, "entries": [...]}`: it holds result ids, which include the rule, so a
/// declaration baselined for one rule is still reported for another. Versions 1 and 2 keep matching by USR, and only
/// `Baseline.migration` converts them.
final class BaselineV3Test: XCTestCase {
    private let logger = Logger(quiet: true, verbose: false, colorMode: .never)
    private let root = "/work/project"

    // MARK: - Matching

    func testBaselinedRedundantPublicResult_isReportedAgainOnceTheDeclarationBecomesUnused() throws {
        let baseline = try roundTrip(written(from: [redundantPublic()], format: .v3))

        XCTAssertEqual(try filter([redundantPublic()], with: baseline), [])
        XCTAssertEqual(try filter([unused()], with: baseline), ["unused helper()"])
    }

    func testVersionTwoBaseline_stillHidesTheDeclarationForEveryRule() throws {
        let baseline = try roundTrip(written(from: [redundantPublic()], format: .v2))

        XCTAssertEqual(baseline.version, 2)
        XCTAssertEqual(try filter([redundantPublic()], with: baseline), [])
        XCTAssertEqual(try filter([unused()], with: baseline), [])
    }

    func testVersionThreeBaseline_matchesByIdWhenTheDeclarationMovesOrTheCheckoutChanges() throws {
        let baseline = written(from: [redundantPublic()], format: .v3)

        XCTAssertEqual(baseline.usrs, [redundantPublic().id])
        XCTAssertEqual(try filter([redundantPublic(line: 40)], with: baseline), [])
        XCTAssertEqual(try filter([redundantPublic(root: "/elsewhere")], with: baseline, root: "/elsewhere"), [])
    }

    func testVersionThreeBaseline_ignoresTheUsrOfTheDeclaration() throws {
        let baseline = Baseline.v3(entries: [.init(id: "s:3Lib6helperyyF")])

        XCTAssertEqual(try filter([unused()], with: baseline), ["unused helper()"])
    }

    func testVersionThreeBaseline_countsItsStaleIds() throws {
        let filter = OutputDeclarationFilter(configuration: configuration(), logger: logger)
        let stale = other().id

        _ = try filter.filter([redundantPublic()], with: .v3(entries: [.init(id: redundantPublic().id), .init(id: stale)]))

        XCTAssertEqual(filter.staleBaselineEntries, [stale])
    }

    // MARK: - File

    func testVersionThreeFile_holdsTheVersionAndEntriesWithRuleKindNameAndRelativeFile() throws {
        let data = try written(from: [redundantPublic(), unused()], format: .v3).encoded()
        let ids = [redundantPublic().id, unused().id]
        let (first, second) = ids[0] < ids[1] ? (redundantPublic(), unused()) : (unused(), redundantPublic())

        XCTAssertEqual(try XCTUnwrap(String(bytes: data, encoding: .utf8)), """
        {
          "entries" : [
            {
              "file" : "Sources/Lib/Helper.swift",
              "id" : "\(first.id)",
              "kind" : "function.free",
              "name" : "helper()",
              "rule" : "\(first.rule.rawValue)"
            },
            {
              "file" : "Sources/Lib/Helper.swift",
              "id" : "\(second.id)",
              "kind" : "function.free",
              "name" : "helper()",
              "rule" : "\(second.rule.rawValue)"
            }
          ],
          "version" : 3
        }

        """)
    }

    func testVersionThreeFile_roundTripsByteStable() throws {
        let data = try written(from: [redundantPublic(), other()], format: .v3).encoded()
        let decoded = try JSONDecoder().decode(Baseline.self, from: data)

        XCTAssertEqual(try decoded.encoded(), data)
        XCTAssertEqual(try Baseline.written(from: [redundantPublic()], union: decoded, projectRoot: FilePath(root)).encoded(), data)
    }

    func testVersionThreeFileWithUnknownKeys_isStillRead() throws {
        let id = redundantPublic().id
        let json = #"{"version": 3, "tool": {"name": "periphery", "version": "4.0.0"}, "entries": [{"id": "\#(id)", "rule": "redundant-public", "fingerprint": "abc", "extra": {"a": 1}}, {"id": "p2_x"}]}"#
        let baseline = try JSONDecoder().decode(Baseline.self, from: Data(json.utf8))

        XCTAssertEqual(baseline, .v3(entries: [.init(id: id, rule: "redundant-public"), .init(id: "p2_x")]))
        XCTAssertEqual(try filter([redundantPublic()], with: baseline), [])
    }

    func testFileOfAnUnknownVersion_isRejected() {
        XCTAssertThrowsError(try JSONDecoder().decode(Baseline.self, from: Data(#"{"version": 4, "entries": []}"#.utf8))) { error in
            XCTAssertEqual((error as? DecodingError)?.readableReason(), "'version': version 4 is not supported, this version of periphery reads versions 1, 2 and 3")
        }
    }

    // MARK: - Writing

    func testWriteBaseline_withoutABaseline_isVersionTwoByDefault() {
        XCTAssertEqual(Baseline.written(from: [redundantPublic()], union: nil, projectRoot: FilePath(root)).version, 2)
        XCTAssertEqual(written(from: [redundantPublic()], format: .v3).version, 3)
    }

    func testWriteBaseline_keepsTheVersionOfTheBaselineItWasGiven() {
        let versionOne = Baseline.v1(usrs: ["s:3Lib5otheryyF"])
        let versionThree = written(from: [other()], format: .v3)

        XCTAssertEqual(Baseline.written(from: [redundantPublic()], union: versionOne, format: .v3, projectRoot: FilePath(root)).version, 2)

        let rewritten = Baseline.written(from: [redundantPublic()], union: versionThree, format: .v2, projectRoot: FilePath(root))
        XCTAssertEqual(rewritten.version, 3)
        XCTAssertEqual(rewritten.usrs, [other().id, redundantPublic().id])
    }

    func testPrunedVersionThreeBaseline_staysInVersionThree() throws {
        let filter = OutputDeclarationFilter(configuration: configuration(), logger: logger)
        let baseline = written(from: [redundantPublic(), other()], format: .v3)
        _ = try filter.filter([redundantPublic()], with: baseline)

        XCTAssertEqual(
            Baseline.pruned(keeping: filter.baselineMatchedResults, format: baseline.format, projectRoot: FilePath(root)),
            written(from: [redundantPublic()], format: .v3)
        )
    }

    // MARK: - Migration

    func testMigrationOfAVersionOneBaseline_reportsNoNewResultAndListsTheStaleEntries() throws {
        let baseline = Baseline.v1(usrs: ["s:3Lib6helperyyF", "s:3Lib4goneyyF"])
        try assertMigration(of: baseline, staleIds: ["s:3Lib4goneyyF"])
    }

    func testMigrationOfAVersionTwoBaseline_reportsNoNewResultAndListsTheStaleEntries() throws {
        let gone = Baseline.Entry(id: "s:3Lib4goneyyF", kind: "function.free", name: "gone()", file: "Sources/Lib/Gone.swift")
        let baseline = Baseline.v2(entries: [.init(id: "s:3Lib6helperyyF", kind: "function.free", name: "helper()", file: "Sources/Lib/Helper.swift"), gone])

        let migration = try assertMigration(of: baseline, staleIds: ["s:3Lib4goneyyF"])
        XCTAssertEqual(migration.staleEntries, [gone])
    }

    func testMigration_givesAnEntryToEveryRuleTheDeclarationWasHiddenFor() throws {
        let migration = Baseline.migration(of: .v1(usrs: ["s:3Lib6helperyyF"]), results: [redundantPublic(), unused()], projectRoot: FilePath(root))

        XCTAssertEqual(migration.migrated.usrs, [redundantPublic().id, unused().id])
        XCTAssertEqual(migration.migrated.entries.compactMap(\.rule).sorted(), ["redundant-public", "unused"])
    }

    func testMigration_convertsTheLegacyIdOfAnUnusedImport() throws {
        let file = SourceFile(path: FilePath(root + "/Sources/Lib/Lib.swift"), modules: ["Lib"])
        let module = Declaration(name: "Util", kind: .module, usrs: ["import-Util-Sources/Lib/Lib.swift"], location: Location(file: file, line: 2, column: 1))
        let result = ScanResult(declaration: module, annotation: .unused)
        let baseline = Baseline.v1(usrs: ["import-Util-Sources/Lib/Lib.swift:2:1"])

        let migration = Baseline.migration(of: baseline, results: [result], projectRoot: FilePath(root))

        XCTAssertEqual(migration.migrated.usrs, [result.id])
        XCTAssertEqual(migration.staleEntries, [])
    }

    // MARK: - Fixture

    /// Checks that the migrated baseline hides exactly the results the source hid, from a scan that holds a
    /// redundant public, an unused and another result, and that it drops the stale entries.
    @discardableResult
    private func assertMigration(of baseline: Baseline, staleIds: [String], file: StaticString = #filePath, line: UInt = #line) throws -> BaselineMigration {
        let results = [redundantPublic(), other()]
        let migration = Baseline.migration(of: baseline, results: results, projectRoot: FilePath(root))
        let migrated = try roundTrip(migration.migrated)

        XCTAssertEqual(migrated.version, 3, file: file, line: line)
        XCTAssertEqual(try filter(results, with: migrated), try filter(results, with: baseline), file: file, line: line)
        XCTAssertEqual(try filter(results, with: migrated), ["unused other()"], file: file, line: line)
        XCTAssertEqual(migration.staleEntries.map(\.id), staleIds, file: file, line: line)
        XCTAssertEqual(migrated.entries.map(\.id), [redundantPublic().id], file: file, line: line)
        return migration
    }

    private func configuration(root: String? = nil) -> Configuration {
        let configuration = Configuration()
        configuration.projectRoot = FilePath(root ?? self.root)
        return configuration
    }

    private func helper(root: String? = nil, line: Int = 5) -> Declaration {
        let file = SourceFile(path: FilePath((root ?? self.root) + "/Sources/Lib/Helper.swift"), modules: ["Lib"])
        let declaration = Declaration(name: "helper()", kind: .functionFree, usrs: ["s:3Lib6helperyyF"], location: Location(file: file, line: line, column: 13))
        declaration.accessibility = DeclarationAccessibility(value: .public, isExplicit: true)
        return declaration
    }

    private func redundantPublic(root: String? = nil, line: Int = 5) -> ScanResult {
        ScanResult(declaration: helper(root: root, line: line), annotation: .redundantPublicAccessibility(modules: ["Lib"]))
    }

    private func unused() -> ScanResult {
        ScanResult(declaration: helper(), annotation: .unused)
    }

    private func other() -> ScanResult {
        let file = SourceFile(path: FilePath(root + "/Sources/Lib/Other.swift"), modules: ["Lib"])
        return ScanResult(declaration: Declaration(name: "other()", kind: .functionFree, usrs: ["s:3Lib5otheryyF"], location: Location(file: file, line: 1, column: 6)), annotation: .unused)
    }

    private func written(from results: [ScanResult], format: BaselineFormat) -> Baseline {
        Baseline.written(from: results, union: nil, format: format, projectRoot: FilePath(root))
    }

    private func roundTrip(_ baseline: Baseline) throws -> Baseline {
        try JSONDecoder().decode(Baseline.self, from: baseline.encoded())
    }

    /// The rule and the name of each result the baseline leaves.
    private func filter(_ results: [ScanResult], with baseline: Baseline, root: String? = nil) throws -> [String] {
        try OutputDeclarationFilter(configuration: configuration(root: root), logger: logger)
            .filter(results, with: baseline)
            .map { "\($0.rule.rawValue) \($0.declaration.name)" }
    }
}
