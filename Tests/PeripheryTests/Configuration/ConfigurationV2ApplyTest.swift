@testable import Configuration
import Extensions
import Foundation
import Shared
import SystemPackage
import TestShared
import XCTest
import Yams

final class ConfigurationV2ApplyTest: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = try makeTemporaryDirectory("periphery-config-v2-apply")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
        try super.tearDownWithError()
    }

    /// Every v1 key given a value that is not its default, written at its v2 path, decoded and applied, or loaded from a
    /// `version: 2` file, ends with the same value as the v1 key loaded directly.
    func testEveryV1KeyRoundTripsThroughTheFormat2() throws {
        var roundTripped: [String] = []

        for v1Setting in Configuration().settings {
            guard let destination = ConfigurationKeyMapping.destination(ofV1Key: v1Setting.key) else {
                XCTFail("'\(v1Setting.key)' has no destination")
                continue
            }

            if case .notPorted = destination {
                continue
            }

            let v1Value = try nonDefaultValue(of: v1Setting)
            let expected = Configuration()
            let expectedSetting = try XCTUnwrap(expected.settings.first { $0.key == v1Setting.key })
            XCTAssertNil(expectedSetting.assign(v1Value), v1Setting.key)
            XCTAssertTrue(expectedSetting.hasNonDefaultValue, "'\(v1Setting.key)' keeps its default")

            let yaml = try Yams.dump(object: v2Document(of: v1Value, at: destination))
            let model = try ConfigurationV2(yaml: yaml)
            let configuration = Configuration()

            XCTAssertEqual(configuration.apply(model), [], "\(v1Setting.key):\n\(yaml)")
            XCTAssertEqual(describedValues(of: configuration), describedValues(of: expected), "\(v1Setting.key):\n\(yaml)")

            let file = directory.appendingPathComponent("\(v1Setting.key).yml")
            try ("version: 2\n" + yaml).write(to: file, atomically: true, encoding: .utf8)
            let loaded = Configuration()
            // From the directory of the file, whose relative paths then stay as written.
            try FilePath(directory.path).chdir {
                try loaded.load(from: FilePath(file.path)) { XCTFail("\(v1Setting.key): unexpected warning \($0)") }
            }
            XCTAssertEqual(describedValues(of: loaded), describedValues(of: expected), "\(v1Setting.key), loaded:\n\(yaml)")
            roundTripped.append(v1Setting.key)
        }

        XCTAssertEqual(roundTripped.count, Configuration().settings.count - 1, "only external_encodable_protocols is not ported")
    }

    func testInvertedBooleansAreNegated() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "report:\n  update_check: false\nretain:\n  platform_conditional: false")), [])
        XCTAssertTrue(configuration.disableUpdateCheck)
        XCTAssertTrue(configuration.disablePlatformConditionalRetention)

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "report:\n  update_check: true\nretain:\n  platform_conditional: true")), [])
        XCTAssertFalse(configuration.disableUpdateCheck)
        XCTAssertFalse(configuration.disablePlatformConditionalRetention)
    }

    func testObjcListSetsEachModeItNames() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "retain:\n  objc: [annotated, accessible]")), [])
        XCTAssertTrue(configuration.retainObjcAnnotated)
        XCTAssertTrue(configuration.retainObjcAccessible)

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "retain:\n  objc: accessible")), [])
        XCTAssertFalse(configuration.retainObjcAnnotated)
        XCTAssertTrue(configuration.retainObjcAccessible)

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "retain:\n  objc: \"off\"")), [])
        XCTAssertFalse(configuration.retainObjcAnnotated)
        XCTAssertFalse(configuration.retainObjcAccessible)
    }

    func testPropertiesOfListSetsEachProtocolItNames() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "retain:\n  properties_of: [Codable, Hashable]")), [])
        XCTAssertTrue(configuration.retainCodableProperties)
        XCTAssertFalse(configuration.retainEncodableProperties)
        XCTAssertFalse(configuration.retainEquatableProperties)
        XCTAssertTrue(configuration.retainHashableProperties)

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "retain:\n  properties_of: []")), [])
        XCTAssertFalse(configuration.retainCodableProperties)
        XCTAssertFalse(configuration.retainHashableProperties)
    }

    func testRulesSharingAV1KeyTurnItOnTogetherOrAlone() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "rules:\n  redundant-open: on\n  missing-final: on")), [])
        XCTAssertTrue(configuration.enableOpenFinalAnalysis)

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "rules:\n  missing-final: off")), [])
        XCTAssertFalse(configuration.enableOpenFinalAnalysis)
    }

    func testRulesSharingAV1KeyWithDifferentStatesAreAProblem() throws {
        let configuration = Configuration()
        let problems = try configuration.apply(ConfigurationV2(yaml: "rules:\n  redundant-open: on\n  missing-final: off"))

        XCTAssertEqual(problems, ["'rules.redundant-open' and 'rules.missing-final' must have the same value, they are not configurable separately yet"])
        XCTAssertFalse(configuration.enableOpenFinalAnalysis)
    }

    func testRuleTurnedOffByItsV1KeyIsNegated() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "rules:\n  unused-import: off")), [])
        XCTAssertTrue(configuration.disableUnusedImportAnalysis)
    }

    func testAlwaysCheckedRuleCannotBeTurnedOff() throws {
        let configuration = Configuration()

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "rules:\n  unused: on")), [])
        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "rules:\n  unused: off")), ["'rules.unused' cannot be turned off, the rule is always checked"])
    }

    func testValueLeftOutKeepsTheCurrentOne() throws {
        let configuration = Configuration()
        configuration.schemes = ["App"]

        XCTAssertEqual(try configuration.apply(ConfigurationV2(yaml: "project:\n  path: App.xcodeproj")), [])
        XCTAssertEqual(configuration.schemes, ["App"])
        XCTAssertEqual(configuration.project?.string, "App.xcodeproj")
    }

    func testOtherVersionIsAProblem() throws {
        XCTAssertEqual(try Configuration().apply(ConfigurationV2(yaml: "version: 2")), [])
        XCTAssertEqual(try Configuration().apply(ConfigurationV2(yaml: "version: 3")), ["'version' is 3, expected 2"])
    }

    // MARK: - Private

    /// A value of the setting that is not its default, as a v1 file writes it.
    private func nonDefaultValue(of setting: any AbstractSetting) throws -> Any {
        switch setting.kind {
        case .bool:
            guard case let .bool(value) = setting.defaultJSONValue else { throw Failure("'\(setting.key)' has no boolean default") }

            return !value
        case .boolOrStringList:
            return true
        case .int:
            guard case let .int(value) = setting.defaultJSONValue else { throw Failure("'\(setting.key)' has no integer default") }

            return value + 7
        case .stringList, .pathList:
            return ["RoundTrip/first", "RoundTrip/second"]
        case .string, .path:
            return "RoundTrip/value"
        case let .enumeration(values):
            let value: String? = if case let .string(value) = setting.defaultJSONValue {
                value
            } else {
                nil
            }
            guard let other = values.first(where: { $0 != value }) else {
                throw Failure("'\(setting.key)' has no other value")
            }

            return other
        case let .intEnumeration(values):
            guard case let .int(value) = setting.defaultJSONValue, let other = values.first(where: { $0 != value }) else {
                throw Failure("'\(setting.key)' has no other value")
            }

            return other
        case .reportExclude:
            return ["Sources/Legacy/**", "Sources/Generated/**:unused", ["path": "Sources/Old/**", "kinds": ["unused", "assignOnlyProperty"]]]
        }
    }

    /// The format 2 document that gives `value` to the v1 key that maps to `destination`.
    private func v2Document(of value: Any, at destination: ConfigurationKeyMapping.Destination) throws -> [String: Any] {
        switch destination {
        case let .value(path, inverted):
            if inverted {
                guard let bool = value as? Bool else { throw Failure("\(path) is inverted, got \(value)") }

                return [path.section.rawValue: [path.key: !bool]]
            }
            return [path.section.rawValue: [path.key: value]]
        case let .listMember(path, member):
            guard value as? Bool == true else { throw Failure("\(path) needs true, got \(value)") }

            return [path.section.rawValue: [path.key: [member]]]
        case let .rules(rules):
            guard let bool = value as? Bool else { throw Failure("rules need a boolean, got \(value)") }

            return ["rules": Dictionary(uniqueKeysWithValues: rules.map { ($0.rawValue, bool != $0.v1KeyTurnsRuleOff ? "on" : "off") })]
        case let .topLevel(key):
            return [key: value]
        case .notPorted:
            throw Failure("not ported")
        }
    }

    private func describedValues(of configuration: Configuration) -> [String: String] {
        Dictionary(uniqueKeysWithValues: configuration.settings.map { ($0.key, String(describing: $0.wrappedValue)) })
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String

        init(_ description: String) {
            self.description = description
        }
    }
}
