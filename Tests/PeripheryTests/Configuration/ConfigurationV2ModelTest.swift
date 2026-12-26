@testable import Configuration
import Shared
import XCTest
import Yams

final class ConfigurationV2ModelTest: XCTestCase {
    func testDecodesEverySection() throws {
        let model = try ConfigurationV2(yaml: """
        version: 2
        project:
          path: App.xcodeproj
          schemes: [App]
          package_manifest: manifest.json
        build:
          arguments: [-quiet]
          skip: true
          index_store_paths: [.build/index]
          derived_data_paths: [DerivedData]
          index_built_from: HEAD
          strict_index_coverage: true
          cache_max_size_gb: 5
        exclude:
          index: ["**/Generated/**"]
          report:
            - Sources/Legacy/**
            - path: Sources/Old/**
              kinds: [unused]
          tests: true
        rules:
          unused-import: off
          missing-final: on
        retain:
          public: true
          objc: [annotated, accessible]
          properties_of: [Codable, Hashable]
          platform_conditional: false
        analysis:
          redundant_public_members: true
        report:
          format: json-v2
          exit_codes: v2
          color: never
          update_check: false
        baseline:
          path: baseline.json
          format: 3
        variants:
          every: true
          platforms: [iOS, macOS]
          configurations: [Debug]
        """)

        XCTAssertEqual(model.version, 2)
        XCTAssertEqual(model.project?.path, "App.xcodeproj")
        XCTAssertEqual(model.project?.packageManifest, "manifest.json")
        XCTAssertEqual(model.build?.indexStorePaths, [".build/index"])
        XCTAssertEqual(model.build?.derivedDataPaths, ["DerivedData"])
        XCTAssertEqual(model.build?.indexBuiltFrom, "HEAD")
        XCTAssertEqual(model.build?.cacheMaxSizeGB, 5)
        XCTAssertEqual(model.exclude?.report, [.glob("Sources/Legacy/**"), .scoped(path: "Sources/Old/**", kinds: ["unused"])])
        XCTAssertEqual(model.rules, [.unusedImport: .off, .missingFinal: .on])
        XCTAssertEqual(model.retain?.objc?.modes, [.annotated, .accessible])
        XCTAssertEqual(model.retain?.propertiesOf, [.codable, .hashable])
        XCTAssertEqual(model.retain?.platformConditional, false)
        XCTAssertEqual(model.analysis?.redundantPublicMembers, true)
        XCTAssertEqual(model.report?.format, .jsonV2)
        XCTAssertEqual(model.report?.exitCodes, .v2)
        XCTAssertEqual(model.report?.color, .never)
        XCTAssertEqual(model.report?.updateCheck, false)
        XCTAssertEqual(model.baseline?.format, .v3)
        XCTAssertEqual(model.variants, VariantsSectionV2(every: true, platforms: ["iOS", "macOS"], configurations: ["Debug"]))
    }

    func testEmptyDocumentLeavesEverySectionOut() throws {
        let model = try ConfigurationV2(yaml: "{}")

        XCTAssertNil(model.version)
        XCTAssertNil(model.project)
        XCTAssertNil(model.build)
        XCTAssertNil(model.exclude)
        XCTAssertNil(model.rules)
        XCTAssertNil(model.retain)
        XCTAssertNil(model.analysis)
        XCTAssertNil(model.report)
        XCTAssertNil(model.baseline)
        XCTAssertNil(model.variants)
    }

    func testRuleStateReadsOnOffAndBooleans() throws {
        let model = try ConfigurationV2(yaml: """
        rules:
          unused-import: "on"
          unused-parameter: "off"
          empty-extension: true
          test-only: no
        """)

        XCTAssertEqual(model.rules, [.unusedImport: .on, .unusedParameter: .off, .emptyExtension: .on, .testOnly: .off])
        XCTAssertThrowsError(try ConfigurationV2(yaml: "rules:\n  unused: maybe"))
    }

    func testUnknownRuleIsAnError() {
        XCTAssertThrowsError(try ConfigurationV2(yaml: "rules:\n  unused_import: off"))
    }

    func testObjcRetentionReadsOffAModeOrAList() throws {
        XCTAssertEqual(try ConfigurationV2(yaml: "retain:\n  objc: \"off\"").retain?.objc?.modes, [])
        XCTAssertEqual(try ConfigurationV2(yaml: "retain:\n  objc: accessible").retain?.objc?.modes, [.accessible])
        XCTAssertEqual(try ConfigurationV2(yaml: "retain:\n  objc: [annotated]").retain?.objc?.modes, [.annotated])
        XCTAssertThrowsError(try ConfigurationV2(yaml: "retain:\n  objc: everything"))
    }

    func testWrongTypeIsAnError() {
        XCTAssertThrowsError(try ConfigurationV2(yaml: "build:\n  skip: [true]"))
        XCTAssertThrowsError(try ConfigurationV2(yaml: "report:\n  format: html"))
        XCTAssertThrowsError(try ConfigurationV2(yaml: "baseline:\n  format: 1"))
    }

    func testEncodingThenDecodingKeepsTheModel() throws {
        let model = try ConfigurationV2(yaml: """
        exclude:
          report: [Sources/Legacy/**, {path: Sources/Old/**, kinds: [unused]}]
        rules:
          redundant-open: on
        retain:
          objc: "off"
          properties_of: [Equatable]
        report:
          format: sarif
        """)

        XCTAssertEqual(try ConfigurationV2(yaml: YAMLEncoder().encode(model)), model)
    }
}
