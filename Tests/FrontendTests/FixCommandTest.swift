import Configuration
import Fix
@testable import Frontend
import Shared
import SystemPackage
import XCTest

final class FixCommandTest: XCTestCase {
    func testOptionsThatWriteOtherFilesAreRefused() {
        for arguments in [["--write-results", "r.txt"], ["--write-baseline", "b.json"], ["--baseline", "b.json", "--prune-baseline"], ["--setup"]] {
            XCTAssertThrowsError(try FixCommand.parse(arguments), "\(arguments)")
        }
    }

    func testScanOptionsAndFixFlagsParse() throws {
        let command = try FixCommand.parse(["--apply", "--include", "a/**", "--include", "b/**", "--allow-dirty", "--allow-partial-scan", "--allow-runtime-keys", "--exclude-tests"])

        XCTAssertTrue(command.fixOptions.apply)
        XCTAssertEqual(command.fixOptions.includes, ["a/**", "b/**"])
        XCTAssertTrue(command.fixOptions.allowDirty && command.fixOptions.allowPartialScan && command.fixOptions.allowRuntimeKeys)
        XCTAssertEqual(command.scan.buildOptions.excludeTests, true)
    }

    func testUsageErrorsPointToTheHelpOfTheirOwnSubcommand() {
        for path in [["scan"], ["fix"], ["check-update"], ["clear-cache"], ["config", "check"], ["config", "schema"], ["version"]] {
            XCTAssertThrowsError(try PeripheryCommand.parseAsRoot(path + ["--bogus"]), "\(path)") { error in
                let message = PeripheryCommand.fullMessage(for: error)
                XCTAssertTrue(message.contains("See 'periphery \(path.joined(separator: " ")) --help'"), message)
            }
        }
    }

    func testDefaultSwiftPackageScanIsComplete() {
        XCTAssertNil(FixCommand.PartialScan(of: .spm, configuration: Configuration()))
    }

    func testOptionsThatLeaveCodeOutAreAPartialScan() {
        let indexExclude = Configuration()
        indexExclude.indexExclude = indexExclude.$indexExclude.defaultValue + ["Sources/Generated/**"]
        let excludeTests = Configuration()
        excludeTests.excludeTests = true
        let excludeTargets = Configuration()
        excludeTargets.excludeTargets = ["Other"]

        XCTAssertEqual(FixCommand.PartialScan(of: .spm, configuration: indexExclude), .narrowing("index_exclude"))
        XCTAssertEqual(FixCommand.PartialScan(of: .spm, configuration: excludeTests), .narrowing("exclude_tests"))
        XCTAssertEqual(FixCommand.PartialScan(of: .spm, configuration: excludeTargets), .narrowing("exclude_targets"))
        XCTAssertEqual(FixCommand.PartialScan(of: .xcode(projectPath: "App.xcodeproj"), configuration: Configuration()), .xcodeProject)
    }

