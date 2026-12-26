import Foundation
@testable import TestShared
import XCTest

/// Runs `periphery config migrate` on configuration files written to a temporary directory.
final class ConfigMigrateCommandTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-migrate")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testWithoutApplyPrintsTheVersion2FileAndLeavesTheFileUntouched() throws {
        try write(".periphery.yml", "strict: true\n")

        let output = try migrate([])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertTrue(output.stdout.contains("version: 2\n\nreport:\n  strict: true\n"), output.stdout)
        XCTAssertEqual(try read(".periphery.yml"), "strict: true\n")
    }

    func testApplyWritesTheVersion2FileInPlace() throws {
        try write(".periphery.yml", "strict: true\n")
        let printed = try migrate([]).stdout

        let output = try migrate(["--apply"])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertEqual(output.stdout, "")
        XCTAssertEqual(output.stderr, ".periphery.yml: migrated to version 2\n")
        XCTAssertEqual(try read(".periphery.yml"), printed)
    }

    func testFileAlreadyAtVersion2IsLeftUnchanged() throws {
        try write(".periphery.yml", "version: 2\nreport:\n  strict: true\n")

        let output = try migrate(["--apply"])

        XCTAssertEqual(output.status, 0, output.stderr)
        XCTAssertEqual(output.stdout, "")
        XCTAssertEqual(output.stderr, ".periphery.yml already declares 'version: 2', nothing to migrate\n")
        XCTAssertEqual(try read(".periphery.yml"), "version: 2\nreport:\n  strict: true\n")
    }

    func testApplyRefusesAFileOutsideTheProjectRoot() throws {
        try write("shared.yml", "strict: true\n")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("app"), withIntermediateDirectories: true)

        let output = try migrate(["--apply", "--config", "../shared.yml"], projectRoot: "app")

        XCTAssertEqual(output.status, 1)
        XCTAssertTrue(output.stderr.contains("outside"), output.stderr)
        XCTAssertTrue(output.stderr.contains("only rewrites a file inside the project root"), output.stderr)
        XCTAssertEqual(try read("shared.yml"), "strict: true\n")
    }

    // MARK: - Private

    private struct Output {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private func write(_ name: String, _ contents: String) throws {
        try writeFile(contents, named: name, in: directory)
    }

    private func read(_ name: String) throws -> String {
        try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
    }

    private func migrate(_ arguments: [String], projectRoot: String? = nil) throws -> Output {
        let root = projectRoot.map { directory.appendingPathComponent($0) } ?? directory!
        let output = try runCapturingOutput(
            locatePeripheryExecutable(near: Self.self),
            ["config", "migrate", "--project-root", root.path] + arguments,
            outputDirectory: directory
        )
        return try Output(
            status: output.status,
            stdout: XCTUnwrap(String(data: output.stdout, encoding: .utf8)),
            stderr: XCTUnwrap(String(data: output.stderr, encoding: .utf8))
        )
    }
}
