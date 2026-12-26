@testable import Fix
import Foundation
@testable import PeripheryKit
import Shared
import SourceGraph
import Synchronization
import SystemPackage
import TestShared
import XCTest

final class FixPlanTest: XCTestCase {
    private var directory: URL!
    private var root: FilePath!

    private let original = "{\n  \"strings\" : {\n    \"a\" : {\n\n    },\n    \"b\" : {\n\n    }\n  },\n  \"version\" : \"1.0\"\n}"
    private let fixed = "{\n  \"strings\" : {\n    \"b\" : {\n\n    }\n  },\n  \"version\" : \"1.0\"\n}"

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("FixPlanTest")
        root = FilePath(directory.resolvingSymlinksInPath().appendingPathComponent("Project").path)
        try FileManager.default.createDirectory(atPath: root.string, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    private func catalog(_ name: String = "Localizable.xcstrings", _ contents: String? = nil) throws -> FilePath {
        let path = root.appending(name)
        try FileManager.default.createDirectory(atPath: path.removingLastComponent().string, withIntermediateDirectories: true)
        try Data((contents ?? original).utf8).write(to: URL(fileURLWithPath: path.string))
        return path
    }

    private func planner(_ workingTree: WorkingTreeState = .ignored, scanStartedAt: Date? = nil) -> FixPlanner {
        FixPlanner(projectRoot: root, workingTree: workingTree, scanStartedAt: scanStartedAt)
    }

    private func contents(_ path: FilePath) throws -> String {
        try String(contentsOfFile: path.string, encoding: .utf8)
    }

    private func git(_ arguments: String...) throws {
        let output = try runCapturingOutput(
            URL(fileURLWithPath: "/usr/bin/env"),
            ["git", "-C", root.string, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"] + arguments,
            outputDirectory: directory
        )
        XCTAssertEqual(output.status, 0, "git \(arguments.joined(separator: " ")): \(String(bytes: output.stderr, encoding: .utf8) ?? "?")")
    }

    private func reasons(_ plan: FixPlan) -> [String: SkipReason] {
        plan.skipped.reduce(into: [:]) { $0[$1.path.relativeTo(root).string] = $1.reason }
    }

    func testOnlyUnusedCatalogKeysAreCollectedByCatalog() {
        func result(_ name: String, _ kind: Declaration.Kind, in file: String, _ annotation: ScanResult.Annotation = .unused) -> ScanResult {
            let location = Location(file: SourceFile(path: FilePath(file), modules: []), line: 1, column: 1)
            return ScanResult(declaration: Declaration(name: name, kind: kind, usrs: ["\(file)-\(name)"], location: location), annotation: annotation)
        }

        let keys = FixPlanner.unusedCatalogKeys(in: [
            result("a", .localizedString, in: "/p/A.xcstrings"),
            result("b", .localizedString, in: "/p/A.xcstrings"),
            result("a", .localizedString, in: "/p/B.xcstrings"),
            result("c", .localizedString, in: "/p/B.xcstrings", .superfluousIgnoreCommand),
            result("f()", .functionFree, in: "/p/F.swift"),
        ])

        XCTAssertEqual(keys, [FilePath("/p/A.xcstrings"): ["a", "b"], FilePath("/p/B.xcstrings"): ["a"]])
    }

    func testDryRunDiffIsRelativeToTheRootAndLeavesTheFileUntouched() throws {
        let path = try catalog("App/Localizable.xcstrings")
        let plan = planner().plan([path: ["a"]])

        XCTAssertEqual(plan.diff(relativeTo: root), [
            "--- a/App/Localizable.xcstrings",
            "+++ b/App/Localizable.xcstrings",
            "@@ -1,8 +1,5 @@",
            " {",
            "   \"strings\" : {",
            "-    \"a\" : {",
            "-",
            "-    },",
            "     \"b\" : {",
            " ",
            "     }",
        ].map { $0 + "\n" }.joined())
        XCTAssertEqual(plan.summary(relativeTo: root, applying: false), "Would remove 1 unused String Catalog key in 1 file, skipped 0 keys.")
        XCTAssertEqual(try contents(path), original)
    }

    func testApplyWritesTheFixedBytesAndKeepsThePermissions() throws {
        let path = try catalog()
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: path.string)
        let plan = planner().plan([path: ["a"]])

        try FixWriter.apply(plan)

        XCTAssertEqual(try contents(path), fixed)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: path.string)[.posixPermissions] as? Int, 0o640)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.string), ["Localizable.xcstrings"])
        XCTAssertEqual(planner().plan([path: ["a"]]).skipped.map(\.reason), [.catalogRefused(.keysNotFound(["a"]))])
    }

    func testApplyWritesNothingWhenAFileChangedSincePlanning() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        XCTAssertEqual(plan.changes.count, 2)
        try Data("{}".utf8).write(to: URL(fileURLWithPath: second.string))

        XCTAssertThrowsError(try FixWriter.apply(plan))
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), "{}")
    }

    func testApplyRestoresTheWrittenFilesWhenALaterWriteFails() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])

        XCTAssertThrowsError(try FixWriter.apply(plan) { permissions, path in
            guard !path.contains("B.xcstrings") else { throw CocoaError(.fileWriteNoPermission) }

            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        })
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.string).sorted(), ["A.xcstrings", "B.xcstrings"])
    }

    func testFailedVerificationRestoresEveryFile() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        var verified: [String] = []

        XCTAssertThrowsError(try FixWriter.apply(plan, verify: {
            verified = try [contents(first), contents(second)]
            throw PeripheryError.verificationBuildFailed(cmd: ["swift", "build"], logTail: "error: no such module")
        })) { error in
            XCTAssertTrue("\(error)".contains("every file was restored"), "\(error)")
            XCTAssertTrue("\(error)".contains("error: no such module"), "\(error)")
        }
        XCTAssertEqual(verified, [fixed, fixed.replacingOccurrences(of: "\"b\"", with: "\"a\"")])
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.string).sorted(), ["A.xcstrings", "B.xcstrings"])
    }

    func testRestoreGivesBackTheOriginalBytesOfEveryFixedFile() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        try FixWriter.apply(plan)
        try Data("{}".utf8).write(to: URL(fileURLWithPath: second.string))

        XCTAssertEqual(FixWriter.restore(plan).map(\.path), [second])
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), "{}")
    }

    private struct Interrupted: Error {}

    private let setPermissions: FixWriter.PermissionSetter = { permissions, path in
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
    }

    func testEveryHandledSignalRestoresTheFilesAndKeepsItsStatus() throws {
        for signalNumber in [SIGHUP, SIGINT, SIGQUIT, SIGTERM] {
            let path = try catalog("\(signalNumber).xcstrings")
            let plan = planner().plan([path: ["a"]])
            let interruption = InterruptionCleanup()
            var status: Int32?? = .none

            XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: setPermissions, interruption: interruption, awaitExit: { throw Interrupted() }, verify: {
                status = interruption.run(signal: signalNumber)
            }), "\(signalNumber)")
            XCTAssertEqual(status, .some(nil), "\(signalNumber): the program exits with 128 + \(signalNumber)")
            XCTAssertEqual(try contents(path), original, "\(signalNumber)")
        }
    }

    func testSignalDuringVerificationRestoresEveryFile() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        let interruption = InterruptionCleanup()
        var status: Int32?? = .none
        var restoreRuns = 0

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: setPermissions, interruption: interruption, awaitExit: { throw Interrupted() }, verify: {
            XCTAssertTrue(interruption.isInstalled)
            status = interruption.run(signal: SIGINT)
            XCTAssertNil(interruption.run(signal: SIGTERM), "the cleanup runs once")
            restoreRuns += 1
            throw PeripheryError.verificationBuildFailed(cmd: ["swift", "build"], logTail: "killed")
        })) { error in
            XCTAssertTrue(error is Interrupted, "the failed verification does not restore again: \(error)")
        }
        XCTAssertEqual(status, .some(nil), "no status of its own: the program exits with 130")
        XCTAssertEqual(restoreRuns, 1)
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), original)
        XCTAssertFalse(interruption.isInstalled)
    }

    func testSignalDuringWritingRestoresTheFilesWrittenSoFar() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        let interruption = InterruptionCleanup()
        var status: Int32?? = .none
        var firstWhenInterrupted: String?
        var verifications = 0

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: { permissions, path in
            if path.contains("B.xcstrings") {
                firstWhenInterrupted = try self.contents(first)
                status = interruption.run(signal: SIGINT)
                throw Interrupted()
            }
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        }, interruption: interruption, awaitExit: { throw Interrupted() }, verify: { verifications += 1 })) { error in
            XCTAssertTrue(error is Interrupted, "the failed write does not restore again: \(error)")
        }
        XCTAssertEqual(firstWhenInterrupted, fixed)
        XCTAssertEqual(status, .some(nil))
        XCTAssertEqual(verifications, 0)
        XCTAssertEqual(try contents(first), original)
        XCTAssertEqual(try contents(second), original)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.string).sorted(), ["A.xcstrings", "B.xcstrings"])
    }

    func testSignalAfterRestoringEveryFileSaysSo() throws {
        let plan = try planner().plan([catalog("A.xcstrings"): ["a"]])
        let interruption = InterruptionCleanup()
        let reported = Mutex<[String]>([])

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: setPermissions, interruption: interruption, report: { message in reported.withLock { $0.append(message) } }, awaitExit: { throw Interrupted() }, verify: {
            XCTAssertNil(interruption.run(signal: SIGINT))
        }))
        XCTAssertEqual(reported.withLock { $0 }, ["Interrupted: every file was restored to its original bytes."])
    }

    func testSignalBeforeAnyWriteSaysNothing() throws {
        let first = try catalog("A.xcstrings")
        let plan = planner().plan([first: ["a"]])
        let interruption = InterruptionCleanup()
        let reported = Mutex<[String]>([])

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: { _, _ in
            XCTAssertNil(interruption.run(signal: SIGINT))
            throw Interrupted()
        }, interruption: interruption, report: { message in reported.withLock { $0.append(message) } }, awaitExit: { throw Interrupted() }, verify: {}))
        XCTAssertEqual(reported.withLock { $0 }, [])
        XCTAssertEqual(try contents(first), original)
    }

    func testSignalLeavingUnrestoredFilesListsThemWithADistinctExitStatus() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])
        let interruption = InterruptionCleanup()
        let reported = Mutex<[String]>([])
        var status: Int32?

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: setPermissions, interruption: interruption, report: { message in reported.withLock { $0.append(message) } }, awaitExit: { throw Interrupted() }, verify: {
            try Data("{}".utf8).write(to: URL(fileURLWithPath: second.string))
            status = interruption.run(signal: SIGTERM)
        }))
        XCTAssertEqual(status, ExitCodes.selected.fixLeftFilesModifiedStatus)
        XCTAssertEqual(try contents(first), original)
        let message = try XCTUnwrap(reported.withLock { $0 }.first)
        XCTAssertTrue(message.contains("  \(second.string)"), message)
        XCTAssertFalse(message.contains(first.string), message)
    }

    func testFailedVerificationLeavingUnrestoredFilesThrowsTheDistinctError() throws {
        let first = try catalog("A.xcstrings")
        let second = try catalog("B.xcstrings")
        let plan = planner().plan([first: ["a"], second: ["b"]])

        XCTAssertThrowsError(try FixWriter.apply(plan, setPermissions: setPermissions, interruption: InterruptionCleanup()) {
            try Data("{}".utf8).write(to: URL(fileURLWithPath: second.string))
            throw PeripheryError.verificationBuildFailed(cmd: ["swift", "build"], logTail: "error: no such module")
        }) { error in
            guard case let PeripheryError.fixLeftFilesModified(reason, paths) = error else {
                return XCTFail("\(error)")
            }

            XCTAssertEqual(paths, [second.string])
            XCTAssertTrue(reason.contains("error: no such module"), reason)
        }
        XCTAssertEqual(try contents(first), original)
    }

    func testKeysOnlyApplyInstallsNoHandler() throws {
        let path = try catalog()
        let plan = planner().plan([path: ["a"]])
        var installedWhileWriting: [Bool] = []

        try FixWriter.apply(plan) { permissions, path in
            installedWhileWriting.append(InterruptionCleanup.shared.isInstalled)
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        }
        XCTAssertEqual(installedWhileWriting, [false])
        XCTAssertFalse(InterruptionCleanup.shared.isInstalled)
        XCTAssertEqual(try contents(path), fixed)
    }

    func testSuccessfulVerificationKeepsTheWrittenFiles() throws {
        let path = try catalog()
        let plan = planner().plan([path: ["a"]])
        var verifications = 0

        try FixWriter.apply(plan, verify: { verifications += 1 })

        XCTAssertEqual(verifications, 1)
        XCTAssertEqual(try contents(path), fixed)
    }

    func testRefusalsAreReportedPerFileAndNothingIsPlannedForThem() throws {
        let missingKey = try catalog("MissingKey.xcstrings")
        let link = root.appending("Link.xcstrings")
        try FileManager.default.createSymbolicLink(atPath: link.string, withDestinationPath: missingKey.string)
        let outside = try makeTemporaryDirectory("FixPlanTestOutside")
        defer { try? FileManager.default.removeItem(at: outside) }
        let outsidePath = FilePath(outside.resolvingSymlinksInPath().appendingPathComponent("O.xcstrings").path)
        try Data(original.utf8).write(to: URL(fileURLWithPath: outsidePath.string))

        let plan = planner().plan([missingKey: ["zz"], link: ["a"], outsidePath: ["a"], root.appending("None.xcstrings"): ["a"]])

        XCTAssertEqual(plan.changes.count, 0)
        XCTAssertEqual(reasons(plan), [
            "MissingKey.xcstrings": .catalogRefused(.keysNotFound(["zz"])),
            "Link.xcstrings": .symbolicLink,
            outsidePath.relativeTo(root).string: .outsideProject,
            "None.xcstrings": .unreadableFile,
        ])
        XCTAssertTrue(plan.summary(relativeTo: root, applying: true).hasPrefix("Removed 0 unused String Catalog keys in 0 files, skipped 4 keys.\n"))
    }

    func testCatalogModifiedAfterTheScanStartedIsRefused() throws {
        let path = try catalog()

        XCTAssertEqual(planner(scanStartedAt: Date(timeIntervalSinceNow: -3600)).plan([path: ["a"]]).skipped.map(\.reason), [.changedSinceScan])
        XCTAssertEqual(planner(scanStartedAt: Date(timeIntervalSinceNow: 60)).plan([path: ["a"]]).changes.count, 1)
    }

    func testDirtyUntrackedAndIgnoredFilesAreRefusedInAGitRepository() throws {
        let clean = try catalog("Clean.xcstrings")
        let dirty = try catalog("Dirty.xcstrings")
        try Data("Ignored.xcstrings\n".utf8).write(to: URL(fileURLWithPath: root.appending(".gitignore").string))
        try git("init", "-q")
        try git("add", ".")
        try git("commit", "-q", "-m", "init")
        try Data((original + "\n").utf8).write(to: URL(fileURLWithPath: dirty.string))
        let untracked = try catalog("Untracked.xcstrings")
        let ignored = try catalog("Ignored.xcstrings")

        let plan = try planner(GitWorkingTree.state(at: root)).plan([clean: ["a"], dirty: ["a"], untracked: ["a"], ignored: ["a"]])

        XCTAssertEqual(plan.changes.map(\.path), [clean])
        XCTAssertEqual(reasons(plan), [
            "Dirty.xcstrings": .uncommittedChanges,
            "Untracked.xcstrings": .uncommittedChanges,
            "Ignored.xcstrings": .notTrackedByGit,
        ])
        XCTAssertEqual(planner(.ignored).plan([dirty: ["a"]]).changes.count, 1)
    }

    func testSkipWorktreeAndAssumeUnchangedFilesAreRefusedInAGitRepository() throws {
        let skipped = try catalog("Skipped.xcstrings")
        let assumed = try catalog("Assumed.xcstrings")
        let hidden = try catalog("Hidden.xcstrings")
        try git("init", "-q")
        try git("add", ".")
        try git("commit", "-q", "-m", "init")
        try Data((original + "\n").utf8).write(to: URL(fileURLWithPath: skipped.string))
        try Data((original + "\n").utf8).write(to: URL(fileURLWithPath: assumed.string))
        try git("update-index", "--skip-worktree", "Skipped.xcstrings", "Hidden.xcstrings")
        try git("update-index", "--assume-unchanged", "Assumed.xcstrings")

        let plan = try planner(GitWorkingTree.state(at: root)).plan([skipped: ["a"], assumed: ["a"], hidden: ["a"]])

        XCTAssertEqual(plan.changes.map(\.path), [])
        XCTAssertEqual(reasons(plan), [
            "Skipped.xcstrings": .uncommittedChanges,
            "Assumed.xcstrings": .uncommittedChanges,
            "Hidden.xcstrings": .uncommittedChanges,
        ])
    }

    func testOutsideAGitRepositoryIsRefusedUnlessAllowed() throws {
        let path = try catalog()
        guard case .notARepository = try GitWorkingTree.state(at: root) else {
            return XCTFail("a temporary directory is outside any repository")
        }

        XCTAssertEqual(planner(.notARepository).plan([path: ["a"]]).skipped.map(\.reason), [.notInGitRepository])
        XCTAssertEqual(planner(.ignored).plan([path: ["a"]]).changes.count, 1)
    }

    func testGitFailureIsNotReportedAsNotARepository() throws {
        _ = try catalog()
        try git("init", "-q")
        try git("add", ".")
        try git("commit", "-q", "-m", "init")
        try Data("corrupt".utf8).write(to: URL(fileURLWithPath: root.appending(".git/index").string))

        XCTAssertThrowsError(try GitWorkingTree.state(at: root)) { error in
            XCTAssertTrue("\(error)".contains("git status"), "\(error)")
        }
    }

    func testDryRunDiffOfALargeCatalogFollowsTheSizeOfTheRemoval() throws {
        let keys = (0 ..< 12000).map { String(format: "key%05d", $0) }
        let entries = keys.map { key in
            "    \"\(key)\" : {\n      \"localizations\" : {\n        \"fr\" : {\n          \"stringUnit\" : {\n"
                + "            \"state\" : \"translated\",\n            \"value\" : \"\(key)\"\n          }\n        }\n      }\n    }"
        }
        let path = try catalog("Large.xcstrings", "{\n  \"strings\" : {\n" + entries.joined(separator: ",\n") + "\n  },\n  \"version\" : \"1.0\"\n}\n")
        let removed = Set(keys.indices.filter { $0 % 3 != 0 || (2000 ..< 7000).contains($0) }.map { keys[$0] })
        let plan = planner().plan([path: removed])
        XCTAssertEqual(plan.changes.count, 1)

        let start = Date()
        let diff = plan.diff(relativeTo: root)
        let elapsed = Date().timeIntervalSince(start)

        XCTAssertEqual(diff.split(separator: "\n").count { $0.hasPrefix("-") && !$0.hasPrefix("---") }, removed.count * 10)
        // Comparing every line of the file before and after took minutes; only the lines around the removal are compared.
        XCTAssertLessThan(elapsed, 10, "the diff of 120,000 lines took \(elapsed) s")
    }
}
