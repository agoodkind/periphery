import Foundation
@testable import TestShared
import XCTest

/// Runs the `periphery` executable with a fake `swift` and checks the deprecation warnings of 3.32.0: printed on
/// stderr once per run, even with `--quiet`, with stdout and the exit status unchanged.
final class DeprecationWarningsEndToEndTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-deprecations")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testNoColorIsReportedOnceEvenWithQuiet() throws {
        try assertWarning("'--no-color' is deprecated and will be removed in 4.0", for: ["--no-color"])
    }

    func testExternalEncodableProtocolsOptionIsReportedOnceEvenWithQuiet() throws {
        try assertWarning("'external_encodable_protocols' ('--external-encodable-protocols') is deprecated and will be removed in 4.0", for: ["--external-encodable-protocols", "Foo"])
    }

    func testExternalEncodableProtocolsKeyIsReportedOnceEvenWithQuiet() throws {
        try writeFile("external_encodable_protocols: [Foo]\n", named: ".periphery.yml", in: directory)

        let run = try run([], swiftVersion: "6.2")
        XCTAssertEqual(occurrences(of: "'external_encodable_protocols' ('--external-encodable-protocols') is deprecated", in: run.stderr), 1, run.stderr)
    }

    func testToolchainOlderThanSwift62IsNotedOnceEvenWithQuiet() throws {
        let note = "Swift 6.2 will be the minimum toolchain from periphery 4.0; this toolchain is Swift 6.1.2. periphery 3.x stays available for older toolchains."
        let old = try run(["--quiet"], swiftVersion: "6.1.2")
        let current = try run(["--quiet"], swiftVersion: "6.2")

        XCTAssertEqual(occurrences(of: note, in: old.stderr), 1, old.stderr)
        XCTAssertFalse(current.stderr.contains("will be the minimum toolchain"), current.stderr)
        XCTAssertEqual(old.stdout, current.stdout)
        XCTAssertEqual(old.status, current.status)
    }

    func testPlatformConditionalRetentionOnXcodeProjectIsReportedOnceEvenWithQuiet() throws {
        let warning = "'disable_platform_conditional_retention' ('--disable-platform-conditional-retention') has no effect on Xcode projects from periphery 4.0"
        let xcode = ["--project", "App.xcodeproj"]

        for value in ["--disable-platform-conditional-retention", "--no-disable-platform-conditional-retention"] {
            let quiet = try run(xcode + [value, "--quiet"], swiftVersion: "6.2")
            XCTAssertEqual(occurrences(of: warning, in: quiet.stderr), 1, quiet.stderr)
        }

        let unset = try run(xcode + ["--quiet"], swiftVersion: "6.2")
        XCTAssertFalse(unset.stderr.contains(warning), unset.stderr)
    }

    func testPlatformConditionalRetentionKeyOnXcodeProjectIsReported() throws {
        try writeFile("project: App.xcodeproj\ndisable_platform_conditional_retention: true\n", named: ".periphery.yml", in: directory)

        let run = try run(["--quiet"], swiftVersion: "6.2")
        XCTAssertEqual(occurrences(of: "'disable_platform_conditional_retention' ('--disable-platform-conditional-retention') has no effect on Xcode projects", in: run.stderr), 1, run.stderr)
    }

    func testPlatformConditionalRetentionOnSwiftPackageIsNotReported() throws {
        try writeFile("// swift-tools-version:5.9\n", named: "Package.swift", in: directory)

        let run = try run(["--no-disable-platform-conditional-retention"], swiftVersion: "6.2")
        XCTAssertFalse(run.stderr.contains("has no effect on Xcode projects"), run.stderr)
    }

    // MARK: - Private

    private func assertWarning(_ warning: String, for arguments: [String], file: StaticString = #filePath, line: UInt = #line) throws {
        let reference = try run(["--quiet"], swiftVersion: "6.2")
        let quiet = try run(arguments + ["--quiet"], swiftVersion: "6.2")
        let verbose = try run(arguments, swiftVersion: "6.2")

        XCTAssertFalse(reference.stderr.contains(warning), reference.stderr, file: file, line: line)
        XCTAssertEqual(occurrences(of: warning, in: quiet.stderr), 1, quiet.stderr, file: file, line: line)
        XCTAssertEqual(occurrences(of: warning, in: verbose.stderr), 1, verbose.stderr, file: file, line: line)
        XCTAssertEqual(quiet.stdout, reference.stdout, file: file, line: line)
        XCTAssertEqual(quiet.status, reference.status, file: file, line: line)
    }

    private func occurrences(of text: String, in output: String) -> Int {
        output.components(separatedBy: text).count - 1
    }

    /// Runs a scan of an empty directory, which fails once the configuration is prepared, after every warning.
    private func run(_ arguments: [String], swiftVersion: String) throws -> (status: Int32, stdout: String, stderr: String) {
        let bin = directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let swift = bin.appendingPathComponent("swift")
        try writeFile("#!/bin/sh\necho 'Swift version \(swiftVersion) (swift-\(swiftVersion)-RELEASE)'\n", named: "bin/swift", in: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: swift.path)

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