    func testPartialScanRefusalIsAUsageErrorUnlessAllowed() throws {
        let configuration = Configuration()
        configuration.excludeTests = true

        XCTAssertThrowsError(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false)) { error in
            XCTAssertTrue("\(error)".contains("Remove 'exclude_tests'. Pass '--allow-partial-scan' to accept this."), "\(error)")
        }
        XCTAssertNoThrow(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: true))
    }

    func testEveryVariantScanIsAcceptedLikeAnyOtherScan() throws {
        let configuration = Configuration()
        configuration.everyVariant = true

        XCTAssertEqual(FixCommand.PartialScan(of: .xcode(projectPath: "App.xcodeproj"), configuration: configuration), .xcodeProject)
        XCTAssertNil(FixCommand.PartialScan(of: .spm, configuration: configuration))
        XCTAssertNoThrow(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false))
    }

    func testDisabledAnalysisIsRefusedEvenWithAllowPartialScan() {
        let configuration = Configuration()
        configuration.disableUnusedLocalizedStringAnalysis = true

        XCTAssertThrowsError(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: true))
    }

    func testRuntimeKeysAreNotRefusedWithoutCallSites() {
        XCTAssertNil(FixCommand.runtimeKeysRefusal([], configuration: Configuration()))
    }

    // MARK: - Kinds

    private func everyVariant() -> Configuration {
        let configuration = Configuration()
        configuration.everyVariant = true
        return configuration
    }

    private func assertImportsRefused(_ configuration: Configuration, projectKind: ProjectKind = .spm, containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try FixCommand.validateScope(of: configuration, projectKind: projectKind, allowPartialScan: true, kinds: [.imports]), file: file, line: line) { error in
            XCTAssertTrue("\(error)".contains(text), "\(error)", file: file, line: line)
        }
    }

    func testKindDefaultsToKeys() throws {
        XCTAssertEqual(try FixCommand.parse([]).fixOptions.kinds(), [.keys])
        XCTAssertEqual(try FixCommand.parse(["--kind", "keys,imports", "--every-variant"]).fixOptions.kinds(), [.keys, .imports])
        XCTAssertEqual(try FixCommand.parse(["--kind", "imports", "--kind", "keys"]).fixOptions.kinds(), [.keys, .imports])
    }

    func testUnknownKindIsRefused() {
        XCTAssertThrowsError(try FixCommand.parse(["--kind", "assets"])) { error in
            XCTAssertTrue(FixCommand.fullMessage(for: error).contains("Unknown kind 'assets'"), FixCommand.fullMessage(for: error))
        }
    }

    func testDeclarationsKindIsRefusedUntil41() {
        XCTAssertThrowsError(try FixCommand.parse(["--kind", "keys,declarations"])) { error in
            XCTAssertTrue(FixCommand.fullMessage(for: error).contains("planned for 4.1"), FixCommand.fullMessage(for: error))
        }
    }

    func testImportsRequireEffectiveEveryVariant() {
        assertImportsRefused(Configuration(), containing: "Pass '--every-variant'")
        let derivedData = everyVariant()
        derivedData.derivedDataPath = ["DerivedData"]
        assertImportsRefused(derivedData, containing: "'--derived-data-path' scans the given index stores as they are, so every_variant is ignored")
        XCTAssertNoThrow(try FixCommand.validateScope(of: everyVariant(), projectKind: .spm, allowPartialScan: false, kinds: [.imports]))
    }

    func testAllowPartialScanDoesNotLiftEveryVariantForImports() {
        XCTAssertThrowsError(try FixCommand.validateScope(of: Configuration(), projectKind: .spm, allowPartialScan: true, kinds: [.imports]))
    }

    func testImportsRefusedWithIndexStorePath() {
        let configuration = everyVariant()
        configuration.indexStorePath = ["/tmp/store"]
        assertImportsRefused(configuration, containing: "Remove '--index-store-path'")
    }

    func testApplyImportsRefusedWithSkipBuild() {
        let configuration = everyVariant()
        configuration.skipBuild = true
        assertImportsRefused(configuration, containing: "'--skip-build' (skip_build) skips the build")
    }

    func testSkipBuildRefusedForImportsDryRun() {
        // The refusal does not depend on '--apply': a dry run after a skipped build lists imports that cannot be verified.
        let configuration = everyVariant()
        configuration.skipBuild = true
        XCTAssertNotNil(FixCommand.importsRefusal(of: configuration, projectKind: .spm))
    }

    func testImportsRefusedForXcodeProjects() {
        assertImportsRefused(everyVariant(), projectKind: .xcode(projectPath: "App.xcodeproj"), containing: "does not fix Xcode projects")
    }

    func testGenericProjectRefusedForImports() {
        assertImportsRefused(everyVariant(), projectKind: .generic(genericProjectConfig: "project.json"), containing: "a generic project cannot")
    }

    func testImportsOnlyRunIgnoresDisabledLocalizedStringAnalysis() {
        let configuration = everyVariant()
        configuration.disableUnusedLocalizedStringAnalysis = true
        XCTAssertNoThrow(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false, kinds: [.imports]))
        XCTAssertThrowsError(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false, kinds: [.keys, .imports]))
    }

    func testDisabledImportAnalysisIsRefused() {
        let configuration = everyVariant()
        configuration.disableUnusedImportAnalysis = true
        assertImportsRefused(configuration, containing: "disable_unused_import_analysis")
    }

    func testNarrowingOptionsAllowedForImports() {
        let configuration = everyVariant()
        configuration.excludeTests = true
        configuration.excludeTargets = ["Other"]
        configuration.indexExclude = configuration.$indexExclude.defaultValue + ["Sources/Generated/**"]
        XCTAssertNoThrow(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false, kinds: [.imports]))
        XCTAssertThrowsError(try FixCommand.validateScope(of: configuration, projectKind: .spm, allowPartialScan: false, kinds: [.keys, .imports]))
    }

    func testAllowDirtyRefusedForImports() {
        XCTAssertThrowsError(try FixCommand.parse(["--kind", "imports", "--allow-dirty"])) { error in
            XCTAssertTrue(FixCommand.fullMessage(for: error).contains("'--allow-dirty' cannot be used with '--kind imports'"), FixCommand.fullMessage(for: error))
        }
        XCTAssertNoThrow(try FixCommand.parse(["--allow-dirty"]))
    }

    func testVerificationBuildsTests() {
        XCTAssertTrue(FixCommand.verificationBuildsTests)
    }

    func testFailedRebuildListsTheFilesWithErrors() {
        let log = """
        Compiling App A.swift
        /root/Sources/App/A.swift:3:7: error: cannot find 'Date' in scope
        /root/Sources/App/A.swift:9:1: error: cannot find 'URL' in scope
        /root/Tests/AppTests/BTests.swift:12:5: error: no such module 'Foundation'
        /root/Sources/App/C.swift:1:1: warning: unused variable
        error: fatalError
        """
        let error = runRebuild(failingWith: log)

        XCTAssertEqual(error?.files, ["Sources/App/A.swift", "Tests/AppTests/BTests.swift"])
        XCTAssertTrue(error?.description.contains("Files with errors:\n  Sources/App/A.swift\n  Tests/AppTests/BTests.swift") == true, "\(String(describing: error))")
        XCTAssertTrue(error?.description.contains(log) == true, "the log tail is kept")
    }

    func testFailedRebuildReadsAColouredLogAndShowsItWithoutEscapes() {
        let log = "/root/Sources/App/A.swift:4:15: \u{1B}[1;31merror: \u{1B}[1;39mcannot find 'genValue' in scope\u{1B}[0;0m\n\u{1B}]8;;file:///x\u{07}link\u{1B}]8;;\u{1B}\\"
        let error = runRebuild(failingWith: log)

        XCTAssertEqual(error?.files, ["Sources/App/A.swift"])
        let description = error?.description ?? ""
        XCTAssertFalse(description.contains("\u{1B}"), description)
        XCTAssertFalse(description.contains("\u{07}"), description)
        XCTAssertTrue(description.contains("A.swift:4:15: error: cannot find 'genValue' in scope\nlink"), description)
    }

    func testFailedRebuildSuggestsRetainOrInclude() {
        let error = runRebuild(failingWith: "error: linker command failed")

        XCTAssertEqual(error?.files, [])
        let description = error?.description ?? ""
        XCTAssertTrue(description.contains("retain_unused_imported_modules"), description)
        XCTAssertTrue(description.contains("--include"), description)
        XCTAssertTrue(description.contains("'swift' 'build'") || description.contains("swift build"), description)
    }

    func testVerificationBuildIsAnnouncedBeforeItStarts() throws {
        var events: [String] = []
        try FixCommand.explainingFailedRebuild(relativeTo: FilePath("/root"), announce: { events.append($0) }, build: {
            events.append("build")
        })
        XCTAssertEqual(events, [FixCommand.verificationBuildNotice, "build"])
    }

    private func runRebuild(failingWith log: String) -> FailedRebuild? {
        do {
            try FixCommand.explainingFailedRebuild(relativeTo: FilePath("/root"), announce: { _ in }, build: {
                throw PeripheryError.verificationBuildFailed(cmd: ["swift", "build"], logTail: log)
            })
        } catch let error as FailedRebuild {
            return error
        } catch {
            XCTFail("\(error)")
        }
        return nil
    }
}
