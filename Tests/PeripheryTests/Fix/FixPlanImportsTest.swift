@testable import Fix
import Foundation
@testable import PeripheryKit
import Shared
import SourceGraph
import SystemPackage
import TestShared
import XCTest

final class FixPlanImportsTest: XCTestCase {
    private var directory: URL!
    private var root: FilePath!
    /// A file of the App target outside the project that imports every module the tests remove, so that no removal is
    /// the last import of its module unless a test says otherwise.
    private var otherAppSource: FilePath!

    private let swiftSource = "import Foundation\nimport Unused\n\nlet value = 1\n"
    private let swiftFixed = "import Foundation\n\nlet value = 1\n"
    private let catalogSource = "{\n  \"strings\" : {\n    \"a\" : {\n\n    },\n    \"b\" : {\n\n    }\n  },\n  \"version\" : \"1.0\"\n}"

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("FixPlanImportsTest")
        root = FilePath(directory.resolvingSymlinksInPath().appendingPathComponent("Project").path)
        try FileManager.default.createDirectory(atPath: root.string, withIntermediateDirectories: true)
        otherAppSource = FilePath(directory.resolvingSymlinksInPath().appendingPathComponent("Other.swift").path)
        try Data("import Foundation\nimport Unused\nimport Missing\nimport A\nimport M\n".utf8).write(to: URL(fileURLWithPath: otherAppSource.string))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func write(_ name: String, _ contents: String) throws -> FilePath {
        let path = root.appending(name)
        try FileManager.default.createDirectory(atPath: path.removingLastComponent().string, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: URL(fileURLWithPath: path.string))
        return path
    }

    private func git(_ arguments: String...) throws {
        let output = try runCapturingOutput(
            URL(fileURLWithPath: "/usr/bin/env"),
            ["git", "-C", root.string, "-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false"] + arguments,
            outputDirectory: directory
        )
        XCTAssertEqual(output.status, 0, "git \(arguments.joined(separator: " ")): \(String(bytes: output.stderr, encoding: .utf8) ?? "?")")
    }

    private func commitAll() throws -> WorkingTreeState {
        try git("init", "-q")
        try git("add", ".")
        try git("commit", "-q", "-m", "init")
        return try GitWorkingTree.state(at: root)
    }

    private func importResult(_ module: String, in file: FilePath, line: Int, column: Int = 1, modules: Set<String> = ["App"], annotation: ScanResult.Annotation = .unused, usr: String? = nil) -> ScanResult {
        let location = Location(file: SourceFile(path: file, modules: modules), line: line, column: column)
        let declaration = Declaration(name: module, kind: .module, usrs: [usr ?? "\(file)-\(module)-\(line)"], location: location)
        return ScanResult(declaration: declaration, annotation: annotation)
    }

    private func keyResult(_ key: String, in file: FilePath) -> ScanResult {
        let location = Location(file: SourceFile(path: file, modules: []), line: 1, column: 1)
        return ScanResult(declaration: Declaration(name: key, kind: .localizedString, usrs: ["\(file)-\(key)"], location: location), annotation: .unused)
    }

    private func planner(_ workingTree: WorkingTreeState, scanStartedAt: Date? = nil, gitState: WorkingTreeState? = nil) -> FixPlanner {
        FixPlanner(projectRoot: root, workingTree: workingTree, scanStartedAt: scanStartedAt, gitState: gitState)
    }

    private func plan(_ planner: FixPlanner, _ results: [ScanResult], kinds: Set<FixKind> = [.imports], projectModules: Set<String> = ["App"], systemModules: Set<String> = [], scratchPaths: [FilePath] = [], targetSources: [String: [FilePath]]? = nil) -> FixPlan {
        let sources = targetSources ?? ["App": [otherAppSource]]
        return planner.plan(results, kinds: kinds, projectModules: projectModules, systemModules: systemModules, scratchPaths: scratchPaths, targetSources: sources)
    }

    private func reasons(_ plan: FixPlan) -> [String: SkipReason] {
        plan.skipped.reduce(into: [:]) { $0[$1.path.relativeTo(root).string] = $1.reason }
    }

    // MARK: - Tests

