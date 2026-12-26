@testable import Configuration
import Foundation
import SystemPackage
import TestShared
import XCTest

final class ConfigurationPrintTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-print")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    func testDefaultPrintsOnlyTheGivenSettingsAndAllPrintsEverySetting() throws {
        try write("version: 2\nreport:\n  strict: true\n")

        let given = try printed(all: false)
        let all = try printed(all: true)

        XCTAssertEqual(given, "# yaml-language-server: $schema=\(Configuration.v2SchemaURL)\nversion: 2\n\nreport:\n  strict: true\n")
        XCTAssertTrue(all.contains("\nreport:\n"), all)
        XCTAssertTrue(all.contains("  strict: true\n"), all)
        XCTAssertTrue(all.contains("\nbuild:\n"), all)
        XCTAssertTrue(all.contains("  skip: false\n"), all)
        XCTAssertTrue(all.contains("  unused: on\n"), "the rules that are always checked are listed:\n\(all)")
        XCTAssertFalse(given.contains("skip:"), given)
    }

    func testJSONIsSortedParseableAndLoadsIntoTheSameConfiguration() throws {
        try write("strict: true\nschemes: [App, Tests]\nretain_objc_annotated: true\ndisable_update_check: true\nindex_exclude: [Generated/**]\nreport_exclude:\n  - path: Gen/**\n    kinds: [unused]\nretain_assign_only_properties: false\n")

        for all in [false, true] {
            let json = try printed(all: all, format: .json)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            let sorted = try XCTUnwrap(String(bytes: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]), encoding: .utf8))
            try write(json, to: "printed.json")

            XCTAssertEqual(object["version"] as? Int, 2)
            XCTAssertEqual(json.filter { !$0.isWhitespace }, sorted.filter { !$0.isWhitespace }, "keys are sorted")
            XCTAssertEqual(try settings(of: "printed.json"), try settings(of: ".periphery.yml"), json)
            XCTAssertEqual(try printed(all: all, format: .json), json, "the output is stable")
        }
    }

    func testFormat1FileIsPrintedInFormat2() throws {
        try write("strict: true\nschemes: [App]\nretain_objc_accessible: true\ndisable_update_check: true\n")

        let yaml = try printed(all: false)

        XCTAssertTrue(yaml.contains("\nversion: 2\n"), yaml)
        XCTAssertTrue(yaml.contains("\nproject:\n  schemes:\n  - App\n"), yaml)
        XCTAssertTrue(yaml.contains("\nretain:\n  objc: [accessible]\n"), yaml)
        XCTAssertTrue(yaml.contains("  strict: true\n  update_check: false\n"), yaml)
        XCTAssertFalse(yaml.contains("disable_update_check"), yaml)
    }

    func testExtendedFilesAndOverridesAreApplied() throws {
        try write("version: 2\nreport:\n  strict: true\nretain:\n  files: [Shared/**]\n", to: "shared/base.yml")
        try write("version: 2\nextends: shared/base.yml\nproject:\n  schemes: [App]\noverrides:\n  - paths: [Generated/**]\n    retain: {all: true}\n")

        let yaml = try printed(all: false)

        XCTAssertFalse(yaml.contains("extends"), yaml)
        XCTAssertFalse(yaml.contains("overrides"), yaml)
        XCTAssertTrue(yaml.contains("  strict: true\n"), yaml)
        XCTAssertTrue(yaml.contains("\nproject:\n  schemes:\n  - App\n"), yaml)
        XCTAssertTrue(yaml.contains("  files:\n  - /"), "the glob of the extended file is absolute:\n\(yaml)")
        XCTAssertTrue(yaml.contains("/\(directory.lastPathComponent)/shared/Shared/**\n  - Generated/**\n"), yaml)
    }

    func testSettingWithoutFormat2EquivalentIsReportedNotPrinted() throws {
        try write("external_encodable_protocols: [MyEncodable]\n")

        let result = try print(all: false, format: .yaml)

        XCTAssertFalse(result.output.contains("MyEncodable"), result.output)
        XCTAssertEqual(result.notShown.count, 1)
        XCTAssertTrue(result.notShown[0].contains("external_encodable_protocols"), result.notShown[0])
    }

    // MARK: - Private

    private func printed(all: Bool, format: ConfigurationPrintFormat = .yaml) throws -> String {
        let result = try print(all: all, format: format)
        XCTAssertEqual(result.notShown, [])
        return result.output
    }

    private func print(all: Bool, format: ConfigurationPrintFormat) throws -> (output: String, notShown: [String]) {
        let configuration = Configuration()
        var result: (output: String, notShown: [String]) = ("", [])
        try FilePath(directory.path).chdir {
            try configuration.load(from: nil) { XCTFail("unexpected warning: \($0)") }
            result = try configuration.printedV2(all: all, format: format)
        }
        return result
    }

    private func settings(of name: String) throws -> [String: String] {
        let configuration = Configuration()
        try FilePath(directory.path).chdir {
            try configuration.load(from: FilePath(name)) { XCTFail("unexpected warning: \($0)") }
        }
        return Dictionary(uniqueKeysWithValues: configuration.settings.map { ($0.key, "\($0.wrappedValue)") })
    }

    private func write(_ contents: String, to name: String = ".periphery.yml") throws {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try contents.write(to: url, atomically: true, encoding: .utf8)
    }
}
