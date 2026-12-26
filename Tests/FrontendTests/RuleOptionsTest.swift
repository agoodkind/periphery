import Configuration
import Foundation
@testable import Frontend
import Shared
@testable import TestShared
import XCTest

final class RuleOptionsTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-rule-options")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testEnableRuleSetsTheV1KeyOfEachRule() throws {
        let configuration = try merge([
            "--enable-rule", "unused-asset-color", "--enable-rule", "unassigned-optional", "--enable-rule", "test-only",
            "--enable-rule", "redundant-open", "--enable-rule", "missing-final",
        ])

        XCTAssertTrue(configuration.detectUnusedAssetCatalogColors)
        XCTAssertTrue(configuration.enableUnassignedOptionalAnalysis)
        XCTAssertTrue(configuration.reportTestOnly)
        XCTAssertTrue(configuration.enableOpenFinalAnalysis)
        XCTAssertFalse(configuration.detectUnusedAssetCatalogImages)
    }

    func testDisableRuleSetsTheV1KeyOfEachRule_invertedForTheKeysThatTurnARuleOff() throws {
        let configuration = try merge([
            "--disable-rule", "unused-import", "--disable-rule", "assign-only-property", "--disable-rule", "redundant-public",
            "--disable-rule", "unused-localized-string", "--disable-rule", "superfluous-ignore",
        ])

        XCTAssertTrue(configuration.disableUnusedImportAnalysis)
        XCTAssertTrue(configuration.retainAssignOnlyProperties)
        XCTAssertTrue(configuration.disableRedundantPublicAnalysis)
        XCTAssertTrue(configuration.disableUnusedLocalizedStringAnalysis)
        XCTAssertFalse(configuration.superfluousIgnoreComments)
    }

    func testRuleOptionsWinOverTheConfigurationFile() throws {
        let configuration = try merge(
            ["--disable-rule", "test-only", "--enable-rule", "unused-import"],
            file: "report_test_only: true\ndisable_unused_import_analysis: true\nenable_empty_extension_analysis: true\n"
        )

        XCTAssertFalse(configuration.reportTestOnly)
        XCTAssertFalse(configuration.disableUnusedImportAnalysis)
        XCTAssertTrue(configuration.enableEmptyExtensionAnalysis, "a rule not given keeps the value of the file")
    }

    func testRuleOptionsWinOverTheV1Flags() throws {
        let configuration = try merge(["--report-test-only", "--disable-rule", "test-only"])

        XCTAssertFalse(configuration.reportTestOnly)
    }

    func testEnablingARuleAlwaysCheckedChangesNothing() throws {
        let configuration = try merge(["--enable-rule", "unused", "--enable-rule", "redundant-protocol"])

        XCTAssertFalse(configuration.hasNonDefaultValues)
    }

    func testAnUnknownRuleIsAUsageErrorListingTheValidRules() throws {
        let error = try usageError(["--enable-rule", "unused-imports"])

        XCTAssertTrue(error.contains("Unknown rule 'unused-imports' for '--enable-rule'"), error)
        for rule in RuleIdentifier.allCases {
            XCTAssertTrue(error.contains(rule.rawValue), "\(rule.rawValue) is not listed: \(error)")
        }
        XCTAssertTrue(try usageError(["--disable-rule", "Unused"]).contains("Unknown rule 'Unused' for '--disable-rule'"))
    }

    func testARuleBothEnabledAndDisabledIsAUsageError() throws {
        let error = try usageError(["--enable-rule", "test-only", "--disable-rule", "test-only"])

        XCTAssertTrue(error.contains("'test-only' is given to both"), error)
    }

    func testDisablingARuleAlwaysCheckedIsAUsageError() throws {
        for rule in ["unused", "unused-parameter", "redundant-protocol"] {
            let error = try usageError(["--disable-rule", rule])

            XCTAssertTrue(error.contains("'\(rule)' is always checked and cannot be disabled"), error)
        }
    }

    func testRulesSharingAKeyMustBeGivenTogetherInTheSameDirection() throws {
        let open = try usageError(["--enable-rule", "redundant-open"])
        XCTAssertTrue(open.contains("'redundant-open' and 'missing-final' share the key 'enable_open_final_analysis'"), open)
        XCTAssertTrue(open.contains("--enable-rule redundant-open --enable-rule missing-final"), open)

        let metal = try usageError(["--disable-rule", "missing-metal-function"])
        XCTAssertTrue(metal.contains("--disable-rule missing-metal-function --disable-rule unused-metal-function"), metal)

        let split = try usageError(["--enable-rule", "redundant-open", "--disable-rule", "missing-final"])
        XCTAssertTrue(split.contains("share the key 'enable_open_final_analysis'"), split)

        let off = try merge(["--disable-rule", "redundant-open", "--disable-rule", "missing-final"], file: "enable_open_final_analysis: true\n")
        XCTAssertFalse(off.enableOpenFinalAnalysis)
    }

    func testFixTakesTheRuleOptions() throws {
        let command = try FixCommand.parse(["--enable-rule", "test-only", "--disable-rule", "unused-import"])

        XCTAssertEqual(command.scan.analysisOptions.enabledRules, ["test-only"])
        XCTAssertEqual(command.scan.analysisOptions.disabledRules, ["unused-import"])
    }

    // MARK: - Private

    private func merge(_ arguments: [String], file: String? = nil) throws -> Configuration {
        let command = try ScanCommand.parse(arguments)
        let configuration = Configuration()

        if let file {
            let path = directory.appendingPathComponent("periphery-\(UUID().uuidString).yml")
            try file.write(to: path, atomically: true, encoding: .utf8)
            try configuration.load(from: .init(path.path)) { XCTFail("Unexpected warning \($0)") }
        }

        command.apply(to: configuration)
        try command.applyRules(to: configuration)
        return configuration
    }

    private func usageError(_ arguments: [String], file: StaticString = #filePath, line: UInt = #line) throws -> String {
        do {
            _ = try merge(arguments)
        } catch let PeripheryError.usageError(message) {
            return message
        }
        XCTFail("\(arguments) was accepted", file: file, line: line)
        throw PeripheryError.usageError("accepted")
    }
}
