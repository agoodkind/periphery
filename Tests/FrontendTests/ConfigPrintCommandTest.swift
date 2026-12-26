import Foundation
@testable import TestShared
import XCTest

/// Runs `periphery config print` on configuration files written to a temporary directory.
final class ConfigPrintCommandTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-print")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testPrintsTheGivenSettingsAsVersion2OnStdout() throws {
        try writeFile("strict: true\n", named: ".periphery.yml", in: directory)

        let output = try print([])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertTrue(output.stdout.hasSuffix("\nversion: 2\n\nreport:\n  strict: true\n"), output.stdout)
        XCTAssertEqual(output.stderr, "")
    }

    func testJSONFormatPrintsAParseableDocument() throws {
        try writeFile("version: 2\nreport:\n  strict: true\n", named: ".periphery.yml", in: directory)

        let output = try print(["--all", "--format", "json"])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.stdout.utf8)) as? [String: Any], output.stdout)

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertEqual((object["report"] as? [String: Any])?["strict"] as? Bool, true)
        XCTAssertEqual((object["build"] as? [String: Any])?["skip"] as? Bool, false)
    }

    func testWithoutAFileThePrintedConfigurationIsEmpty() throws {
        let output = try print([])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertTrue(output.stdout.hasSuffix("\nversion: 2\n"), output.stdout)
    }

    // MARK: - Private

    private struct Output {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private func print(_ arguments: [String]) throws -> Output {
        let output = try runCapturingOutput(
            locatePeripheryExecutable(near: Self.self),
            ["config", "print", "--project-root", directory.path] + arguments,
            outputDirectory: directory
        )
        return try Output(
            status: output.status,
            stdout: XCTUnwrap(String(data: output.stdout, encoding: .utf8)),
            stderr: XCTUnwrap(String(data: output.stderr, encoding: .utf8))
        )
    }
}
