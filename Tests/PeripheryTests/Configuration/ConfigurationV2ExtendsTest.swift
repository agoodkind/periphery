@testable import Configuration
import Extensions
import FilenameMatcher
import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest

final class ConfigurationV2ExtendsTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-v2-extends")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testExtendingFileReplacesTheScalarsAndListsItSetsAndKeepsTheOthers() throws {
        try write("version: 2\nreport:\n  strict: true\n  format: json\nexclude:\n  targets: [A, B]\n  tests: true\n", to: "shared/base.yml")
        let file = try write("version: 2\nextends: shared/base.yml\nreport:\n  format: xcode\nexclude:\n  targets: [C]\n")

        let configuration = try load(file)

        XCTAssertTrue(configuration.strict)
        XCTAssertEqual(configuration.outputFormat, .xcode)
        XCTAssertEqual(configuration.excludeTargets, ["C"], "a list is replaced, not merged")
        XCTAssertTrue(configuration.excludeTests)
    }

    func testChainAndListApplyDepthFirstTheLaterFileWinning() throws {
        try write("version: 2\nreport:\n  format: json\n  strict: true\nexclude:\n  targets: [Root]\n", to: "root.yml")
        try write("version: 2\nextends: root.yml\nreport:\n  format: csv\n", to: "first.yml")
        try write("version: 2\nreport:\n  format: checkstyle\nexclude:\n  tests: true\n", to: "second.yml")
        let file = try write("version: 2\nextends: [first.yml, second.yml]\nexclude:\n  tests: false\n")

        let configuration = try load(file)

        XCTAssertEqual(configuration.outputFormat, .checkstyle)
        XCTAssertTrue(configuration.strict)
        XCTAssertEqual(configuration.excludeTargets, ["Root"])
        XCTAssertFalse(configuration.excludeTests)
    }

    func testFileReachedTwiceIsReadOnce() throws {
        try write("version: 2\nreport:\n  strict: true\n", to: "common.yml")
        try write("version: 2\nextends: common.yml\n", to: "a.yml")
        try write("version: 2\nextends: common.yml\nreport:\n  strict: false\n", to: "b.yml")
        let file = try write("version: 2\nextends: [b.yml, a.yml]\n")

        XCTAssertFalse(try load(file).strict, "common.yml is not applied again after b.yml")
    }

    func testCycleIsAnErrorWithTheChain() throws {
        let other = try write("version: 2\nextends: .periphery.yml\n", to: "other.yml")
        let file = try write("version: 2\nextends: [other.yml]\n")

        XCTAssertEqual(try loadError(file), [
            "\(other):2:10: 'extends' forms a cycle: \(file) -> \(other) -> \(file)",
        ])
    }

    func testFileExtendingItselfIsACycle() throws {
        let file = try write("version: 2\nextends: .periphery.yml\n")

        XCTAssertEqual(try loadError(file), ["\(file):2:10: 'extends' forms a cycle: \(file) -> \(file)"])
    }

    func testMissingExtendedFileIsAnErrorAtItsEntry() throws {
        let file = try write("version: 2\nextends:\n  - shared/base.yml\n  - missing.yml\n")
        try write("version: 2\n", to: "shared/base.yml")

        XCTAssertEqual(try loadError(file), [
            "\(file):4:5: 'extends' names 'missing.yml', which does not exist (\(path("missing.yml")))",
        ])
    }

    func testExtendedFileOfTheFormat1IsAnError() throws {
        try write("retain_public: true\n", to: "v1.yml")
        try write("", to: "empty.yml")
        let file = try write("version: 2\nextends: [v1.yml, empty.yml]\n")

        XCTAssertEqual(try loadError(file), [
            "\(file):2:11: 'extends' names 'v1.yml', a file of the format 1: an extended file must declare 'version: 2'",
            "\(file):2:19: 'extends' names 'empty.yml', a file of the format 1: an extended file must declare 'version: 2'",
        ])
    }

    func testProblemOfAnExtendedFileNamesThatFileAndItsLine() throws {
        let base = try write("version: 2\nreport:\n  strict: maybe\n", to: "shared/base.yml")
        let file = try write("version: 2\nextends: shared/base.yml\nretain:\n  pubic: true\n")

        XCTAssertEqual(try loadError(file), [
            "\(base):3:11: 'report.strict': expected a boolean, got 'maybe'",
            "\(file):4:3: unknown key 'retain.pubic' (did you mean 'retain.public'?)",
        ])
    }

    func testGlobsAndPathsAreRelativeToTheFileThatDeclaresThem() throws {
        try write("""
        version: 2
        retain:
          files: [Generated/**, "**/Mocks/**", /abs/**]
        exclude:
          report:
            - Legacy/**:unused
            - path: ../Vendor/**
              kinds: [unused]
        project:
          include_local_packages: [../../Kit, /abs/Kit]
        baseline:
          path: baseline.json
        """, to: "shared/base.yml")
        let file = try write("version: 2\nextends: shared/base.yml\nreport:\n  include: [Sources/**]\n")

        let configuration = try load(file)
        let shared = glob(path("shared"))

        XCTAssertEqual(configuration.retainFiles, ["\(shared)/Generated/**", "**/Mocks/**", "/abs/**"])
        XCTAssertEqual(configuration.reportExclude, [
            .pattern("\(shared)/Legacy/**:unused"),
            .scoped(path: "\(glob(path("")))/Vendor/**", kinds: ["unused"]),
        ])
        XCTAssertEqual(configuration.baseline, FilePath(path("shared/baseline.json")))
        XCTAssertEqual(configuration.includeLocalPackages, [FilePath(path("../Kit")), "/abs/Kit"])
        XCTAssertEqual(configuration.reportInclude, ["\(glob(path("")))/Sources/**"])
    }

    func testGlobOfADirectoryWithWildcardsMatchesItLiterally() {
        XCTAssertEqual(ConfigurationV2.resolve(glob: "Sources/*.swift", from: "/tmp/App [beta]"), "/tmp/App [[]beta]/Sources/*.swift")
        XCTAssertEqual(ConfigurationV2.resolve(glob: "./Sources/**", from: "/tmp/App"), "/tmp/App/Sources/**")
        XCTAssertEqual(ConfigurationV2.resolve(path: "../out.json", from: "/tmp/App"), "/tmp/out.json")
    }

    func testFileInTheCurrentDirectoryKeepsItsRelativeValues() throws {
        let file = try write("version: 2\nretain:\n  files: [Generated/**]\nbaseline:\n  path: baseline.json\n")
        let configuration = Configuration()

        try FilePath(directory.path).chdir {
            try configuration.load(from: FilePath(file.lastComponent?.string ?? "")) { XCTFail("unexpected warning: \($0)") }
        }

        XCTAssertEqual(configuration.retainFiles, ["Generated/**"])
        XCTAssertEqual(configuration.baseline, "baseline.json")
    }

    func testFormat1FileInAnotherDirectoryKeepsItsRelativeValues() throws {
        let file = try write("retain_files: [Generated/**]\nbaseline: baseline.json\n", to: "shared/v1.yml")

        let configuration = try load(file)

        XCTAssertEqual(configuration.retainFiles, ["Generated/**"])
        XCTAssertEqual(configuration.baseline, "baseline.json")
    }

    // MARK: - Private

    private func path(_ relative: String) -> String {
        FilePath(directory.path).pushing(FilePath(relative)).lexicallyNormalized().string
    }

    private func glob(_ path: String) -> String {
        let escaped = FilenameMatcher.escapingGlobMetacharacters(in: path)
        return escaped.hasSuffix("/") ? String(escaped.dropLast()) : escaped
    }

    @discardableResult
    private func write(_ yaml: String, to name: String = ".periphery.yml") throws -> FilePath {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try yaml.write(to: url, atomically: true, encoding: .utf8)
        return FilePath(url.path)
    }

    private func load(_ file: FilePath) throws -> Configuration {
        let configuration = Configuration()
        try configuration.load(from: file) { XCTFail("unexpected warning: \($0)") }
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
}
