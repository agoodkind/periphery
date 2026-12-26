import ArgumentParser
import Configuration
import Foundation

struct ListRulesCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list-rules",
        abstract: "List every rule: its id, whether it is checked by default, the configuration key that turns it on or off, and what it reports"
    )

    enum Format: String, CaseIterable, ExpressibleByArgument {
        case text
        case json
    }

    @Option(help: "Output format: \(Format.allCases.map(\.rawValue).joined(separator: ", ")) (default: text)")
    var format: Format = .text

    func run() throws {
        switch format {
        case .text:
            print(Self.text(), terminator: "")
        case .json:
            print(try Self.json())
        }
    }

    /// One line per rule, in columns; a rule always checked has no key.
    static func text() -> String {
        let rows = [["RULE", "DEFAULT", "KEY", "DESCRIPTION"]] + RuleIdentifier.allCases.map { rule in
            [rule.rawValue, rule.isEnabledByDefault ? "on" : "off", rule.v1Key ?? "-", rule.summary]
        }
        let widths = (0 ..< 3).map { column in rows.map { $0[column].count }.max() ?? 0 }

        return rows.map { row in
            row.enumerated().map { column, value in
                column < widths.count ? value.padding(toLength: widths[column] + 2, withPad: " ", startingAt: 0) : value
            }.joined()
        }.joined(separator: "\n") + "\n"
    }

    static func json() throws -> String {
        let rules: [[String: Any]] = RuleIdentifier.allCases.map { rule in
            let key: Any = rule.v1Key ?? NSNull()
            let keyTurnsRuleOff: Any = rule.v1Key == nil ? NSNull() : rule.v1KeyTurnsRuleOff
            return [
                "id": rule.rawValue,
                "enabled_by_default": rule.isEnabledByDefault,
                // `null` when the rule is always checked, rather than a missing key.
                "key": key,
                "key_turns_rule_off": keyTurnsRuleOff,
                "description": rule.summary,
            ]
        }
        let data = try JSONSerialization.data(withJSONObject: rules, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        guard let json = String(bytes: data, encoding: .utf8) else {
            preconditionFailure("JSONSerialization wrote invalid UTF-8")
        }

        return json
    }
}
