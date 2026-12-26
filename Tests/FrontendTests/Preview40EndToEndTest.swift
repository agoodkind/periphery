import Foundation
@testable import TestShared
import XCTest

/// Runs the `periphery` executable on a Swift package with the 4.0 preview turned on (`--preview 4.0` or the
/// `preview` key): the settings left out take their 4.0 defaults, the ones given win, the options removed in 4.0 are
/// usage errors.
final class Preview40EndToEndTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-preview-40")
        try write("Package.swift", """
        // swift-tools-version:5.9
        import PackageDescription
        let package = Package(name: "Fixture", targets: [.target(name: "Fixture")])
        """)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources/Fixture"), withIntermediateDirectories: true)
        try write("Sources/Fixture/Fixture.swift", "struct UnusedFixtureType {}\n")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testPreviewTurnsOnEveryVariantExitCodesV2AndBaselineFormat3() throws {
        let scan = try run(["scan", "--preview", "4.0", "--verbose", "--write-baseline", "baseline.json"])

        XCTAssertEqual(scan.status, 0, scan.stderr)
        XCTAssertTrue(scan.stderr.contains("4.0 preview: every_variant: true, exit_codes: v2, baseline_format: 3; settings you give win."), scan.stderr)
        XCTAssertTrue((scan.stdout + scan.stderr).contains("every_variant: true"), "every_variant is in effect")
        let baseline = try String(contentsOf: directory.appendingPathComponent("baseline.json"), encoding: .utf8)
        XCTAssertTrue(baseline.replacingOccurrences(of: " ", with: "").contains("\"version\":3"), baseline)

        let refused = try run(["scan", "--preview", "4.0", "--skip-stdout-results"])
        XCTAssertEqual(refused.status, 2, "a refused combination exits with the v2 status: \(refused.stderr)")
        XCTAssertEqual(try run(["scan", "--skip-stdout-results"]).status, 1, "v1 without the preview")
    }

    func testExplicitSettingsWinOverThePreview() throws {
        let explicit = try run(["scan", "--preview", "4.0", "--no-every-variant", "--exit-codes", "v1", "--baseline-format", "2", "--skip-stdout-results"])
        XCTAssertEqual(explicit.status, 1, explicit.stderr)
        XCTAssertTrue(explicit.stderr.contains("4.0 preview: no default applied; settings you give win."), explicit.stderr)

        try write(".periphery.yml", "exit_codes: v1\nskip_stdout_results: true\n")
        XCTAssertEqual(try run(["scan", "--preview", "4.0"]).status, 1, "the file's exit_codes wins over the preview")
        XCTAssertEqual(try run(["scan", "--preview", "4.0", "--exit-codes", "v2"]).status, 2, "the command line wins over the file")
    }

    func testPreviewNoticeIsPrintedUnderQuiet() throws {
        let scan = try run(["scan", "--preview", "4.0", "--quiet"])

        XCTAssertEqual(scan.status, 0, scan.stderr)
        XCTAssertEqual(occurrences(of: "4.0 preview: ", in: scan.stderr), 1, scan.stderr)
        XCTAssertFalse(scan.stdout.contains("4.0 preview: "), scan.stdout)
    }

    func testEveryVariantPreviewNoticeSilencedUnderThePreview() throws {
        let scan = try run(["scan", "--preview", "4.0"])

        XCTAssertEqual(scan.status, 0, scan.stderr)
        let output = scan.stdout + scan.stderr
        XCTAssertFalse(output.contains("every_variant is a 4.0 preview"), output)
        XCTAssertFalse(output.contains("platform conditional retention is redundant"), output)
    }

    func testExplicitEveryVariantKeepsTheNote() throws {
        let scan = try run(["scan", "--preview", "4.0", "--every-variant"])

        XCTAssertEqual(scan.status, 0, scan.stderr)
        XCTAssertTrue((scan.stdout + scan.stderr).contains("every_variant is a 4.0 preview"), scan.stdout + scan.stderr)
        XCTAssertTrue(scan.stderr.contains("4.0 preview: exit_codes: v2, baseline_format: 3;"), scan.stderr)
    }

    func testRemovedOptionsAreUsageErrorsUnderThePreview() throws {
        let noColor = try run(["scan", "--preview", "4.0", "--no-color"])
        XCTAssertEqual(noColor.status, 2, noColor.stderr)
        XCTAssertTrue(noColor.stderr.contains("'--no-color' is removed in 4.0"), noColor.stderr)

        try write(".periphery.yml", "preview: '4.0'\nexternal_encodable_protocols: [Foo]\n")
        let key = try run(["scan"])
        XCTAssertEqual(key.status, 2, key.stderr)
        XCTAssertTrue(key.stderr.contains("'external_encodable_protocols' is removed in 4.0"), key.stderr)
    }

    func testConfigCheckAppliesThePreview() throws {
        try write(".periphery.yml", "preview: '4.0'\nexternal_encodable_protocols: [Foo]\n")

        let check = try run(["config", "check"], disableUpdateCheck: false)

        XCTAssertEqual(check.status, 2, "v2 from the preview, the removed key an error: \(check.stderr)")
        XCTAssertTrue(check.stderr.contains("4.0 preview: every_variant: true, exit_codes: v2, baseline_format: 3"), check.stderr)
        XCTAssertTrue(check.stderr.contains("'external_encodable_protocols' is removed in 4.0"), check.stderr)
    }

    func testBaselineMigrateDefaultsToFormat3UnderThePreview() throws {
        try write("baseline.json", #"{"v1":{"usrs":[]}}"#)

        let migrate = try run(["baseline", "migrate", "--preview", "4.0", "--baseline", "baseline.json", "--apply"])

        XCTAssertEqual(migrate.status, 0, migrate.stderr)
        XCTAssertTrue(migrate.stderr.contains("baseline_format: 3"), migrate.stderr)
        let baseline = try String(contentsOf: directory.appendingPathComponent("baseline.json"), encoding: .utf8)
        XCTAssertTrue(baseline.replacingOccurrences(of: " ", with: "").contains("\"version\":3"), baseline)
    }

    // MARK: - Private

    private func write(_ name: String, _ contents: String) throws {
        try writeFile(contents, named: name, in: directory)
    }

    private func occurrences(of text: String, in output: String) -> Int {
        output.components(separatedBy: text).count - 1
    }

    private func run(_ arguments: [String], disableUpdateCheck: Bool = true) throws -> (status: Int32, stdout: String, stderr: String) {
        let output = directory.appendingPathComponent("output")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let result = try runCapturingOutput(
            locatePeripheryExecutable(near: Self.self),
            arguments + (disableUpdateCheck ? ["--disable-update-check"] : []),
            currentDirectoryURL: directory,
            outputDirectory: output,
            timeout: (seconds: 600, name: "periphery \(arguments.joined(separator: " "))")
        )
        return try (result.status, XCTUnwrap(String(data: result.stdout, encoding: .utf8)), XCTUnwrap(String(data: result.stderr, encoding: .utf8)))
    }
}
