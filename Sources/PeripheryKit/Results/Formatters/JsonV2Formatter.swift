import Configuration
import Foundation
import Logger
import Shared
import SourceGraph
import SystemPackage

/// `json-v2`: a versioned document that `schemas/output-v2.json` describes. Every result carries its stable id and its
/// rule, and every path is relative to the project root, which `run.projectRoot` gives, so that two checkouts of one
/// project at different places give the same results. `json` stays as it is.
final class JsonV2Formatter: OutputFormatter {
    /// The version of the document, raised when a change can break a reader.
    static let version = 2
    static let requiresRelativePaths = true
    static let pathsRelativeToProjectRoot = true

    let configuration: Configuration
    let logger: Logger
    lazy var currentFilePath: FilePath = configuration.projectRoot.isEmpty ? .current : configuration.projectRoot
    var toolVersion = PeripheryVersion

    init(configuration: Configuration, logger: Logger) {
        self.logger = logger
        self.configuration = configuration
    }

    func format(_ results: [ScanResult], colored _: Bool) throws -> String? {
        let entries = results.map(entry).sorted {
            ($0.file, $0.line, $0.column, $0.rule, $0.id) < ($1.file, $1.line, $1.column, $1.rule, $1.id)
        }
        let document: [String: Any] = [
            "version": Self.version,
            "run": [
                "tool": ["name": "periphery", "version": toolVersion],
                "projectRoot": currentFilePath.lexicallyNormalized().string,
            ] as [String: Any],
            "results": entries.map(\.object),
        ]

        return try serializeJSON(document)
    }

    // MARK: - Private

    /// A result with the keys it is sorted by: location, then rule and id, so that the order depends neither on the
    /// order of the scan nor on where the project lives.
    private struct Entry {
        let file: String
        let line: Int
        let column: Int
        let rule: String
        let id: String
        let object: [String: Any]
    }

    private func entry(_ result: ScanResult) -> Entry {
        let declaration = result.declaration
        let location = declarationLocation(from: declaration)
        let descriptions = describe(result, colored: false)
        let file = outputPath(location).string

        var object: [String: Any] = [
            "id": result.id,
            "rule": result.rule.rawValue,
            "message": descriptions[0].1,
            "kind": declarationKind(from: declaration),
            "name": declaration.name,
            "accessibility": declaration.accessibility.value.rawValue,
            "modifiers": declaration.modifiers.sorted(),
            "attributes": declaration.attributes.sorted().map(\.description),
            "modules": location.file.modules.sorted(),
            "usrs": declaration.usrs.sorted(),
            "location": locationObject(file: file, location),
            "related": related(of: result, messages: descriptions.dropFirst().map(\.1)),
            "fixable": result.unusedLocalizedStringKey != nil,
        ]

        if case let .unusedAssetCatalogSymbol(symbol) = result.annotation {
            object["asset"] = [
                "name": symbol.assetName.map { $0 as Any } ?? NSNull(),
                "paths": symbol.assetPaths.map { outputPath($0).string },
            ] as [String: Any]
        }

        return Entry(file: file, line: location.line, column: location.column, rule: result.rule.rawValue, id: result.id, object: object)
    }

    /// The conformances of a redundant protocol, in the order of `describe`, which lists their messages after the
    /// message of the result.
    private func related(of result: ScanResult, messages: [String]) -> [[String: Any]] {
        guard case let .redundantProtocol(references, _) = result.annotation else { return [] }

        return zip(sortedReferences(references), messages).map { reference, message in
            [
                "kind": reference.declarationKind.rawValue,
                "name": reference.name,
                "usr": reference.usr,
                "message": message,
                "location": locationObject(file: outputPath(reference.location).string, reference.location),
            ]
        }
    }

    private func locationObject(file: String, _ location: Location) -> [String: Any] {
        ["file": file, "line": location.line, "column": location.column]
    }
}
