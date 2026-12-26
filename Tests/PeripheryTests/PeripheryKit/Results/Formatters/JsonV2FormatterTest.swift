import Configuration
import Foundation
import Logger
@testable import PeripheryKit
import SourceGraph
import SystemPackage
@testable import TestShared
import XCTest

final class JsonV2FormatterTest: XCTestCase {
    private let logger = Logger(quiet: true, verbose: false, colorMode: .never)

    private func results(under root: FilePath) -> [ScanResult] {
        func location(_ path: String, modules: Set<String> = ["Lib"], line: Int, column: Int) -> Location {
            Location(file: SourceFile(path: root.appending(path), modules: modules), line: line, column: column)
        }

        let widgetFile = root.appending("Sources/Lib/Widget.swift")
        let widget = Declaration(name: "Widget", kind: .class, usrs: ["s:3Lib6WidgetC"], location: location("Sources/Lib/Widget.swift", line: 3, column: 14))
        let unusedImport = Declaration(
            name: "Combine",
            kind: .module,
            usrs: [SyntheticUsr.moduleImport("Combine", in: widgetFile, projectRoot: root)],
            location: location("Sources/Lib/Widget.swift", line: 1, column: 8)
        )

        let marker = Declaration(name: "Marker", kind: .protocol, usrs: ["s:3Lib6MarkerP"], location: location("Sources/Lib/Marker.swift", line: 1, column: 10))
        let references = [("B", 7), ("A", 6)].map { name, line in
            Reference(name: name, kind: .related, declarationKind: .struct, usr: "s:3Lib1\(name)V", location: location("Sources/Lib/main.swift", line: line, column: 8))
        }

        let catalog = root.appending("App/Localizable.xcstrings")
        let key = Declaration(
            name: "greeting",
            kind: .localizedString,
            usrs: [SyntheticUsr.localizedString("greeting", in: catalog, projectRoot: root)],
            location: location("App/Localizable.xcstrings", modules: ["App"], line: 1, column: 1)
        )

        let accent = Declaration(name: "accent", kind: .varStatic, usrs: ["s:accent"], location: location("App/GeneratedAssetSymbols.swift", modules: ["App"], line: 3, column: 16))
        let symbol = AssetCatalogSymbol(kind: .color, assetName: "AccentColor", assetPaths: [root.appending("App/Assets.xcassets/AccentColor.colorset")])

        return [
            ScanResult(declaration: widget, annotation: .unused),
            ScanResult(declaration: marker, annotation: .redundantProtocol(references: Set(references), inherited: [])),
            ScanResult(declaration: key, annotation: .unused),
            ScanResult(declaration: accent, annotation: .unusedAssetCatalogSymbol(symbol)),
            ScanResult(declaration: unusedImport, annotation: .unused),
        ]
    }

    private func document(_ results: [ScanResult], root: FilePath, configure: (Configuration) -> Void = { _ in }) throws -> [String: Any] {
        let configuration = Configuration()
        configuration.projectRoot = root
        configure(configuration)
        let output = try XCTUnwrap(JsonV2Formatter(configuration: configuration, logger: logger).format(results, colored: false))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
    }

    private func resultObjects(_ document: [String: Any]) throws -> [[String: Any]] {
        try XCTUnwrap(document["results"] as? [[String: Any]])
    }

    private func schema() throws -> [String: Any] {
        let data = try Data(contentsOf: ProjectRootPath.appending("schemas/output-v2.json").url)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func testOutput_validatesAgainstTheSchema() throws {
        let root = FilePath("/work/project")
        let validator = try JSONSchemaValidator(schema: schema())

        XCTAssertEqual(try validator.validate(document(results(under: root), root: root)), [])
        XCTAssertEqual(try validator.validate(document([], root: root)), [])

        // The validator must reject a result that misses its rule.
        var broken = try document(results(under: root), root: root)
        var objects = try resultObjects(broken)
        objects[0]["rule"] = nil
        broken["results"] = objects
        XCTAssertFalse(validator.validate(broken).isEmpty)
    }

    func testSchema_listsEveryRule() throws {
        let result = try XCTUnwrap((schema()["definitions"] as? [String: Any])?["result"] as? [String: Any])
        let rule = try XCTUnwrap((result["properties"] as? [String: Any])?["rule"] as? [String: Any])

        XCTAssertEqual(rule["enum"] as? [String], RuleIdentifier.allCases.map(\.rawValue))
    }

    func testTwoCheckoutsAtDifferentPaths_giveTheSameResults() throws {
        let first = FilePath("/Users/a/src/project")
        let second = FilePath("/tmp/ci/build/checkout")
        var firstDocument = try document(results(under: first), root: first)
        var secondDocument = try document(results(under: second), root: second)

        XCTAssertEqual((firstDocument["run"] as? [String: Any])?["projectRoot"] as? String, first.string)
        XCTAssertEqual((secondDocument["run"] as? [String: Any])?["projectRoot"] as? String, second.string)

        firstDocument["run"] = nil
        secondDocument["run"] = nil
        XCTAssertEqual(firstDocument as NSDictionary, secondDocument as NSDictionary)
    }

    func testPaths_areRelativeToTheProjectRootWhateverTheRelativeResultOptionsSay() throws {
        let root = FilePath("/work/project")
        let document = try document(results(under: root), root: root) {
            $0.relativeResults = false
            $0.relativeResultsBase = "/work"
        }
        let files = try resultObjects(document).compactMap { ($0["location"] as? [String: Any])?["file"] as? String }

        XCTAssertEqual(files, [
            "App/GeneratedAssetSymbols.swift",
            "App/Localizable.xcstrings",
            "Sources/Lib/Marker.swift",
            "Sources/Lib/Widget.swift",
            "Sources/Lib/Widget.swift",
        ])
        let asset = try XCTUnwrap(resultObjects(document)[0]["asset"] as? [String: Any])
        XCTAssertEqual(asset["paths"] as? [String], ["App/Assets.xcassets/AccentColor.colorset"])
    }

    func testResults_carryTheirRuleIdAndRelatedConformances() throws {
        let root = FilePath("/work/project")
        let objects = try resultObjects(document(results(under: root), root: root))

        XCTAssertEqual(objects.compactMap { $0["rule"] as? String }, ["unused-asset-color", "unused-localized-string", "redundant-protocol", "unused-import", "unused"])
        XCTAssertEqual(objects.compactMap { $0["fixable"] as? Bool }, [false, true, false, false, false])
        XCTAssertTrue(objects.allSatisfy { ($0["id"] as? String)?.hasPrefix(ResultId.prefix) == true })

        let related = try XCTUnwrap(objects[2]["related"] as? [[String: Any]])
        XCTAssertEqual(related.compactMap { $0["name"] as? String }, ["A", "B"])
        XCTAssertEqual(related.compactMap { ($0["location"] as? [String: Any])?["line"] as? Int }, [6, 7])
    }
}
