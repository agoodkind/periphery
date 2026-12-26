import Foundation
import Shared
import SystemPackage
import Yams

/// The output of `Configuration.printedV2(all:format:)`.
public enum ConfigurationPrintFormat: String, CaseIterable, Sendable {
    case yaml
    case json
}

public extension Configuration {
    /// The configuration in effect, as a format 2 document: the settings given or that differ from their default, or
    /// every setting with `all`, whatever the format of the file loaded. The files a format 2 file extends are already
    /// applied and its `overrides` added to the lists they extend; a relative path or glob is relative to the project
    /// root, those of a file in another directory having been resolved absolute from it. `exclude.index` lists the
    /// globs added to the built-in ones, as the format 2 reads it. With `all`, a setting without a value is left out,
    /// and the rules that are always checked are listed `on`. The JSON is the same document, keys sorted, with the
    /// section and key names of the format 2. `notShown` lists the settings in effect that the format 2 does not take.
    ///
    /// With `preview`, the settings left out show the values the preview gives them (`PreviewDefaults`), for the kind of
    /// project the scan finds; the configuration keeps them.
    func printedV2(all: Bool, format: ConfigurationPrintFormat) throws -> (output: String, notShown: [String]) {
        PreviewDefaults.apply(to: self, projectKind: PreviewDefaults.projectKind(of: self))
        var notShown: [String] = []
        let root = FilePath.current.lexicallyNormalized()
        var entries = try ConfigurationMigration.entries(
            of: self,
            relocation: .init(from: root, to: root),
            including: { all || $0.isGiven || $0.hasNonDefaultValue },
            notPorted: { key, reason in notShown.append("'\(key)' is not shown, it has no format 2 equivalent (\(reason))") }
        )
        if all {
            entries += RuleIdentifier.allCases.filter { $0.v1Key == nil }.map { rule in
                ConfigurationMigration.Entry(path: .init(.rules, rule.rawValue), value: Node("on"), v1Keys: [])
            }
            entries = ConfigurationMigration.sortedBySection(entries)
        }

        let yaml = try ConfigurationMigration.render(entries, comments: .init())
        switch format {
        case .yaml:
            return (yaml, notShown)
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(ConfigurationV2(yaml: yaml))
            guard let json = String(bytes: data, encoding: .utf8) else {
                throw PeripheryError.usageError("The configuration printed as JSON is not valid UTF-8, please report it")
            }

            return (json + "\n", notShown)
        }
    }
}
