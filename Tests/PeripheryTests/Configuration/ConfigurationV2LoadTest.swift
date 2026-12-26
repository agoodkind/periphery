@testable import Configuration
import Extensions
import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest

final class ConfigurationV2LoadTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-v2-load")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testThreeFaultsAreThreeErrorsWithTheirLineAndColumn() throws {
        let file = try write("""
        version: 2
        project:
          path: App.xcodeproj
          schemse: [App]
        report:
          format: xml
          strict: maybe
        """)

        let problems = try loadError(file)

        XCTAssertEqual(problems, [
            "\(file):4:3: unknown key 'project.schemse' (did you mean 'project.schemes'?)",
            "\(file):6:11: 'report.format': expected one of \(OutputFormat.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")), got 'xml'",
            "\(file):7:11: 'report.strict': expected a boolean, got 'maybe'",
        ])
        XCTAssertEqual(PeripheryError.invalidConfigurationFile(problems: problems).failureClass, .configuration)
    }

    func testEveryKindOfProblemIsReportedInTheOrderOfTheFile() throws {
        let file = try write("""
        version: 2
        strict: true
        rules:
          unused-imports: off
          unused: off
        retain:
          objc: sometimes
          properties_of: [Codable, Sendable]
        exclude:
          report:
            - path: Sources/**
              kinds: [unused]
              kind: unused
        build: fast
        baseline:
          format: 4
        """)

        let problems = try loadError(file)

        XCTAssertEqual(problems, [
            "\(file):2:1: unknown key 'strict' (did you mean 'report.strict'?)",
            "\(file):4:3: unknown key 'rules.unused-imports' (did you mean 'rules.unused-import'?)",
            "\(file):5:11: 'rules.unused' cannot be turned off, the rule is always checked",
            "\(file):7:9: 'retain.objc': expected 'off', 'annotated', 'accessible' or a list of them, got 'sometimes'",
            "\(file):8:28: 'retain.properties_of[1]': expected one of 'Codable', 'Encodable', 'Equatable', 'Hashable', got 'Sendable'",
            "\(file):13:7: unknown key 'kind' in 'exclude.report[0]', expected 'path' and 'kinds'",
            "\(file):14:8: 'build': expected a mapping, got 'fast'",
            "\(file):16:11: 'baseline.format': expected one of 2, 3, got 4",
        ])
    }

    func testValidValuesOfAFileWithProblemsAreApplied() throws {
        let file = try write("version: 2\nreport:\n  exit_codes: v2\n  strict: maybe\n")
        let configuration = Configuration()

        XCTAssertThrowsError(try configuration.load(from: file) { XCTFail("unexpected warning: \($0)") })
        XCTAssertEqual(configuration.exitCodes, .v2)
    }

    func testValidFileLoadsLikeItsFormat1Equivalent() throws {
        let v2 = try load(write("""
        version: 2
        project:
          path: App.xcodeproj
          schemes: [App, AppTests]
          include_local_packages: [../Shared]
        build:
          skip: true
          index_store_paths: [.build/index]
        exclude:
          tests: true
          report:
            - Sources/Generated/**
            - path: Sources/Legacy/**
              kinds: [unused]
        rules:
          unused-import: off
          redundant-open: on
          missing-final: on
        retain:
          public: true
          objc: [annotated]
          properties_of: [Codable]
          platform_conditional: false
        report:
          format: json
          strict: true
          exit_codes: v2
          update_check: false
        baseline:
          path: baseline.json
          format: 3
        """, named: "v2.yml"))
        let v1 = try load(write("""
        project: App.xcodeproj
        schemes: [App, AppTests]
        include_local_packages: [../Shared]
        skip_build: true
        index_store_path: [.build/index]
        exclude_tests: true
        report_exclude:
          - Sources/Generated/**
          - path: Sources/Legacy/**
            kinds: [unused]
        disable_unused_import_analysis: true
        enable_open_final_analysis: true
        retain_public: true
        retain_objc_annotated: true
        retain_codable_properties: true
        disable_platform_conditional_retention: true
        format: json
        strict: true
        exit_codes: v2
        disable_update_check: true
        baseline: baseline.json
        baseline_format: 3
        """, named: "v1.yml"))

        XCTAssertEqual(describedValues(of: v2), describedValues(of: v1))
        XCTAssertTrue(v2.strict)
        XCTAssertEqual(v2.includeLocalPackages, ["../Shared"])
        XCTAssertEqual(v2.baselineFormat, .v3)
    }

    func testFileWithoutVersionOrWithVersion1IsFormat1() throws {
        var warnings: [String] = []
        let configuration = Configuration()
        try configuration.load(from: write("version: 1\nstrict: true\nretain_pubic: true\n")) { warnings.append($0) }

        XCTAssertTrue(configuration.strict)
        XCTAssertEqual(warnings.count, 1)
        XCTAssertTrue(warnings.first?.hasSuffix("invalid key 'retain_pubic' (did you mean 'retain_public'?)") == true, "\(warnings)")
    }

    func testUnsupportedVersionIsAnError() throws {
        for (version, described) in [("3", "the integer 3"), ("\"2\"", "the string \"2\""), ("true", "the boolean true")] {
            let file = try write("version: \(version)\nstrict: true\n")

            XCTAssertThrowsError(try Configuration().load(from: file) { _ in }) { error in
                guard case let PeripheryError.usageError(message) = error else { return XCTFail("\(error)") }

                XCTAssertEqual(message, "\(file): 'version' must be 1 or 2, got \(described)")
            }
        }
    }

    func testPreviewIsATopLevelKeyBesideVersion() throws {
        for value in ["4.0", "'4.0'"] {
            let configuration = try load(write("version: 2\npreview: \(value)\n"))

            XCTAssertEqual(configuration.preview, .v4, value)
            XCTAssertTrue(configuration.$preview.isGiven, value)
        }

        let file = try write("version: 2\nreport:\n  preview: '4.0'\n")
        XCTAssertEqual(try loadError(file), ["\(file):3:3: unknown key 'report.preview'"])
    }

    func testEmptySectionsAreValid() throws {
        let configuration = try load(write("version: 2\nproject:\nrules: {}\n"))

        XCTAssertEqual(describedValues(of: configuration), describedValues(of: Configuration()))
    }

    func testEmptyFileHasNoFormat() throws {
        for yaml in ["", "  \n\n", "# only a comment\n"] {
            let configuration = try load(write(yaml))
            XCTAssertNil(configuration.loadedFormat1File, "'\(yaml)'")
        }
        XCTAssertNotNil(try load(write("verbose: true\n")).loadedFormat1File)
    }

    // MARK: - Private

    private func write(_ yaml: String, named name: String = ".periphery.yml") throws -> FilePath {
        let url = directory.appendingPathComponent(name)
        try yaml.write(to: url, atomically: true, encoding: .utf8)
        return FilePath(url.path)
    }

    private func load(_ file: FilePath) throws -> Configuration {
        let configuration = Configuration()
        // From the directory of the file, whose relative values then stay as written, as in the format 1.
        try FilePath(directory.path).chdir {
            try configuration.load(from: file) { XCTFail("unexpected warning: \($0)") }
        }
        return configuration
    }

    private func loadError(_ file: FilePath, line: UInt = #line) throws -> [String] {
        do {
            try Configuration().load(from: file) { XCTFail("unexpected warning: \($0)", line: line) }
        } catch let PeripheryError.invalidConfigurationFile(problems) {
            return problems
        }

        XCTFail("the file loads", line: line)
        return []
    }

    private func describedValues(of configuration: Configuration) -> [String: String] {
        Dictionary(uniqueKeysWithValues: configuration.settings.map { ($0.key, String(describing: $0.wrappedValue)) })
    }
}
