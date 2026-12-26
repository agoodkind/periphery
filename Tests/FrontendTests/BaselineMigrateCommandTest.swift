import ArgumentParser
@testable import Frontend
import PeripheryKit
import SystemPackage
import XCTest

final class BaselineMigrateCommandTest: XCTestCase {
    func testOptionsThatWriteOtherFilesAreRefused() {
        for arguments in [["--write-baseline", "b.json"], ["--prune-baseline"], ["--strict-baseline"], ["--write-results", "r.txt"], ["--setup"]] {
            XCTAssertThrowsError(try BaselineMigrateCommand.parse(["--baseline", "a.json"] + arguments), "\(arguments)")
        }
    }

    func testIsADryRunUnlessApplyIsGiven() throws {
        XCTAssertFalse(try BaselineMigrateCommand.parse(["--baseline", "a.json"]).migrateOptions.apply)
        XCTAssertTrue(try BaselineMigrateCommand.parse(["--baseline", "a.json", "--apply"]).migrateOptions.apply)
    }

    func testIsASubcommandOfBaseline() throws {
        let command = try PeripheryCommand.parseAsRoot(["baseline", "migrate", "--baseline", "a.json"])

        XCTAssertTrue(command is BaselineMigrateCommand)
    }

    func testPlanListsEachStaleEntryThatIsDropped() {
        let migration = BaselineMigration(
            source: .v2(entries: [.init(id: "s:3Lib6helperyyF"), .init(id: "s:3Lib4goneyyF", kind: "function.free", name: "gone()", file: "Sources/Lib/Gone.swift"), .init(id: "s:3Lib3oldyyF")]),
            migrated: .v3(entries: [.init(id: "p2_a"), .init(id: "p2_b")]),
            staleEntries: [.init(id: "s:3Lib4goneyyF", kind: "function.free", name: "gone()", file: "Sources/Lib/Gone.swift"), .init(id: "s:3Lib3oldyyF")]
        )

        XCTAssertEqual(BaselineMigrateCommand.plan(of: migration, path: "baseline.json"), """
        baseline.json: version 2, 3 entries → version 3, 2 entries, one per result it hides.
        2 stale entries match no result and are dropped:
          s:3Lib4goneyyF (function.free gone() Sources/Lib/Gone.swift)
          s:3Lib3oldyyF
        """)
    }

    func testPlanWithoutStaleEntrySaysSo() {
        let migration = BaselineMigration(source: .v1(usrs: ["s:3Lib6helperyyF"]), migrated: .v3(entries: [.init(id: "p2_a")]), staleEntries: [])

        XCTAssertEqual(BaselineMigrateCommand.plan(of: migration, path: "baseline.json"), """
        baseline.json: version 1, 1 entry → version 3, 1 entry, one per result it hides.
        No stale entry.
        """)
    }
}
