import Configuration
import Foundation
import Logger
import Shared
import SourceGraph
import SystemPackage

/// Writes SARIF 2.1.0, the input format of GitHub code scanning. Paths are always relative to the project root and
/// resolved against the `%SRCROOT%` base id, whatever `--relative-results` says.
final class SarifFormatter: OutputFormatter {
    static let requiresRelativePaths = true

    static let schemaUri = "https://json.schemastore.org/sarif-2.1.0.json"
    static let baseId = "%SRCROOT%"
    static let fingerprintKey = "peripheryResult/v1" // gitleaks:allow

    private static let informationUri = "https://github.com/agoodkind/periphery"

    /// Documentation page of every rule, followed by the section of the rule.
    static let helpBaseUri = "https://github.com/agoodkind/periphery/blob/main/docs/"

    struct Rule {
        let id: String
        let description: String
        let help: String
    }

    static let rules: [Rule] = [
        Rule(id: "unused", description: "The declaration is never referenced", help: "analysis.md#unused-declarations"),
        Rule(id: "assignOnlyProperty", description: "The property is assigned, but never read", help: "analysis.md#assign-only-properties"),
        Rule(id: "unassignedOptionalProperty", description: "The optional property is never assigned and is always nil", help: "analysis.md#unassigned-optional-properties"),
        Rule(id: "redundantProtocol", description: "The protocol is never used as an existential type", help: "analysis.md#redundant-protocols"),
        Rule(id: "redundantPublicAccessibility", description: "The declaration is public but not used outside of its module", help: "analysis.md#redundant-public-accessibility"),
        Rule(id: "redundantOpenAccessibility", description: "The declaration is open but never subclassed or overridden outside of its module", help: "analysis.md#open-and-final"),
        Rule(id: "missingFinal", description: "The class or member could be final", help: "analysis.md#open-and-final"),
        Rule(id: "redundantAccessLevel", description: "The access level is already the default in its context", help: "analysis.md#redundant-access-levels"),
        Rule(id: "emptyExtension", description: "The extension declares nothing", help: "analysis.md#empty-extensions"),
        Rule(id: "superfluousIgnoreCommand", description: "The ignore comment is on a declaration that is referenced", help: "analysis.md#superfluous-ignore-comments"),
        Rule(id: "unusedAssetCatalogColor", description: "The asset catalog color is never referenced", help: "analysis.md#asset-catalog-colors"),
        Rule(id: "unusedAssetCatalogImage", description: "The asset catalog image is never referenced", help: "analysis.md#asset-catalog-images"),
        Rule(id: "missingMetalFunction", description: "The string literal names a Metal function that no Metal file declares", help: "analysis.md#metal-functions"),
        Rule(id: "testOnly", description: "The declaration is used only by test code", help: "analysis.md#test-only-declarations"),
    ]

    let configuration: Configuration
    let logger: Logger
    lazy var currentFilePath: FilePath = .current
    private var sourceLines: [FilePath: [Data]] = [:]

    init(configuration: Configuration, logger: Logger) {
        self.logger = logger
        self.configuration = configuration
    }

    func format(_ results: [ScanResult], colored _: Bool) throws -> String? {
        let run: [String: Any] = [
            "tool": ["driver": driver()],
            "originalUriBaseIds": [Self.baseId: ["uri": rootUri()]],
            "results": results.map(sarifResult),
        ]
        let log: [String: Any] = [
            "$schema": Self.schemaUri,
            "version": "2.1.0",
            "runs": [run],
        ]

        return try serializeJSON(log)
    }

    // MARK: - Private

    private func driver() -> [String: Any] {
        [
            "name": "periphery",
            "version": PeripheryVersion,
            "informationUri": Self.informationUri,
            "rules": Self.rules.map { rule in
                [
                    "id": rule.id,
                    "shortDescription": ["text": rule.description],
                    "helpUri": Self.helpBaseUri + rule.help,
                ] as [String: Any]
            },
        ]
    }

    private func rootUri() -> String {
        URL(fileURLWithPath: relativeResultsBase.string, isDirectory: true).absoluteString
    }

    private func sarifResult(_ result: ScanResult) -> [String: Any] {
        let descriptions = describe(result, colored: false)
        let ruleId = result.annotation.name
        let declarationLocation = declarationLocation(from: result.declaration)

        var object: [String: Any] = [
            "ruleId": ruleId,
            "level": "warning",
            "message": ["text": descriptions[0].1],
            "locations": [["physicalLocation": physicalLocation(declarationLocation)]],
            "partialFingerprints": [Self.fingerprintKey: fingerprint(of: result)],
            "properties": [
                "id": result.id,
                "kind": declarationKind(from: result.declaration),
                "accessibility": result.declaration.accessibility.value.rawValue,
                "modules": declarationLocation.file.modules.sorted(),
            ] as [String: Any],
        ]

        if let ruleIndex = Self.rules.firstIndex(where: { $0.id == ruleId }) {
            object["ruleIndex"] = ruleIndex
        }

        let related = descriptions.dropFirst()

        if !related.isEmpty {
            object["relatedLocations"] = related.enumerated().map { index, entry in
                [
                    "id": index + 1,
                    "physicalLocation": physicalLocation(entry.0),
                    "message": ["text": entry.1],
                ] as [String: Any]
            }
        }

        return object
    }

    private func physicalLocation(_ location: Location) -> [String: Any] {
        let path = outputPath(location).string
        let uri = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path

        return [
            "artifactLocation": ["uri": uri, "uriBaseId": Self.baseId],
            "region": ["startLine": location.line, "startColumn": utf16Column(of: location)],
        ]
    }

    /// periphery counts columns in UTF-8 bytes, SARIF in UTF-16 code units by default. The column is converted by
    /// reading the line from the source file; when the file or the line cannot be read, the column is kept as is.
    private func utf16Column(of location: Location) -> Int {
        let path = location.file.path
        let lines: [Data]
        if let cached = sourceLines[path] {
            lines = cached
        } else {
            let data = FileManager.default.contents(atPath: path.string) ?? Data()
            lines = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { Data($0) }
            sourceLines[path] = lines
        }

        guard location.line >= 1, location.line <= lines.count, location.column >= 1 else { return location.column }

        let line = lines[location.line - 1]
        let prefix = line.prefix(location.column - 1)
        guard prefix.count == location.column - 1, let text = String(data: prefix, encoding: .utf8) else {
            return location.column
        }

        return text.utf16.count + 1
    }
}
