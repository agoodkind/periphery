import Foundation
@testable import TestShared
import XCTest

/// Runs the `periphery` executable and checks the exit status of each class of failure, with `--exit-codes v1`
/// (the default, every failure exits with 1) and `--exit-codes v2`.
final class ExitCodesEndToEndTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-exit-codes")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testRefusedOptionCombinationExitsWithTwo() throws {
        try assertStatuses(["scan", "--skip-stdout-results"], v1: 1, v2: 2, message: "requires '--write-results'")
    }

    func testUnknownRuleExitsWithTwo() throws {
        try assertStatuses(["scan", "--enable-rule", "no-such-rule"], v1: 1, v2: 2, message: "Unknown rule 'no-such-rule'")
    }

    func testDisablingARuleAlwaysCheckedExitsWithTwo() throws {
        try assertStatuses(["scan", "--disable-rule", "unused"], v1: 1, v2: 2, message: "always checked")
    }

    func testUnreadableYAMLExitsWithTwo() throws {
        try write(".periphery.yml", "strict: [\nexit_codes: v2\n")

        try assertStatuses(["scan"], v1: 1, v2: 2)
    }

    func testBazelKeyExitsWithTwo() throws {
        try write(".periphery.yml", "bazel: true\n")

        try assertStatuses(["scan"], v1: 1, v2: 2, message: "Bazel support was removed")
    }

    func testRefusedPathExitsWithTwo() throws {
        try assertStatuses(["scan", "--write-results", "missing/results.txt"], v1: 1, v2: 2, message: "does not exist")
    }

    func testFormat2FileWithProblemsExitsWithTwoBeforeBuilding() throws {
        try write("Package.swift", "this manifest does not compile\n")
        try write(".periphery.yml", "version: 2\nproject:\n  schemse: [App]\nreport:\n  format: xml\n  strict: maybe\n")

        try assertStatuses(["scan"], v1: 1, v2: 2, message: ".periphery.yml:3:3: unknown key 'project.schemse'")
        let errors = try run(["scan"]).stderr
        XCTAssertTrue(errors.contains(".periphery.yml:5:11: 'report.format'"), errors)
        XCTAssertTrue(errors.contains(".periphery.yml:6:11: 'report.strict': expected a boolean, got 'maybe'"), errors)
        XCTAssertFalse(errors.contains("Package.swift"), errors)
    }

    func testFormat2ExitCodesKeyAppliesToItsOwnFileProblems() throws {
        try write(".periphery.yml", "version: 2\nreport:\n  exit_codes: v2\n  strict: maybe\n")

        XCTAssertEqual(try run(["scan"]).status, 2)
        XCTAssertEqual(try run(["scan", "--exit-codes", "v1"]).status, 1)
    }

    func testExitCodesKeyBehavesLikeTheOptionWhichOverridesIt() throws {
        try write(".periphery.yml", "exit_codes: v2\nskip_stdout_results: true\n")

        XCTAssertEqual(try run(["scan"]).status, 2)
        XCTAssertEqual(try run(["scan", "--exit-codes", "v1"]).status, 1)
    }

    #if os(macOS)
        func testMissingSchemeExitsWithThree() throws {
            let project = ProjectRootPath.appending("Tests/XcodeTests/UIKitProject/UIKitProject.xcodeproj").string

            try assertStatuses(["scan", "--project", project, "--schemes", "NoSuchScheme"], v1: 1, v2: 3, message: "Scheme 'NoSuchScheme' does not exist")
        }
    #endif

    func testResultsWithStrictExitWithOne() throws {
        try write("Package.swift", """
        // swift-tools-version:5.9
        import PackageDescription
        let package = Package(name: "Fixture", targets: [.target(name: "Fixture")])
        """)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources/Fixture"), withIntermediateDirectories: true)
        try write("Sources/Fixture/Fixture.swift", "struct UnusedFixtureType {}\n")

        try assertStatuses(["scan", "--strict"], v1: 1, v2: 1, message: "Found 1 issue.")
    }

    func testUnknownOptionExitsWith64() throws {
        try assertStatuses(["scan", "--not-an-option"], v1: 64, v2: 64)
    }

    func testInterruptExitsWith130() throws {
        let bin = directory.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let started = directory.appendingPathComponent("swift-started")
        let swift = bin.appendingPathComponent("swift")
        try write("bin/swift", "#!/bin/sh\ntouch '\(started.path)'\nexec sleep 60\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: swift.path)

        for mode in ["v1", "v2"] {
            if FileManager.default.fileExists(atPath: started.path) {
                try FileManager.default.removeItem(at: started)
            }
            let process = Process()
            process.executableURL = try locatePeripheryExecutable(near: Self.self)
            process.arguments = ["scan", "--disable-update-check", "--exit-codes", mode]
            process.currentDirectoryURL = directory
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = bin.path + ":" + (environment["PATH"] ?? "")
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()

            let deadline = Date().addingTimeInterval(60)
            while !FileManager.default.fileExists(atPath: started.path), process.isRunning, Date() < deadline {
                usleep(50000)
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: started.path), "\(mode): the fake swift never ran")
            kill(process.processIdentifier, SIGINT)
            process.waitUntilExit()

            XCTAssertEqual(process.terminationStatus, 130, mode)
        }
    }

    // MARK: - Private

    private func assertStatuses(_ arguments: [String], v1: Int32, v2: Int32, message: String? = nil, file: StaticString = #filePath, line: UInt = #line) throws {
        let defaultMode = try run(arguments)
        let explicitV1 = try run(arguments + ["--exit-codes", "v1"])
        let explicitV2 = try run(arguments + ["--exit-codes", "v2"])

        XCTAssertEqual(defaultMode.status, v1, defaultMode.stderr, file: file, line: line)
        XCTAssertEqual(explicitV1.status, v1, explicitV1.stderr, file: file, line: line)
        XCTAssertEqual(explicitV2.status, v2, explicitV2.stderr, file: file, line: line)
        if let message {
            XCTAssertTrue(explicitV2.stderr.contains(message), explicitV2.stderr, file: file, line: line)
            XCTAssertTrue(defaultMode.stderr.contains(message), defaultMode.stderr, file: file, line: line)
        }
    }

    private func write(_ name: String, _ contents: String) throws {
        try writeFile(contents, named: name, in: directory)
    }

    private func run(_ arguments: [String]) throws -> (status: Int32, stderr: String) {
        let output = directory.appendingPathComponent("output")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let result = try runCapturingOutput(
            locatePeripheryExecutable(near: Self.self),
            arguments + ["--disable-update-check"],
            currentDirectoryURL: directory,
            outputDirectory: output,
            timeout: (seconds: 600, name: "periphery \(arguments.joined(separator: " "))")
        )
        return try (result.status, XCTUnwrap(String(data: result.stderr, encoding: .utf8)))
    }
}
