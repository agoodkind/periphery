@testable import Configuration
import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest

final class PreviewDefaultsTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-preview-defaults")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testPreviewFillsEveryVariantExitCodesAndBaselineFormat() throws {
        let configuration = try loaded("preview: 4.0\n")

        let applied = PreviewDefaults.apply(to: configuration, projectKind: .spm)

        XCTAssertEqual(applied, [.everyVariant, .exitCodes(.v2), .baselineFormat(.v3)])
        XCTAssertEqual(applied.map(\.description), ["every_variant: true", "exit_codes: v2", "baseline_format: 3"])
        XCTAssertTrue(configuration.everyVariant)
        XCTAssertEqual(configuration.variantConfigurations, [], "only Debug is built")
        XCTAssertEqual(configuration.exitCodes, .v2)
        XCTAssertEqual(configuration.baselineFormat, .v3)
        XCTAssertEqual(PreviewDefaults.defaults(for: try loaded(""), projectKind: .spm), [], "nothing without the preview")
        XCTAssertEqual(PreviewDefaults.defaults(for: configuration, projectKind: .generic(genericProjectConfig: "g.json")).map(\.key), ["exit_codes", "baseline_format"])
    }

    func testExplicitSettingsWinOverThePreview() throws {
        let configuration = try loaded("preview: '4.0'\nevery_variant: false\nexit_codes: v1\nbaseline_format: 2\n")

        XCTAssertEqual(PreviewDefaults.apply(to: configuration, projectKind: .spm), [])
        XCTAssertFalse(configuration.everyVariant)
        XCTAssertEqual(configuration.exitCodes, .v1)
        XCTAssertEqual(configuration.baselineFormat, .v2)
    }

    func testPreviewLeavesSettingsNotGiven() throws {
        let configuration = try loaded("preview: 4.0\n")

        PreviewDefaults.apply(to: configuration, projectKind: .spm)

        XCTAssertTrue(configuration.$preview.isGiven)
        XCTAssertFalse(configuration.$everyVariant.isGiven)
        XCTAssertFalse(configuration.$exitCodes.isGiven)
        XCTAssertFalse(configuration.$baselineFormat.isGiven)
    }

    func testUnknownPreviewVersionIsRefused() throws {
        var warnings: [String] = []
        let configuration = try loaded("preview: 5.0\n") { warnings.append($0) }

        XCTAssertNil(configuration.preview)
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.contains("'preview' has invalid value '5.0' (expected one of 4.0)") == true, "\(warnings)")
        XCTAssertThrowsError(try ConfigurationV2(yaml: "version: 2\npreview: '3.0'\n"))
    }

    func testRemovedOptionsAreListedUnderThePreview() throws {
        let configuration = try loaded("preview: 4.0\nexternal_encodable_protocols: [P]\n")

        XCTAssertEqual(PreviewDefaults.removedOptionsInUse(configuration, noColor: true), ["--no-color", "external_encodable_protocols"])
        XCTAssertEqual(PreviewDefaults.removedOptionsInUse(try loaded("preview: 4.0\n"), noColor: false), [])
        XCTAssertEqual(PreviewDefaults.removedOptionsInUse(try loaded("external_encodable_protocols: [P]\n"), noColor: true), [], "allowed without the preview")
    }

    func testXcodeNameRetentionOffOnlyWithEffectiveEveryVariant() throws {
        let xcode = ProjectKind.xcode(projectPath: "App.xcodeproj")

        let filled = try loaded("preview: 4.0\n")
        PreviewDefaults.apply(to: filled, projectKind: xcode)
        XCTAssertTrue(PreviewDefaults.turnsOffPlatformConditionalRetention(filled, projectKind: xcode))
        XCTAssertFalse(PreviewDefaults.turnsOffPlatformConditionalRetention(filled, projectKind: .spm))

        let singleVariant = try loaded("preview: 4.0\nevery_variant: false\n")
        PreviewDefaults.apply(to: singleVariant, projectKind: xcode)
        XCTAssertFalse(PreviewDefaults.turnsOffPlatformConditionalRetention(singleVariant, projectKind: xcode))

        let explicit = try loaded("preview: 4.0\ndisable_platform_conditional_retention: false\n")
        PreviewDefaults.apply(to: explicit, projectKind: xcode)
        XCTAssertFalse(PreviewDefaults.turnsOffPlatformConditionalRetention(explicit, projectKind: xcode))

        let withoutPreview = try loaded("every_variant: true\n")
        XCTAssertFalse(PreviewDefaults.turnsOffPlatformConditionalRetention(withoutPreview, projectKind: xcode))
    }

    func testConfigMigrateKeepsPreview() throws {
        try write("# header\n\npreview: 4.0\nstrict: true\n")

        let result = try inDirectory { try Configuration.migratedToV2(file: ".periphery.yml") }
        guard case let .migrated(yaml) = result else { return XCTFail("already version 2") }

        XCTAssertTrue(yaml.contains("version: 2\npreview:"), yaml)
        XCTAssertFalse(yaml.contains("  preview"), yaml)
        try write(yaml)
        let configuration = try loaded(nil)
        XCTAssertEqual(configuration.preview, .v4)
        XCTAssertTrue(configuration.strict)
    }

    func testConfigPrintShowsResolvedPreviewValues() throws {
        try write("version: 2\npreview: '4.0'\nreport:\n  strict: true\n")
        let configuration = try loaded(nil)

        let output = try inDirectory { try configuration.printedV2(all: false, format: .yaml) }.output

        XCTAssertTrue(output.contains("version: 2\npreview:"), output)
        XCTAssertTrue(output.contains("  exit_codes: v2\n"), output)
        XCTAssertTrue(output.contains("\nbaseline:\n  format: 3\n"), output)
        XCTAssertTrue(output.contains("\nvariants:\n  every: true\n"), output)
        XCTAssertFalse(configuration.$exitCodes.isGiven)
    }

    // MARK: - Private

    func testXcodeEveryVariantUnderThePreviewTurnsPlatformConditionalRetentionOffWithoutMarkingItGiven() throws {
        let xcode = try loaded("preview: '4.0'\n")
        PreviewDefaults.apply(to: xcode, projectKind: .xcode(projectPath: "App.xcodeproj"))
        PreviewDefaults.applyPlatformConditionalRetention(to: xcode, projectKind: .xcode(projectPath: "App.xcodeproj"))
        XCTAssertTrue(xcode.disablePlatformConditionalRetention)
        XCTAssertFalse(xcode.$disablePlatformConditionalRetention.isGiven)

        let package = try loaded("preview: '4.0'\n")
        package.disablePlatformConditionalRetention = false
        PreviewDefaults.apply(to: package, projectKind: .spm)
        PreviewDefaults.applyPlatformConditionalRetention(to: package, projectKind: .spm)
        XCTAssertTrue(package.everyVariant)
        XCTAssertFalse(package.disablePlatformConditionalRetention, "a Swift package keeps name-based retention")

        let given = try loaded("preview: '4.0'\ndisable_platform_conditional_retention: false\n")
        PreviewDefaults.apply(to: given, projectKind: .xcode(projectPath: "App.xcodeproj"))
        PreviewDefaults.applyPlatformConditionalRetention(to: given, projectKind: .xcode(projectPath: "App.xcodeproj"))
        XCTAssertFalse(given.disablePlatformConditionalRetention, "a given setting wins")
    }

    func testPreviewWarnsAboutExplicitPlatformRetentionOnXcode() throws {
        let configuration = try loaded("preview: '4.0'\ndisable_platform_conditional_retention: false\n")
        let warning = PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: .xcode(projectPath: "App.xcodeproj"))
        XCTAssertEqual(warning, "'disable_platform_conditional_retention: false' keeps name-based platform retention, which 4.0 removes for Xcode projects; scan with 'every_variant' instead.")
    }

    func testNoPlatformRetentionWarningWithoutThePreview() throws {
        let configuration = try loaded("disable_platform_conditional_retention: false\n")
        XCTAssertNil(PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: .xcode(projectPath: "App.xcodeproj")))
    }

    func testNoPlatformRetentionWarningForSwiftPackages() throws {
        let configuration = try loaded("preview: '4.0'\ndisable_platform_conditional_retention: false\n")
        XCTAssertNil(PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: .spm))
    }

    func testNoPlatformRetentionWarningWhenNotGiven() throws {
        let configuration = try loaded("preview: '4.0'\n")
        PreviewDefaults.apply(to: configuration, projectKind: .xcode(projectPath: "App.xcodeproj"))
        configuration.disablePlatformConditionalRetention = false
        XCTAssertNil(PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: .xcode(projectPath: "App.xcodeproj")))
        let enabled = try loaded("preview: '4.0'\ndisable_platform_conditional_retention: true\n")
        XCTAssertNil(PreviewDefaults.platformRetentionWarning(for: enabled, projectKind: .xcode(projectPath: "App.xcodeproj")))
    }

    func testExitCodesOfAConfigurationBeforeItsDefaults() throws {
        XCTAssertEqual(PreviewDefaults.exitCodes(of: try loaded("preview: '4.0'\n")), .v2)
        XCTAssertEqual(PreviewDefaults.exitCodes(of: try loaded("preview: '4.0'\nexit_codes: v1\n")), .v1)
        XCTAssertEqual(PreviewDefaults.exitCodes(of: try loaded("")), .v1)
    }

    private func loaded(_ yaml: String?, warning: @escaping (String) -> Void = { XCTFail("unexpected warning: \($0)") }) throws -> Configuration {
        if let yaml {
            try write(yaml)
        }
        let configuration = Configuration()
        try inDirectory {
            try configuration.load(from: FilePath(".periphery.yml"), warn: warning)
        }
        return configuration
    }

    private func inDirectory<Result>(_ body: () throws -> Result) throws -> Result {
        let previous = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(directory.path))
        defer { FileManager.default.changeCurrentDirectoryPath(previous) }
        return try body()
    }

    private func write(_ yaml: String) throws {
        try yaml.write(to: directory.appendingPathComponent(".periphery.yml"), atomically: true, encoding: .utf8)
    }
}
