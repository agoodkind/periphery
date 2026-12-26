import Foundation
@testable import TestShared
import XCTest

/// Runs a scan with a fake `swift` and checks the warning that suggests `config migrate` for a format 1 file: printed
/// once on stderr, silenced by `--quiet`, absent for a format 2 file and without a file, stdout unchanged.
final class Format1WarningEndToEndTest: XCTestCase {
    private let warning = "uses format 1; 'periphery config migrate' writes format 2."
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-format1-warning")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testFormat1FileIsReportedOnceWithStdoutUnchanged() throws {
        try writeFile("strict: true\n", named: ".periphery.yml", in: directory)
        let format1 = try run([])
        try FileManager.default.removeItem(at: directory.appendingPathComponent(".periphery.yml"))
        try writeFile("version: 2\nreport:\n  strict: true\n", named: ".periphery.yml", in: directory)
        let format2 = try run([])

        XCTAssertEqual(occurrences(of: "Configuration file '.periphery.yml' \(warning)", in: format1.stderr), 1, format1.stderr)
        XCTAssertEqual(format1.stdout, format2.stdout)
        XCTAssertEqual(format1.status, format2.status)
    }

    func testFormat1WarningIsSilencedByQuiet() throws {
        try writeFile("strict: true\n", named: ".periphery.yml", in: directory)

        let quiet = try run(["--quiet"])
        XCTAssertFalse(quiet.stderr.contains(warning), quiet.stderr)
    }

    func testFormat2FileIsNotReported() throws {
        try writeFile("version: 2\nreport:\n  strict: true\n", named: ".periphery.yml", in: directory)

        let run = try run([])
        XCTAssertFalse(run.stderr.contains(warning), run.stderr)
    }

    func testNoConfigurationFileIsNotReported() throws {
        let run = try run([])
        XCTAssertFalse(run.stderr.contains(warning), run.stderr)
    }

    // MARK: - Private

    private func occurrences(of text: String, in output: String) -> Int {
        output.components(separatedBy: text).count - 1
    }

    /// Runs a scan of a directory without a project, which fails once the configuration is prepared, after the warnings.
    private func run(_ arguments: [String]) throws -> (status: Int32, stdout: String, stderr: String) {
        let bin = directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try writeFile("#!/bin/sh\necho 'Swift version 6.2 (swift-6.2-RELEASE)'\n", named: "bin/swift", in: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.appendingPathComponent("swift").path)

        let stdoutFile = directory.appendingPathComponent("stdout.txt")
        let stderrFile = directory.appendingPathComponent("stderr.txt")
        FileManager.default.createFile(atPath: stdoutFile.path, contents: nil)
        FileManager.default.createFile(atPath: stderrFile.path, contents: nil)

        let process = Process()
        process.executableURL = try locatePeripheryExecutable(near: Self.self)
        process.arguments = ["scan", "--disable-update-check"] + arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = bin.path + ":" + (environment["PATH"] ?? "")
        process.environment = environment
        process.standardOutput = try FileHandle(forWritingTo: stdoutFile)
        process.standardError = try FileHandle(forWritingTo: stderrFile)
        try process.run()
        process.waitUntilExit()

        return try (
            process.terminationStatus,
            String(contentsOf: stdoutFile, encoding: .utf8),
            String(contentsOf: stderrFile, encoding: .utf8)
        )
    }
}
