import Foundation
@testable import TestShared
import XCTest

/// Runs `periphery config check` on configuration files written to a temporary directory.
final class ConfigCheckCommandTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-check")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testValidFileExitsZeroAndPrintsOk() throws {
        try write(".periphery.yml", "strict: true\nformat: json\nreport_exclude:\n  - path: Generated/**\n    kinds: [unused.function]\n")

        let output = try check([])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertEqual(output.stdout, ".periphery.yml: ok\n")
        XCTAssertEqual(output.stderr, "")
    }

    func testEveryVariantKeysAreRecognized() throws {
        try write(".periphery.yml", "every_variant: true\nvariant_platforms: [iOS, macOS]\nvariant_configurations: [all]\nvariant_conditions: [BETA]\nvariant_triples: [x86_64-unknown-linux-gnu]\n")

        let output = try check([])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertEqual(output.stdout, ".periphery.yml: ok\n")
    }

    func testUnknownKeyExitsOneWithTheSuggestion() throws {
        try write("custom.yml", "retain_pubic: true\n")

        let output = try check(["--config", "custom.yml"])

        XCTAssertEqual(output.status, 1)
        XCTAssertEqual(output.warnings, ["warning: custom.yml: invalid key 'retain_pubic' (did you mean 'retain_public'?)"])
        XCTAssertTrue(output.stderr.contains("custom.yml: 1 problem found"), output.stderr)
    }

    func testWrongTypeExitsOneWithTheTypeMessage() throws {
        try write(".periphery.yml", "strict: 1\n")

        let output = try check([])

        XCTAssertEqual(output.status, 1)
        XCTAssertEqual(output.warnings, ["warning: .periphery.yml: 'strict' expects a boolean, got the integer 1"])
    }

    func testUnknownReportExcludeKindExitsOneWithTheScanError() throws {
        try write(".periphery.yml", "report_exclude:\n  - path: Sources/**\n    kinds: [unsed]\n")

        let output = try check([])

        XCTAssertEqual(output.status, 1)
        XCTAssertTrue(output.stderr.contains("error: report_exclude: unknown result kind 'unsed' for 'Sources/**'"), output.stderr)
    }

    func testUnknownKindInTheCompactReportExcludeFormExitsOne() throws {
        try write(".periphery.yml", "report_exclude:\n  - \"**/x.swift:unused.function,bogus\"\n")

        let output = try check([])

        XCTAssertEqual(output.status, 1)
        XCTAssertTrue(output.stderr.contains("error: report_exclude: unknown result kind 'bogus' for '**/x.swift'"), output.stderr)
    }

    func testMissingFileExitsOne() throws {
        let given = try check(["--config", "missing.yml"])
        XCTAssertEqual(given.status, 1)
        XCTAssertTrue(given.stderr.contains("missing.yml"), given.stderr)

        let none = try check([])
        XCTAssertEqual(none.status, 1)
        XCTAssertTrue(none.stderr.contains("No configuration file"), none.stderr)
    }

    func testExitCodesV2ExitsWithTwoOnAnError() throws {
        try write(".periphery.yml", "skip_stdout_results: true\n")
        XCTAssertEqual(try check(["--exit-codes", "v2"]).status, 2)
        XCTAssertEqual(try check(["--exit-codes", "v2", "--strict"]).status, 2)

        try write(".periphery.yml", "strict: [\n")
        XCTAssertEqual(try check(["--exit-codes", "v2"]).status, 2)
        XCTAssertEqual(try check([]).status, 1)

        XCTAssertEqual(try check(["--exit-codes", "v2", "--config", "missing.yml"]).status, 2)
    }

    func testFormat2ProblemsAreErrorsWithTheirLine() throws {
        try write(".periphery.yml", "version: 2\nproject:\n  schemse: [App]\nreport:\n  format: xml\n  strict: maybe\n")

        let output = try check([])
        XCTAssertEqual(output.status, 1, output.stderr)
        XCTAssertTrue(output.stderr.contains("error: .periphery.yml:3:3: unknown key 'project.schemse' (did you mean 'project.schemes'?)"), output.stderr)
        XCTAssertTrue(output.stderr.contains("error: .periphery.yml:6:11: 'report.strict': expected a boolean, got 'maybe'"), output.stderr)
        XCTAssertTrue(output.stderr.contains(".periphery.yml: 3 problems found"), output.stderr)
        XCTAssertEqual(try check(["--strict"]).status, 1)
        XCTAssertEqual(try check(["--exit-codes", "v2"]).status, 2)

        try write(".periphery.yml", "version: 2\nreport:\n  strict: true\n")
        let valid = try check(["--exit-codes", "v2", "--strict"])
        XCTAssertEqual(valid.status, 0, valid.stderr)
        XCTAssertEqual(valid.stdout, ".periphery.yml: ok\n")
    }

    func testExitCodesV2ExitsWithZeroOnWarningsAndOneWithStrict() throws {
        try write(".periphery.yml", "retain_pubic: true\n")

        let warnings = try check(["--exit-codes", "v2"])
        XCTAssertEqual(warnings.status, 0, warnings.stderr)
        XCTAssertEqual(warnings.warnings.first, "warning: .periphery.yml: invalid key 'retain_pubic' (did you mean 'retain_public'?)")

        XCTAssertEqual(try check(["--exit-codes", "v2", "--strict"]).status, 1)
        XCTAssertEqual(try check([]).status, 1)
        XCTAssertEqual(try check(["--strict"]).status, 1)
    }

    #if os(macOS)
        func testCheckProjectReportsAnUnknownSchemeWithTheExistingOnes() throws {
            try write(".periphery.yml", "project: \(Self.uikitProject)\nschemes: [UIKitProjct]\nexclude_targets: [Missing]\nvariant_configurations: [Debug, Staging]\n")

            let output = try check(["--check-project"])

            XCTAssertEqual(output.status, 1)
            XCTAssertTrue(output.stderr.contains("error: 'schemes' names the scheme 'UIKitProjct', which the project does not have (did you mean 'UIKitProject'?). Existing schemes: 'LocalPackageTarget', 'NotificationServiceExtension', 'Scheme With Spaces', 'UIKitProject'."), output.stderr)
            XCTAssertTrue(output.stderr.contains("'exclude_targets' names the target 'Missing'"), output.stderr)
            XCTAssertTrue(output.stderr.contains("'variant_configurations' names the build configuration 'Staging'"), output.stderr)
            XCTAssertTrue(output.stderr.contains("3 problems found"), output.stderr)
            XCTAssertEqual(try check(["--check-project", "--exit-codes", "v2"]).status, 2)
            XCTAssertEqual(try check([]).status, 0, "the project is checked only with --check-project")
        }

        func testCheckProjectAcceptsKnownSchemesTargetsAndConfigurations() throws {
            try write(".periphery.yml", "project: \(Self.uikitProject)\nschemes: [UIKitProject]\nexclude_targets: [UIKitProjectTests]\nvariant_configurations: [Release, all]\n")

            let output = try check(["--check-project"])

            XCTAssertEqual(output.status, 0, output.stderr)
            XCTAssertEqual(output.stdout, ".periphery.yml: ok\n")
        }

    #endif

    func testCheckProjectReportsAMissingProject() throws {
        try write(".periphery.yml", "project: Missing.xcodeproj\nschemes: [App]\n")

        let output = try check(["--check-project", "--exit-codes", "v2"])

        XCTAssertEqual(output.status, 2)
        XCTAssertTrue(output.stderr.contains("error: The project 'Missing.xcodeproj' does not exist."), output.stderr)
    }

    func testCheckProjectReportsAnUnknownPackageTarget() throws {
        try write("Package.swift", "// swift-tools-version:5.9\nimport PackageDescription\nlet package = Package(name: \"Pkg\", targets: [.target(name: \"Core\")])\n")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources/Core"), withIntermediateDirectories: true)
        try write("Sources/Core/Core.swift", "public struct Core {}\n")
        try write(".periphery.yml", "exclude_targets: [Core, Cor2]\n")

        let output = try check(["--check-project"])

        XCTAssertEqual(output.status, 1)
        XCTAssertTrue(output.stderr.contains("error: 'exclude_targets' names the target 'Cor2', which the project does not have (did you mean 'Core'?). Existing targets: 'Core'."), output.stderr)
        XCTAssertEqual(try check(["--check-project", "--exit-codes", "v2"]).status, 2)

        try write(".periphery.yml", "exclude_targets: [Core]\n")
        XCTAssertEqual(try check(["--check-project"]).status, 0)
    }

    private static var uikitProject: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("XcodeTests/UIKitProject/UIKitProject.xcodeproj").path
    }

    // MARK: - Private

    private struct Output {
        let status: Int32
        let stdout: String
        let stderr: String

        var warnings: [String] {
            stderr.split(separator: "\n").map(String.init).filter { $0.hasPrefix("warning: ") }
        }
    }

    private func write(_ name: String, _ contents: String) throws {
        try writeFile(contents, named: name, in: directory)
    }

    func testOptionCombinationsTheScanRejectsExitOne() throws {
        for (contents, message) in [
            ("skip_stdout_results: true\n", "requires '--write-results'"),
            ("changed_lines: true\n", "requires '--changed-since'"),
            ("cache_max_age_days: -1\n", "'cache_max_age_days' setting must be 0 or more"),
            ("cache_max_size_gb: -1\n", "'cache_max_size_gb' setting must be 0 or more"),
        ] {
            try write(".periphery.yml", contents)

            let output = try check([])

            XCTAssertEqual(output.status, 1, contents)
            XCTAssertTrue(output.stderr.contains(message), output.stderr)
        }
    }

    private func check(_ arguments: [String]) throws -> Output {
        let output = try runCapturingOutput(
            locatePeripheryExecutable(near: Self.self),
            ["config", "check", "--project-root", directory.path] + arguments,
            outputDirectory: directory
        )
        return try Output(
            status: output.status,
            stdout: XCTUnwrap(String(data: output.stdout, encoding: .utf8)),
            stderr: XCTUnwrap(String(data: output.stderr, encoding: .utf8))
        )
    }
}
