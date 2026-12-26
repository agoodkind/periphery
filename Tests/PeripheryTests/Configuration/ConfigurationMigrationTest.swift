@testable import Configuration
import Extensions
import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest

final class ConfigurationMigrationTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-migration")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testEveryV1KeyGivesTheSameConfigurationOnceMigrated() throws {
        let defaults = Configuration()

        for (key, destination) in ConfigurationKeyMapping.entries {
            if case .notPorted = destination {
                continue
            }

            let setting = try XCTUnwrap(defaults.settings.first { $0.key == key }, key)
            let yaml = try "\(key): \(sampleValue(of: setting))\n"
            try write(yaml)

            let migrated = try migrate()
            try write(migrated, to: "migrated.yml")

            XCTAssertTrue(migrated.contains("\nversion: 2\n"), key)
            XCTAssertTrue(ConfigurationV2.Section(rawValue: key) != nil || ConfigurationKeyMapping.topLevelKeys.contains(key) || !migrated.contains("\n\(key):"), "\(key) is a top-level key:\n\(migrated)")
            XCTAssertEqual(try settings(of: "migrated.yml"), try settings(of: ".periphery.yml"), "\(key):\n\(migrated)")
            XCTAssertNotEqual(try settings(of: ".periphery.yml"), settings(defaults), "\(key) keeps its default value")
        }
    }

    func testKeyWithoutAFormat2EquivalentIsRefused() throws {
        try write("external_encodable_protocols: [MyEncodable]\n")

        XCTAssertThrowsError(try migrate()) { error in
            XCTAssertTrue("\(error)".contains("external_encodable_protocols"), "\(error)")
        }
    }

    func testFileThatWarnsIsRefused() throws {
        try write("strict: 1\n")

        XCTAssertThrowsError(try migrate()) { error in
            XCTAssertTrue("\(error)".contains("Fix the configuration before migrating it"), "\(error)")
        }
    }

    func testMigratingTwiceGivesTheSameBytesAndTheOutputIsAlreadyVersion2() throws {
        try write("strict: true\nschemes: [App, Tests]\nretain_objc_accessible: true\nretain_objc_annotated: true\nreport_exclude:\n  - path: Generated/**\n    kinds: [unused]\n")

        let first = try migrate()
        let second = try migrate()
        try write(first)
        let ofOutput = try FilePath(directory.path).chdirReturning { try Configuration.migratedToV2(file: ".periphery.yml") }

        XCTAssertEqual(first, second)
        XCTAssertEqual(ofOutput, .alreadyVersion2)
    }

    func testCommentsMoveWithTheirKeys() throws {
        try write("""
        # yaml-language-server: $schema=https://example.com/periphery.schema.json
        # Settings of the app

        # The project to scan
        project: App.xcodeproj # the app
        schemes:
          - App
          # the tests too
          - Tests
        version: 1
        # Ignore the unused imports
        disable_unused_import_analysis: true
        # Turned on for the CI
        strict: true
        # end of file
        """)

        let migrated = try migrate()

        XCTAssertEqual(migrated, """
        # yaml-language-server: $schema=\(Configuration.v2SchemaURL)
        # Settings of the app

        version: 2

        project:
          # The project to scan
          path: App.xcodeproj # the app
          # the tests too
          schemes:
          - App
          - Tests

        rules:
          # Ignore the unused imports
          unused-import: off

        report:
          # Turned on for the CI
          strict: true

        # end of file

        """)
    }

    func testDefaultIndexGlobsAreNotWrittenAndAreKeptUnderACommandLineList() throws {
        let defaultGlobs = Configuration().indexExclude
        try write("index_exclude: [Generated/**]\n")

        let migrated = try migrate()
        try write(migrated, to: "migrated.yml")
        let configuration = Configuration()
        try FilePath(directory.path).chdirReturning {
            try configuration.load(from: "migrated.yml") { XCTFail("unexpected warning: \($0)") }
        }
        configuration.indexExclude = ["Cli/**"]

        for glob in defaultGlobs {
            XCTAssertFalse(migrated.contains(glob), migrated)
        }
        XCTAssertTrue(migrated.contains("  index:\n  - Generated/**\n"), migrated)
        XCTAssertEqual(configuration.indexExclude, defaultGlobs + ["Cli/**"])
    }

    func testFileInASubdirectoryHasItsRelativePathsAndGlobsRewritten() throws {
        try write("project: App.xcodeproj\ninclude_local_packages: ../Shared\nretain_files: [Generated/**, \"**/*.pb.swift\"]\nbaseline: /tmp/baseline.json\n", to: "config/periphery.yml")

        let migrated = try FilePath(directory.path).chdirReturning { try Configuration.migratedToV2(file: "config/periphery.yml") }

        guard case let .migrated(yaml) = migrated else { return XCTFail("\(migrated)") }

        XCTAssertTrue(yaml.contains("  path: ../App.xcodeproj\n"), yaml)
        XCTAssertTrue(yaml.contains("  include_local_packages:\n  - ../../Shared\n"), yaml)
        XCTAssertTrue(yaml.contains("  - ../Generated/**\n  - '**/*.pb.swift'\n"), yaml)
        XCTAssertTrue(yaml.contains("  path: /tmp/baseline.json\n"), yaml)
    }

    // MARK: - Private

    /// A value of the setting that is not its default, as YAML.
    private func sampleValue(of setting: any AbstractSetting) throws -> String {
        switch setting.kind {
        case .bool, .boolOrStringList:
            return "\(!(try XCTUnwrap(setting.wrappedValue as? Bool)))"
        case .int:
            return "\(try XCTUnwrap(setting.wrappedValue as? Int) + 1)"
        case .string:
            return "sample"
        case .path:
            return "Sample/file.txt"
        case .stringList, .pathList, .reportExclude:
            return "[\"Sample/**\"]"
        case let .enumeration(values):
            let current = (setting.wrappedValue as? any RawRepresentable)?.rawValue as? String
            return try XCTUnwrap(values.first { $0 != current })
        case let .intEnumeration(values):
            let current = try XCTUnwrap((setting.wrappedValue as? any RawRepresentable)?.rawValue as? Int)
            return try "\(XCTUnwrap(values.first { $0 != current }))"
        }
    }

    private func migrate() throws -> String {
        let result = try FilePath(directory.path).chdirReturning { try Configuration.migratedToV2(file: ".periphery.yml") }
        guard case let .migrated(yaml) = result else {
            XCTFail("the file is already at version 2")
            return ""
        }

        return yaml
    }

    private func settings(of name: String) throws -> [String: String] {
        let configuration = Configuration()
        try FilePath(directory.path).chdirReturning {
            try configuration.load(from: FilePath(name)) { XCTFail("unexpected warning: \($0)") }
        }
        return settings(configuration)
    }

    private func settings(_ configuration: Configuration) -> [String: String] {
        Dictionary(uniqueKeysWithValues: configuration.settings.map { ($0.key, "\($0.wrappedValue)") })
    }

    private func write(_ yaml: String, to name: String = ".periphery.yml") throws {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try yaml.write(to: url, atomically: true, encoding: .utf8)
    }
}

private extension FilePath {
    /// Runs `body` in this directory, then goes back to the previous one, also when `body` throws.
    func chdirReturning<Result>(_ body: () throws -> Result) throws -> Result {
        let previous = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(string))
        defer { FileManager.default.changeCurrentDirectoryPath(previous) }
        return try body()
    }
}
