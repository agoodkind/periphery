@testable import Configuration
import Foundation
@testable import TestShared
import XCTest
import Yams

final class ConfigurationV2SchemaTest: XCTestCase {
    func testCommittedSchemaIsTheGeneratedOne() throws {
        let committed = try String(contentsOfFile: ProjectRootPath.appending("schemas/config-v2.json").string, encoding: .utf8)

        XCTAssertEqual(committed, Configuration().jsonSchemaV2(), "schemas/config-v2.json is out of date, regenerate it with 'periphery config schema --version 2 > schemas/config-v2.json'")
    }

    func testSchemaHasEverySectionAndEveryKeyOfTheModel() throws {
        let schema = try generatedSchema()
        let properties = try XCTUnwrap(schema["properties"] as? [String: [String: Any]])

        XCTAssertEqual(schema["$id"] as? String, "https://raw.githubusercontent.com/agoodkind/periphery/main/schemas/config-v2.json")
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        XCTAssertEqual(Set(properties.keys), Set(["version", "preview", "extends", "overrides"] + ConfigurationV2.Section.allCases.map(\.rawValue)))

        XCTAssertEqual(properties["preview"]?["enum"] as? [String], ["4.0"])

        for section in ConfigurationV2.Section.allCases {
            let keys = try XCTUnwrap(properties[section.rawValue]?["properties"] as? [String: [String: Any]], section.rawValue)
            XCTAssertEqual(Set(keys.keys), Set(section.modelKeys), section.rawValue)
            XCTAssertEqual(properties[section.rawValue]?["additionalProperties"] as? Bool, false, section.rawValue)

            for (key, property) in keys {
                XCTAssertFalse((property["description"] as? String ?? "").isEmpty, "\(section.rawValue).\(key) has no description")
                XCTAssertTrue(property["type"] != nil || property["oneOf"] != nil || property["$ref"] != nil, "\(section.rawValue).\(key) has no type")
            }
        }
    }

    func testSchemaAcceptsAValidFileAndRejectsItsFaults() throws {
        let validator = try JSONSchemaValidator(schema: generatedSchema())
        let valid = """
        version: 2
        project:
          path: App.xcodeproj
          schemes: [App]
        exclude:
          report:
            - Sources/Generated/**
            - path: Sources/Legacy/**
              kinds: [unused]
        rules:
          unused-import: "off"
        retain:
          objc: [annotated]
          properties_of: [Codable]
        report:
          format: json
          exit_codes: v2
        baseline:
          format: 3
        """

        XCTAssertEqual(try validator.validate(json(valid)), [])
        XCTAssertNoThrow(try ConfigurationV2(yaml: valid))

        for fault in ["strict: true", "project:\n  schemse: [App]", "report:\n  format: xml", "report:\n  strict: maybe", "rules:\n  unused-imports: \"off\"", "retain:\n  objc: sometimes"] {
            XCTAssertFalse(try validator.validate(json("version: 2\n\(fault)")).isEmpty, fault)
        }
        XCTAssertFalse(try validator.validate(json("project:\n  path: App.xcodeproj")).isEmpty, "'version' is required")
    }

    func testSchemaAcceptsExtendsAndOverridesAndRejectsWhatTheLoaderRefuses() throws {
        let validator = try JSONSchemaValidator(schema: generatedSchema())
        let valid = """
        version: 2
        extends: [../shared/base.yml]
        overrides:
          - modules: [Kit]
            retain:
              public: true
          - paths: [Generated/**]
            retain:
              all: true
            rules:
              missing-final: "off"
        """

        XCTAssertEqual(try validator.validate(json(valid)), [])
        XCTAssertEqual(try validator.validate(json("version: 2\nextends: base.yml")), [])

        for fault in ["extends: 3", "overrides:\n  - retain:\n      all: true", "overrides:\n  - paths: [a]\n    rules:\n      unused: \"off\"", "overrides:\n  - paths: [a]\n    rules:\n      missing-final: \"on\"", "overrides:\n  - modules: [a]\n    retain:\n      public: false", "overrides:\n  - modules: [a]\n    color: true"] {
            XCTAssertFalse(try validator.validate(json("version: 2\n\(fault)")).isEmpty, fault)
        }
    }

    // MARK: - Private

    private func generatedSchema() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Configuration().jsonSchemaV2().utf8)) as? [String: Any])
    }

    /// The document as JSON values, as an editor validates it.
    private func json(_ yaml: String) throws -> Any {
        let object = try XCTUnwrap(Yams.load(yaml: yaml))
        return try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: object))
    }
}
