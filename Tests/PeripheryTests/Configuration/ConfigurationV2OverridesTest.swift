@testable import Configuration
import Extensions
import FilenameMatcher
import Foundation
@testable import PeripheryKit
import Shared
import SystemPackage
import TestShared
import XCTest

final class ConfigurationV2OverridesTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-v2-overrides")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testOverrideByModuleRetainsItsPublicDeclarations() throws {
        let configuration = try load(write("""
        version: 2
        retain:
          public_modules: [Core]
        overrides:
          - modules: [Kit, Core]
            retain:
              public: true
        """))

        XCTAssertEqual(configuration.retainPublicModules, ["Core", "Kit"])
        XCTAssertFalse(configuration.retainPublic)
    }

    func testOverrideByPathRetainsItsFilesAndTurnsRulesOff() throws {
        let configuration = try load(write("""
        version: 2
        overrides:
          - paths: [Generated/**]
            retain:
              all: true
          - paths: [Sources/Legacy/**, "**/Mocks/**"]
            rules:
              unused-parameter: off
              missing-final: "off"
        """))
        let base = FilenameMatcher.escapingGlobMetacharacters(in: directory.path)

        XCTAssertEqual(configuration.retainFiles, ["\(base)/Generated/**"])
        XCTAssertEqual(configuration.reportExclude, [
            .scoped(path: "\(base)/Sources/Legacy/**", kinds: ["missingFinal"]),
            .scoped(path: "**/Mocks/**", kinds: ["missingFinal"]),
            .scoped(path: "\(base)/Sources/Legacy/**", kinds: ["unused.var.parameter"]),
            .scoped(path: "**/Mocks/**", kinds: ["unused.var.parameter"]),
        ])
    }

    func testOverridesOfAnExtendedFileAreKeptWhenTheExtendingFileSetsTheList() throws {
        try write("version: 2\noverrides:\n  - paths: [Generated/**]\n    retain:\n      all: true\n", named: "shared/base.yml")
        let configuration = try load(write("version: 2\nextends: shared/base.yml\nretain:\n  files: [Fixtures/**]\n"))
        let base = FilenameMatcher.escapingGlobMetacharacters(in: directory.path)

        XCTAssertEqual(configuration.retainFiles, ["\(base)/Fixtures/**", "\(base)/shared/Generated/**"])
    }

    func testSettingsThatCannotBeOverriddenAreRefused() throws {
        let file = try write("""
        version: 2
        overrides:
          - modules: [Kit]
            paths: [Sources/**]
            retain:
              public: true
            rules:
              unused-import: off
          - paths: [Sources/**]
            retain:
              public: false
              all: false
            rules:
              unused: off
              redundant-open: on
              unused-imports: off
          - modules: ["Kit*"]
            retain:
              public: true
              all: true
          - rules:
              missing-final: off
            color: true
          - modules: [Kit]
        """)
        let rules = ConfigurationV2Overrides.overridableRules.keys.map(\.rawValue).sorted().joined(separator: ", ")
        let admitted = "an override sets 'retain.public: true' for 'modules', 'retain.all: true' for 'paths', or turns off for 'paths' the rules \(rules)"

        XCTAssertEqual(try loadError(file), [
            "\(file):6:15: 'overrides[0].retain.public' applies to 'modules' only, public declarations cannot be retained by path",
            "\(file):8:22: 'overrides[0].rules.unused-import' applies to 'paths' only, a rule cannot be turned off by module",
            "\(file):11:15: 'overrides[1].retain.public' can only be true: an override adds retention, it cannot remove what the top level retains",
            "\(file):12:12: 'overrides[1].retain.all' can only be true: an override adds retention, it cannot remove what the top level retains",
            "\(file):14:15: 'overrides[1].rules.unused' cannot be set in an override: \(admitted)",
            "\(file):15:23: 'overrides[1].rules.redundant-open' can only be off: an override turns rules off for the files it matches",
            "\(file):16:23: unknown rule 'overrides[1].rules.unused-imports' ('periphery list-rules' lists the ids)",
            "\(file):17:15: 'overrides[2].modules[0]' is a glob, 'retain.public' needs module names",
            "\(file):20:12: 'overrides[2].retain.all' applies to 'paths' only, the declarations of a module cannot all be retained",
            "\(file):21:5: 'overrides[3]' must give 'modules' or 'paths'",
            "\(file):23:5: unknown key 'overrides[3].color', expected 'modules', 'paths', 'retain' or 'rules'",
            "\(file):24:5: 'overrides[4]' sets nothing: \(admitted)",
        ])
    }

    func testOverridableRulesDropResultKindsThatReportExcludeKnows() {
        for (rule, kind) in ConfigurationV2Overrides.overridableRules {
            XCTAssertTrue(ResultKind.isValid(kind), "\(rule.rawValue): \(kind)")
        }
    }

    // MARK: - Private

    @discardableResult
    private func write(_ yaml: String, named name: String = ".periphery.yml") throws -> FilePath {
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