    func testOnlyUnusedImportsAreCollectedByFile() {
        let a = FilePath("/p/A.swift")
        let b = FilePath("/p/B.swift")
        let imports = FixPlanner.unusedImports(in: [
            importResult("Unused", in: a, line: 2),
            importResult("Other", in: a, line: 1),
            importResult("Kept", in: b, line: 1, annotation: .superfluousIgnoreCommand),
            importResult("Gone", in: b, line: 3),
            keyResult("a", in: "/p/L.xcstrings"),
        ], systemModules: [])

        XCTAssertEqual(Set(imports.keys), [a, b])
        XCTAssertEqual(imports[a]?.imports, [.init(module: "Other", line: 1, column: 1), .init(module: "Unused", line: 2, column: 1)])
        XCTAssertEqual(imports[b]?.imports, [.init(module: "Gone", line: 3, column: 1)])
    }

    func testVariantTwinResultsAreDeduplicated() {
        let file = FilePath("/p/A.swift")
        let imports = FixPlanner.unusedImports(in: [
            importResult("Unused", in: file, line: 2, modules: ["App"], usr: "ios"),
            importResult("Unused", in: file, line: 2, modules: ["AppMac"], usr: "macos"),
        ], systemModules: [])

        XCTAssertEqual(imports[file]?.imports, [.init(module: "Unused", line: 2, column: 1)])
        XCTAssertEqual(imports[file]?.fileModules, ["App", "AppMac"])
    }

    func testKeysOnlySummaryIsByteIdentical() throws {
        let catalog = try write("Localizable.xcstrings", catalogSource)
        let missing = root.appending("None.xcstrings")
        let keysPlanner = planner(.ignored)
        let legacy = keysPlanner.plan([catalog: ["a"], missing: ["x", "y"]])
        let unified = plan(keysPlanner, [keyResult("a", in: catalog), keyResult("x", in: missing), keyResult("y", in: missing)], kinds: [.keys])

        for applying in [true, false] {
            XCTAssertEqual(unified.summary(relativeTo: root, applying: applying), legacy.summary(relativeTo: root, applying: applying))
        }
        XCTAssertEqual(legacy.summary(relativeTo: root, applying: false), """
        Would remove 1 unused String Catalog key in 1 file, skipped 2 keys.
          skipped 2 keys in None.xcstrings: unreadable file
        """)
        XCTAssertEqual(unified.diff(relativeTo: root), legacy.diff(relativeTo: root))
    }

    func testImportSummaryCountsAndSkipReasons() throws {
        let fixed = try write("App/A.swift", swiftSource)
        let attributed = try write("App/B.swift", "@preconcurrency import Unused\n\nlet value = 1\n")
        let notFound = try write("App/C.swift", swiftSource)
        let state = try commitAll()

        let result = plan(planner(state), [
            importResult("Unused", in: fixed, line: 2),
            importResult("Unused", in: attributed, line: 1),
            importResult("Missing", in: notFound, line: 4),
        ])

        XCTAssertEqual(reasons(result), [
            "App/B.swift": .attributedImport(module: "Unused", line: 1),
            "App/C.swift": .importRefused(.notFound(module: "Missing", line: 4)),
        ])
        XCTAssertEqual(result.summary(relativeTo: root, applying: false), """
        Would remove 1 unused import in 1 file, skipped 2 imports.
          skipped 1 import in App/B.swift: the import of 'Unused' at line 1 has an attribute (@preconcurrency, @_spi, @_implementationOnly, @_weakLinked)
          skipped 1 import in App/C.swift: no import of 'Missing' starts at line 4
        """)
        XCTAssertEqual(try String(contentsOfFile: fixed.string, encoding: .utf8), swiftSource, "planning writes nothing")
    }

    func testDirtyOrUntrackedSwiftFileIsSkipped() throws {
        let clean = try write("Clean.swift", swiftSource)
        let dirty = try write("Dirty.swift", swiftSource)
        _ = try commitAll()
        try Data((swiftSource + "\n").utf8).write(to: URL(fileURLWithPath: dirty.string))
        let untracked = try write("Untracked.swift", swiftSource)

        let result = try plan(planner(GitWorkingTree.state(at: root)), [clean, dirty, untracked].map { importResult("Unused", in: $0, line: 2) })

        XCTAssertEqual(result.changes.map(\.path), [clean])
        XCTAssertEqual(reasons(result), ["Dirty.swift": .importUncommittedChanges, "Untracked.swift": .notTrackedByGit])
    }

