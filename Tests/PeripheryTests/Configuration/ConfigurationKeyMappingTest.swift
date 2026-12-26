@testable import Configuration
import Shared
import XCTest

final class ConfigurationKeyMappingTest: XCTestCase {
    private typealias Path = ConfigurationKeyMapping.Path

    private let v1Keys = Configuration().settings.map(\.key)

    func testEveryV1KeyHasExactlyOneDestination() {
        let mappedKeys = ConfigurationKeyMapping.entries.map(\.v1Key)

        XCTAssertEqual(mappedKeys.count, Set(mappedKeys).count, "a v1 key is mapped twice")
        XCTAssertEqual(Set(mappedKeys), Set(v1Keys))
        for key in v1Keys {
            XCTAssertNotNil(ConfigurationKeyMapping.destination(ofV1Key: key), key)
        }
    }

    func testNoTwoV1KeysWriteTheSameV2Slot() {
        var owners: [String: String] = [:]
        var wholeValuePaths: Set<Path> = []
        var memberPaths: Set<Path> = []

        for (key, destination) in ConfigurationKeyMapping.entries {
            for slot in destination.slots {
                let name = slot.member.map { "\(slot.path)[\($0)]" } ?? "\(slot.path)"
                if let owner = owners[name] {
                    XCTFail("'\(key)' and '\(owner)' both map to \(name)")
                }
                owners[name] = key

                if slot.member == nil {
                    wholeValuePaths.insert(slot.path)
                } else {
                    memberPaths.insert(slot.path)
                }
            }
        }

        XCTAssertEqual(wholeValuePaths.intersection(memberPaths), [], "a path is both a whole value and a list of members")
        XCTAssertEqual(ConfigurationKeyMapping.v2OnlyPaths.intersection(wholeValuePaths.union(memberPaths)), [])
    }

    func testEveryDestinationIsAKeyOfTheModel() {
        for (key, destination) in ConfigurationKeyMapping.entries {
            for slot in destination.slots {
                XCTAssertTrue(slot.path.section.modelKeys.contains(slot.path.key), "'\(key)' maps to \(slot.path), which the model does not read")
            }
        }
    }

    func testEveryKeyOfTheModelIsReachedByAV1KeyOrIsV2Only() {
        let reached = Set(ConfigurationKeyMapping.entries.flatMap { $0.destination.slots.map(\.path) })

        for section in ConfigurationV2.Section.allCases {
            for key in section.modelKeys {
                let path = Path(section, key)
                XCTAssertTrue(reached.contains(path) || ConfigurationKeyMapping.v2OnlyPaths.contains(path), "\(path) is reached by no v1 key")
            }
        }
    }

    func testV2OnlyPathsAreTheRulesThatAreAlwaysChecked() {
        XCTAssertEqual(ConfigurationKeyMapping.v2OnlyPaths, [Path(.rules, "unused"), Path(.rules, "unused-parameter"), Path(.rules, "redundant-protocol")])
    }

    func testListMembersAreValuesOfTheModel() throws {
        var membersByPath: [Path: [String]] = [:]
        for (_, destination) in ConfigurationKeyMapping.entries {
            for slot in destination.slots {
                if let member = slot.member {
                    membersByPath[slot.path, default: []].append(member)
                }
            }
        }

        XCTAssertEqual(Set(membersByPath.keys), [Path(.retain, "objc"), Path(.retain, "properties_of")])
        let yaml = "retain:\n" + membersByPath.map { path, members in
            "  \(path.key): [\(members.joined(separator: ", "))]"
        }.sorted().joined(separator: "\n")
        let retain = try XCTUnwrap(ConfigurationV2(yaml: yaml).retain)

        XCTAssertEqual(retain.objc?.modes, Set(ObjcRetentionV2.Mode.allCases))
        XCTAssertEqual(Set(retain.propertiesOf ?? []), Set(PropertyRetentionProtocolV2.allCases))
    }

    func testRuleKeysMapToEveryRuleTheyTurnOnOrOff() {
        for rule in RuleIdentifier.allCases {
            guard let key = rule.v1Key else { continue }
            guard case let .rules(rules) = ConfigurationKeyMapping.destination(ofV1Key: key) else {
                XCTFail("'\(key)' does not map to rules")
                continue
            }

            XCTAssertEqual(Set(rules), Set([rule] + rule.rulesSharingV1Key), key)
        }

        XCTAssertEqual(ConfigurationKeyMapping.destination(ofV1Key: "enable_open_final_analysis"), .rules([.redundantOpen, .missingFinal]))
        XCTAssertEqual(ConfigurationKeyMapping.destination(ofV1Key: "detect_unused_metal_functions"), .rules([.unusedMetalFunction, .missingMetalFunction]))
    }

    func testVariantKeysMapToTheVariantsSection() {
        let variantKeys = ConfigurationKeyMapping.entries.filter { $0.destination.slots.contains { $0.path.section == .variants } }

        XCTAssertEqual(variantKeys.map(\.v1Key), ["every_variant", "variant_platforms", "variant_configurations", "variant_conditions", "variant_triples"])
        XCTAssertEqual(variantKeys.map(\.destination), [
            .value(Path(.variants, "every")),
            .value(Path(.variants, "platforms")),
            .value(Path(.variants, "configurations")),
            .value(Path(.variants, "conditions")),
            .value(Path(.variants, "triples")),
        ])
    }

    func testPreviewIsTheOnlyTopLevelKey() {
        XCTAssertEqual(ConfigurationKeyMapping.topLevelKeys, ["preview"])
        XCTAssertEqual(ConfigurationKeyMapping.destination(ofV1Key: "preview"), .topLevel("preview"))
    }

    func testOnlyTheKeysRemovedIn4_0AreNotPorted() {
        let notPorted = ConfigurationKeyMapping.entries.filter {
            if case .notPorted = $0.destination {
                return true
            }
            return false
        }.map(\.v1Key)

        XCTAssertEqual(notPorted, ["external_encodable_protocols"])
    }

    func testInvertedKeysAreTheBooleansThatTurnSomethingOff() {
        let inverted = ConfigurationKeyMapping.entries.compactMap { key, destination -> String? in
            if case .value(_, inverted: true) = destination {
                return key
            }
            return nil
        }

        XCTAssertEqual(Set(inverted), ["disable_update_check", "disable_platform_conditional_retention"])
    }
}
