import Configuration
import Foundation
@testable import Frontend
import XCTest

final class ListRulesCommandTest: XCTestCase {
    func testTextListsEveryRuleWithItsDefaultKeyAndDescription() throws {
        let lines = ListRulesCommand.text().split(separator: "\n").map(String.init)
        let columns: (String) -> [String] = { line in
            line.components(separatedBy: "  ").filter { !$0.isEmpty }.map { $0.trimmingCharacters(in: .whitespaces) }
        }

        XCTAssertEqual(lines.count, RuleIdentifier.allCases.count + 1)
        XCTAssertEqual(columns(lines[0]), ["RULE", "DEFAULT", "KEY", "DESCRIPTION"])
        XCTAssertEqual(lines.dropFirst().map { columns($0)[0] }, RuleIdentifier.allCases.map(\.rawValue))
        XCTAssertEqual(columns(lines[1]), ["unused", "on", "-", "Declarations that are never referenced"])
        let missingFinal = try XCTUnwrap(lines.first { $0.hasPrefix("missing-final ") })
        XCTAssertEqual(columns(missingFinal), ["missing-final", "off", "enable_open_final_analysis", "Classes and members that could be final"])
        let unusedImport = try XCTUnwrap(lines.first { $0.hasPrefix("unused-import ") })
        XCTAssertEqual(columns(unusedImport).prefix(3), ["unused-import", "on", "disable_unused_import_analysis"])
    }

    func testJsonDescribesEveryRule() throws {
        let data = try Data(ListRulesCommand.json().utf8)
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])

        XCTAssertEqual(rules.compactMap { $0["id"] as? String }, RuleIdentifier.allCases.map(\.rawValue))
        for (object, rule) in zip(rules, RuleIdentifier.allCases) {
            XCTAssertEqual(Set(object.keys), ["id", "enabled_by_default", "key", "key_turns_rule_off", "description"])
            XCTAssertEqual(object["enabled_by_default"] as? Bool, rule.isEnabledByDefault)
            XCTAssertEqual(object["description"] as? String, rule.summary)
            if let key = rule.v1Key {
                XCTAssertEqual(object["key"] as? String, key)
                XCTAssertEqual(object["key_turns_rule_off"] as? Bool, rule.v1KeyTurnsRuleOff)
            } else {
                XCTAssertTrue(object["key"] is NSNull, rule.rawValue)
                XCTAssertTrue(object["key_turns_rule_off"] is NSNull, rule.rawValue)
            }
        }
        let unusedImport = try XCTUnwrap(rules.first { $0["id"] as? String == "unused-import" })
        XCTAssertEqual(unusedImport["key_turns_rule_off"] as? Bool, true)
    }

    func testFormatOptionParses() throws {
        XCTAssertEqual(try ListRulesCommand.parse([]).format, .text)
        XCTAssertEqual(try ListRulesCommand.parse(["--format", "json"]).format, .json)
        XCTAssertThrowsError(try ListRulesCommand.parse(["--format", "yaml"]))
    }
}