    func testUntrackedIsNotLiftedByAllowDirtyForImports() throws {
        let dirty = try write("Dirty.swift", swiftSource)
        _ = try commitAll()
        try Data((swiftSource + "\n").utf8).write(to: URL(fileURLWithPath: dirty.string))
        let untracked = try write("Untracked.swift", swiftSource)
        let state = try GitWorkingTree.state(at: root)
        let results = [dirty, untracked].map { importResult("Unused", in: $0, line: 2) }

        let allowed = plan(planner(.ignored, gitState: state), results)
        XCTAssertEqual(allowed.changes.map(\.path), [dirty])
        XCTAssertEqual(reasons(allowed), ["Untracked.swift": .notTrackedByGit])

        XCTAssertEqual(reasons(plan(planner(.ignored), results)), [
            "Dirty.swift": .importNotInGitRepository,
            "Untracked.swift": .importNotInGitRepository,
        ])
        XCTAssertFalse(SkipReason.importNotInGitRepository.description.contains("--allow-dirty"))
    }

    func testSwiftFileModifiedAfterScanStartIsSkipped() throws {
        let file = try write("A.swift", swiftSource)
        let state = try commitAll()
        let results = [importResult("Unused", in: file, line: 2)]

        XCTAssertEqual(plan(planner(state, scanStartedAt: Date(timeIntervalSinceNow: -3600)), results).skipped.map(\.reason), [.changedSinceScan])
        XCTAssertEqual(plan(planner(state, scanStartedAt: Date(timeIntervalSinceNow: 60)), results).changes.count, 1)
    }

    func testMixedCatalogAndSwiftPlanDiffs() throws {
        let catalog = try write("Localizable.xcstrings", catalogSource)
        let source = try write("A.swift", swiftSource)
        let state = try commitAll()

        let result = plan(planner(state), [keyResult("a", in: catalog), importResult("Unused", in: source, line: 2)], kinds: [.keys, .imports])

        XCTAssertEqual(result.changes.map(\.path), [source, catalog])
        XCTAssertEqual(result.changes.first?.removedImports, [.init(module: "Unused", line: 2, column: 1)])
        XCTAssertEqual(result.changes.last?.removedKeys, ["a"])
        XCTAssertEqual(result.changes.first.map { String(bytes: $0.fixed, encoding: .utf8) }, swiftFixed)
        let diff = result.diff(relativeTo: root)
        XCTAssertTrue(diff.contains("--- a/A.swift\n+++ b/A.swift\n"), diff)
        XCTAssertTrue(diff.contains("-import Unused\n"), diff)
        XCTAssertTrue(diff.contains("--- a/Localizable.xcstrings\n"), diff)
        XCTAssertEqual(result.summary(relativeTo: root, applying: true), "Removed 1 unused String Catalog key and 1 unused import in 2 files, skipped 0 keys and 0 imports.")
    }

    func testFileContainingIfConfigIsSkipped() throws {
        let file = try write("A.swift", swiftSource + "#if DEBUG\nlet debug = true\n#endif\n")
        let state = try commitAll()

        XCTAssertEqual(reasons(plan(planner(state), [importResult("Unused", in: file, line: 2)])), ["A.swift": .containsIfConfig])
    }

    func testSystemImportsAreExcluded() throws {
        let file = try write("A.swift", "import UIKit\nimport Unused\n\nlet value = 1\n")
        let state = try commitAll()

        let result = plan(planner(state), [importResult("UIKit", in: file, line: 1), importResult("Unused", in: file, line: 2)], systemModules: ["UIKit"])

        XCTAssertEqual(result.changes.first?.removedImports, [.init(module: "Unused", line: 2, column: 1)])
        XCTAssertEqual(result.changes.first.map { String(bytes: $0.fixed, encoding: .utf8) }, "import UIKit\n\nlet value = 1\n")
    }

    func testImportsOfDependencySourcesUnderScratchPathAreIgnored() throws {
        let own = try write("Sources/App/A.swift", swiftSource)
        let build = try write(".build/checkouts/Dep/B.swift", swiftSource)
        let derived = try write("DerivedData/SourcePackages/C.swift", swiftSource)
        let variants = try write("scratch/periphery-variants/abc/D.swift", swiftSource)
        let custom = try write("custom-scratch/checkouts/E.swift", swiftSource)
        let state = try commitAll()

        let result = plan(
            planner(state),
            [own, build, derived, variants, custom].map { importResult("Unused", in: $0, line: 2) },
            scratchPaths: [root.appending("custom-scratch")]
        )

        XCTAssertEqual(result.changes.map(\.path), [own])
        XCTAssertEqual(result.skipped.count, 0)
    }

