import Configuration
import Foundation
@testable import PeripheryKit
@testable import SourceGraph
import SystemPackage
import XCTest

final class RuleIdentifierTest: XCTestCase {
    private let file = SourceFile(path: FilePath("/Project/Sources/App/File.swift"), modules: ["App"])

    func testIdsAreFrozen() {
        XCTAssertEqual(RuleIdentifier.allCases.map(\.rawValue), [
            "unused", "unused-import", "unused-parameter", "unused-localized-string", "unused-asset-color",
            "unused-asset-image", "unused-metal-function", "missing-metal-function", "assign-only-property",
            "unassigned-optional", "redundant-protocol", "redundant-public", "redundant-open", "missing-final",
            "redundant-access-level", "empty-extension", "superfluous-ignore", "test-only",
        ])
    }

    func testEveryResultKindMapsToOneRule_andEveryRuleReportsAResultKind() {
        let expected: [(ScanResult, RuleIdentifier)] = [
            (result(.unused, kind: .class), .unused),
            (result(.unused, kind: .functionFree), .unused),
            (result(.unused, kind: .extensionClass), .unused),
            (result(.unused, kind: .genericTypeParam), .unused),
            (result(.unused, kind: .module), .unusedImport),
            (result(.unused, kind: .varParameter), .unusedParameter),
            (result(.unused, kind: .localizedString), .unusedLocalizedString),
            (result(.unused, kind: .metalFunction), .unusedMetalFunction),
            (result(.unusedAssetCatalogSymbol(AssetCatalogSymbol(kind: .color, assetName: "Accent", assetPaths: [])), kind: .varStatic), .unusedAssetColor),
            (result(.unusedAssetCatalogSymbol(AssetCatalogSymbol(kind: .image, assetName: "Logo", assetPaths: [])), kind: .varStatic), .unusedAssetImage),
            (result(.missingMetalFunction, kind: .metalFunction), .missingMetalFunction),
            (result(.assignOnlyProperty, kind: .varInstance), .assignOnlyProperty),
            (result(.unassignedOptionalProperty, kind: .varInstance), .unassignedOptional),
            (result(.redundantProtocol(references: [], inherited: []), kind: .protocol), .redundantProtocol),
            (result(.redundantPublicAccessibility(modules: ["App"]), kind: .class), .redundantPublic),
            (result(.redundantOpenAccessibility(modules: ["App"]), kind: .class), .redundantOpen),
            (result(.missingFinal, kind: .class), .missingFinal),
            (result(.redundantAccessLevel(RedundantAccessLevel(accessibility: .internal, context: nil)), kind: .functionFree), .redundantAccessLevel),
            (result(.emptyExtension, kind: .extensionStruct), .emptyExtension),
            (result(.superfluousIgnoreCommand, kind: .functionFree), .superfluousIgnore),
            (result(.superfluousIgnoreCommand, kind: .varParameter), .superfluousIgnore),
            (result(.testOnly, kind: .struct), .testOnly),
            (result(.testOnly, kind: .localizedString), .testOnly),
        ]

        for (result, rule) in expected {
            XCTAssertEqual(result.rule, rule, "\(result.annotation.name) of a \(result.declaration.kind.rawValue)")
        }
        XCTAssertEqual(Set(expected.map(\.1)), Set(RuleIdentifier.allCases), "a rule reports no result kind")
    }

    func testEveryAnnotationNameHasARule() {
        let sampled = Set(ResultKind.annotationNames)
        let mapped: Set = [
            "unused", "assignOnlyProperty", "unassignedOptionalProperty", "redundantProtocol", "redundantPublicAccessibility",
            "redundantOpenAccessibility", "missingFinal", "redundantAccessLevel", "emptyExtension", "superfluousIgnoreCommand",
            "unusedAssetCatalogColor", "unusedAssetCatalogImage", "missingMetalFunction", "testOnly",
        ]

        XCTAssertEqual(sampled, mapped, "a new annotation needs a sample in testEveryResultKindMapsToOneRule_andEveryRuleReportsAResultKind")
    }

    func testDefaultsAreTheDefaultsOfTheV1Configuration() {
        let configuration = Configuration()

        for rule in RuleIdentifier.allCases {
            XCTAssertEqual(configuration.isEnabled(rule), rule.isEnabledByDefault, rule.rawValue)
        }
        XCTAssertFalse(configuration.hasNonDefaultValues)
    }

    func testV1Keys() {
        let keys = Dictionary(uniqueKeysWithValues: RuleIdentifier.allCases.map { ($0, $0.v1Key) })

        XCTAssertEqual(keys, [
            .unused: nil,
            .unusedImport: "disable_unused_import_analysis",
            .unusedParameter: nil,
            .unusedLocalizedString: "disable_unused_localized_string_analysis",
            .unusedAssetColor: "detect_unused_asset_catalog_colors",
            .unusedAssetImage: "detect_unused_asset_catalog_images",
            .unusedMetalFunction: "detect_unused_metal_functions",
            .missingMetalFunction: "detect_unused_metal_functions",
            .assignOnlyProperty: "retain_assign_only_properties",
            .unassignedOptional: "enable_unassigned_optional_analysis",
            .redundantProtocol: nil,
            .redundantPublic: "disable_redundant_public_analysis",
            .redundantOpen: "enable_open_final_analysis",
            .missingFinal: "enable_open_final_analysis",
            .redundantAccessLevel: "enable_redundant_access_level_analysis",
            .emptyExtension: "enable_empty_extension_analysis",
            .superfluousIgnore: "superfluous_ignore_comments",
            .testOnly: "report_test_only",
        ])
        XCTAssertEqual(RuleIdentifier.redundantOpen.rulesSharingV1Key, [.missingFinal])
        XCTAssertEqual(RuleIdentifier.missingMetalFunction.rulesSharingV1Key, [.unusedMetalFunction])
        XCTAssertEqual(RuleIdentifier.unusedImport.rulesSharingV1Key, [])
        XCTAssertEqual(RuleIdentifier.unused.rulesSharingV1Key, [])
    }

    func testAKeyThatTurnsARuleOffDisablesIt() throws {
        let configuration = Configuration()
        configuration.disableUnusedImportAnalysis = true
        configuration.retainAssignOnlyProperties = true
        configuration.enableOpenFinalAnalysis = true

        XCTAssertFalse(configuration.isEnabled(.unusedImport))
        XCTAssertFalse(configuration.isEnabled(.assignOnlyProperty))
        XCTAssertTrue(configuration.isEnabled(.redundantOpen))
        XCTAssertTrue(configuration.isEnabled(.missingFinal))
    }

    // MARK: - Private

    private func result(_ annotation: ScanResult.Annotation, kind: Declaration.Kind) -> ScanResult {
        let declaration = Declaration(name: "name", kind: kind, usrs: ["usr"], location: Location(file: file, line: 1, column: 1))
        return ScanResult(declaration: declaration, annotation: annotation)
    }
}