    func testImportsOfFilesOutsideProjectModulesAreSkipped() throws {
        let own = try write("A.swift", swiftSource)
        let shared = try write("B.swift", swiftSource)
        let foreign = try write("C.swift", swiftSource)
        let unknown = try write("D.swift", swiftSource)
        let state = try commitAll()

        let result = plan(planner(state), [
            importResult("Unused", in: own, line: 2, modules: ["App"]),
            importResult("Unused", in: shared, line: 2, modules: ["App", "Dependency"]),
            importResult("Unused", in: foreign, line: 2, modules: ["Dependency"]),
            importResult("Unused", in: unknown, line: 2, modules: []),
        ])

        XCTAssertEqual(result.changes.map(\.path), [own])
        XCTAssertEqual(reasons(result), ["B.swift": .notProjectSource, "C.swift": .notProjectSource, "D.swift": .notProjectSource])
    }

    func testLastImportOfModuleInTargetIsKept() throws {
        let a = try write("A.swift", swiftSource)
        let b = try write("B.swift", "import Foundation\n\nlet other = 2\n")
        let state = try commitAll()

        let result = plan(planner(state), [importResult("Unused", in: a, line: 2)], targetSources: ["App": [a, b]])

        XCTAssertEqual(result.changes.count, 0)
        XCTAssertEqual(reasons(result), ["A.swift": .lastImportOfModuleInTarget(module: "Unused", target: "App")])
        XCTAssertEqual(reasons(plan(planner(state), [importResult("Unused", in: a, line: 2)], targetSources: [:])), ["A.swift": .lastImportOfModuleInTarget(module: "Unused", target: "App")])
        let missing = root.appending("Missing.swift")
        XCTAssertEqual(plan(planner(state), [importResult("Unused", in: a, line: 2)], targetSources: ["App": [a, missing]]).changes.count, 0)
    }

    func testImportOfModuleStillImportedElsewhereInTargetIsRemoved() throws {
        let a = try write("A.swift", swiftSource)
        let b = try write("B.swift", "#if DEBUG\nimport Unused\n#endif\n")
        let c = try write("C.swift", swiftSource)
        let state = try commitAll()

        let result = plan(planner(state), [importResult("Unused", in: a, line: 2)], targetSources: ["App": [a, b]])
        XCTAssertEqual(result.changes.map(\.path), [a])

        let both = plan(planner(state), [importResult("Unused", in: a, line: 2), importResult("Unused", in: c, line: 2)], targetSources: ["App": [a, c]])
        XCTAssertEqual(both.changes.count, 0, "removing every import of the module in the target is refused")
    }

    func testCommentDirectlyAboveSkipsTheImport() throws {
        let file = try write("A.swift", "import Foundation\n// swiftlint:disable:next unused_import\nimport Unused\nimport M\n\nlet value = 1\n")
        let state = try commitAll()

        let result = plan(planner(state), [importResult("Unused", in: file, line: 3), importResult("M", in: file, line: 4)])

        XCTAssertEqual(result.changes.first?.removedImports, [.init(module: "M", line: 4, column: 1)])
        XCTAssertEqual(reasons(result), ["A.swift": .commentAbove(module: "Unused", line: 3)])
    }

    func testCommentSeparatedByBlankLineDoesNotSkip() throws {
        let file = try write("A.swift", "// Header\n\nimport Unused\n\nlet value = 1\n")
        let state = try commitAll()

        let result = plan(planner(state), [importResult("Unused", in: file, line: 3)])

        XCTAssertEqual(result.changes.first.map { String(bytes: $0.fixed, encoding: .utf8) }, "// Header\n\nlet value = 1\n")
    }

    func testSubmoduleImportIsSkipped() throws {
        let file = try write("A.swift", "import M.Sub\nimport struct A.Thing\n\nlet value = 1\n")
        let state = try commitAll()

        let result = plan(planner(state), [importResult("M", in: file, line: 1), importResult("A", in: file, line: 2)])

        XCTAssertEqual(result.changes.first?.removedImports, [.init(module: "A", line: 2, column: 1)])
        XCTAssertEqual(reasons(result), ["A.swift": .submoduleImport(module: "M", line: 1)])
    }

    func testGeneratedFileIsSkipped() throws {
        let headers = ["// DO NOT EDIT.\n", "// @generated\n", "// Generated by SwiftGen\n", "/* This file was generated by Sourcery */\n"]
        let files = try headers.enumerated().map { try write("G\($0.offset).swift", $0.element + swiftSource) }
        let state = try commitAll()

        let result = plan(planner(state), files.map { importResult("Unused", in: $0, line: 3) })

        XCTAssertEqual(result.changes.count, 0)
        XCTAssertTrue(result.skipped.allSatisfy { $0.reason == .generatedFile })
        XCTAssertEqual(result.skipped.count, headers.count)
    }
}
