import Configuration
import Foundation
import Shared
import SourceGraph
import SystemPackage

/// A baseline set of declarations that are excluded from results.
///
/// Version 1 holds the ids only. Version 2 gives each id the kind, the name and the file of the result it was written
/// for, so that a reviewer can read what a baseline holds. Both hold the ids of declarations (their USRs), which hide
/// a result of any rule.
///
/// Version 3, `{"version": 3, "entries": [...]}`, holds result ids (`p2_…`, see `ResultId`), which include the rule:
/// a declaration baselined as redundant public is reported again once it becomes unused. Each entry also gives the
/// rule, kind, name and file of its result, for the reader only. A baseline keeps its version when it is written
/// again; only `periphery baseline migrate` converts a version 1 or 2 baseline to version 3.
///
/// Matching only uses the ids. Keys that this version does not know are ignored, so that a version 3 file written
/// by a later version is still read.
public enum Baseline: Equatable {
    case v1(usrs: [String])
    case v2(entries: [Entry])
    case v3(entries: [Entry])

    public struct Entry: Codable, Hashable {
        public let id: String
        /// The rule of the result, in version 3 only.
        public let rule: String?
        /// What the id was written for. Absent for an entry carried over from a version 1 baseline.
        public let kind: String?
        public let name: String?
        /// The path of the file relative to the project root.
        public let file: String?

        public init(id: String, rule: String? = nil, kind: String? = nil, name: String? = nil, file: String? = nil) {
            self.id = id
            self.rule = rule
            self.kind = kind
            self.name = name
            self.file = file
        }

        init(id: String, rule: String? = nil, result: ScanResult, projectRoot: FilePath) {
            let path = result.declaration.location.file.path

            self.init(
                id: id,
                rule: rule,
                kind: result.declaration.kind.rawValue,
                name: result.declaration.name,
                file: RealPath.relativePath(of: path, within: projectRoot)?.string ?? path.string
            )
        }
    }

    /// The version this baseline is written in again: a version 1 baseline is rewritten in version 2.
    public var format: BaselineFormat {
        switch self {
        case .v1, .v2: .v2
        case .v3: .v3
        }
    }

    /// The version of the file.
    public var version: Int {
        switch self {
        case .v1: 1
        case .v2: 2
        case .v3: 3
        }
    }

    public var entries: [Entry] {
        switch self {
        case let .v1(usrs):
            usrs.map { Entry(id: $0) }
        case let .v2(entries), let .v3(entries):
            entries
        }
    }

    /// The ids the baseline holds: USRs in versions 1 and 2, result ids in version 3.
    public var usrs: Set<String> {
        switch self {
        case let .v1(usrs):
            Set(usrs)
        case let .v2(entries), let .v3(entries):
            Set(entries.map(\.id))
        }
    }

    /// The baseline that keeps only the entries of the results that a baseline matched, in the version `format` of
    /// the baseline that is pruned.
    public static func pruned(keeping matchedResults: [ScanResult], format: BaselineFormat = .v2, projectRoot: FilePath) -> Baseline {
        make(format, entries: entries(of: matchedResults, format: format, projectRoot: projectRoot))
    }

    /// The baseline `--write-baseline` writes: the results, and the entries of the baseline that was read, which are
    /// never dropped. A result replaces the entry of the same id. The baseline that was read keeps its version (a
    /// version 1 baseline is written in version 2); without one, the baseline is written in `format`.
    public static func written(from results: [ScanResult], union existing: Baseline?, format: BaselineFormat = .default, projectRoot: FilePath) -> Baseline {
        let format = existing?.format ?? format
        // A baseline may hold an id twice (a merge, a manual edit): matching reads its ids as a set, so the last
        // entry of the id is kept.
        var entries = Dictionary((existing?.entries ?? []).map { ($0.id, $0) }) { _, new in new }
        entries.merge(Self.entries(of: results, format: format, projectRoot: projectRoot)) { _, new in new }
        return make(format, entries: entries)
    }

    /// Converts a version 1 or 2 baseline to version 3 under the results of the current analysis: each result the
    /// baseline hides gets an entry of its result id, so that the version 3 baseline hides the same results. The
    /// entries that hide no result are stale and dropped: a result id cannot be derived without its result.
    public static func migration(of baseline: Baseline, results: [ScanResult], projectRoot: FilePath) -> BaselineMigration {
        let matcher = BaselineMatcher(baseline, projectRoot: projectRoot)
        var matchedEntries: Set<String> = []
        var matchedResults: [ScanResult] = []

        for result in results where matcher.match(result) != nil {
            matchedEntries.formUnion(matcher.entries(matchedBy: result))
            matchedResults.append(result)
        }

        let entriesById = Dictionary(baseline.entries.map { ($0.id, $0) }) { _, new in new }

        return BaselineMigration(
            source: baseline,
            migrated: pruned(keeping: matchedResults, format: .v3, projectRoot: projectRoot),
            staleEntries: matcher.staleEntries(given: matchedEntries).compactMap { entriesById[$0] }
        )
    }

    private static func make(_ format: BaselineFormat, entries: [String: Entry]) -> Baseline {
        let sorted = entries.values.sorted { $0.id < $1.id }

        switch format {
        case .v2: return .v2(entries: sorted)
        case .v3: return .v3(entries: sorted)
        }
    }

    private static func entries(of results: [ScanResult], format: BaselineFormat, projectRoot: FilePath) -> [String: Entry] {
        var entries: [String: Entry] = [:]

        for result in results {
            switch format {
            case .v2:
                for usr in result.usrs where entries[usr] == nil {
                    entries[usr] = Entry(id: usr, result: result, projectRoot: projectRoot)
                }
            case .v3:
                let id = result.id
                if entries[id] == nil {
                    entries[id] = Entry(id: id, rule: result.rule.rawValue, result: result, projectRoot: projectRoot)
                }
            }
        }

        return entries
    }

    /// The file contents: pretty-printed with sorted keys, slashes left unescaped and a trailing newline, so that
    /// a diff shows what changed and the same baseline always gives the same bytes.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self) + Data("\n".utf8)
    }

    /// Writes the file atomically, so that an interrupted run never leaves a truncated baseline, through a symbolic
    /// link to the file it leads to (see `OutputFile.write`). A path from the configuration file gives the project
    /// root, which a link must not leave (see `OutputFile.writeConfigured`).
    public func write(to path: FilePath, configuredIn projectRoot: FilePath? = nil) throws {
        if let projectRoot {
            try OutputFile.writeConfigured(encoded(), to: path, projectRoot: projectRoot)
        } else {
            try OutputFile.write(encoded(), to: path)
        }
    }

    /// Reads a baseline file, reporting the key at fault when the file is not a baseline.
    public static func load(from path: FilePath) throws -> Baseline {
        let data = try Data(contentsOf: path.url)

        do {
            return try JSONDecoder().decode(Baseline.self, from: data)
        } catch let error as DecodingError {
            throw PeripheryError.usageError("Invalid baseline \(path.string): \(error.readableReason())")
        }
    }
}

extension Baseline: Codable {
    private enum CodingKeys: String, CodingKey {
        case v1, v2, version, entries
    }

    private enum V1CodingKeys: String, CodingKey {
        case usrs
    }

    private enum V2CodingKeys: String, CodingKey {
        case entries
    }

    private static let resultIdVersion = 3

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if container.contains(.version) {
            let version = try container.decode(Int.self, forKey: .version)
            guard version == Self.resultIdVersion else {
                throw DecodingError.dataCorruptedError(forKey: .version, in: container, debugDescription: "version \(version) is not supported, this version of periphery reads versions 1, 2 and 3")
            }

            self = try .v3(entries: container.decode([Entry].self, forKey: .entries))
        } else if container.contains(.v2) {
            let nested = try container.nestedContainer(keyedBy: V2CodingKeys.self, forKey: .v2)
            self = try .v2(entries: nested.decode([Entry].self, forKey: .entries))
        } else if container.contains(.v1) {
            let nested = try container.nestedContainer(keyedBy: V1CodingKeys.self, forKey: .v1)
            self = try .v1(usrs: nested.decode([String].self, forKey: .usrs))
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "expected the key 'version' (version 3), 'v2' or 'v1'"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        switch self {
        case let .v1(usrs):
            var nested = container.nestedContainer(keyedBy: V1CodingKeys.self, forKey: .v1)
            try nested.encode(usrs, forKey: .usrs)
        case let .v2(entries):
            var nested = container.nestedContainer(keyedBy: V2CodingKeys.self, forKey: .v2)
            try nested.encode(entries, forKey: .entries)
        case let .v3(entries):
            try container.encode(Self.resultIdVersion, forKey: .version)
            try container.encode(entries, forKey: .entries)
        }
    }
}

/// The conversion of a version 1 or 2 baseline to version 3, see `Baseline.migration(of:results:projectRoot:)`.
public struct BaselineMigration: Equatable {
    /// The baseline that was read.
    public let source: Baseline
    /// The version 3 baseline that hides the same results.
    public let migrated: Baseline
    /// The entries of the source that hide no result, which the migrated baseline drops.
    public let staleEntries: [Baseline.Entry]

    public init(source: Baseline, migrated: Baseline, staleEntries: [Baseline.Entry]) {
        self.source = source
        self.migrated = migrated
        self.staleEntries = staleEntries
    }
}

/// Decides which results a baseline excludes.
///
/// A version 3 baseline matches a result by its result id only, which includes the rule. Versions 1 and 2 match a
/// result of any rule by the ids of its declaration; besides the ids of the current version, they recognise the ones
/// earlier versions wrote, so that an existing baseline keeps working: the position based ids of unused imports and
/// empty extensions, and the absolute path of a String Catalog, which also matches the same catalog in another
/// checkout of the project.
struct BaselineMatcher {
    enum Match {
        case current
        case legacy
    }

    private let usrs: Set<String>
    private let matchesResultIds: Bool
    private let projectRoot: FilePath
    private let legacyCatalogSuffixes: Set<String>

    init(_ baseline: Baseline, projectRoot: FilePath) {
        usrs = baseline.usrs
        matchesResultIds = baseline.format == .v3
        self.projectRoot = projectRoot

        // The checkout that wrote an old entry is unknown, so each of its trailing paths is a candidate for the
        // path of the catalog relative to the project root.
        let absoluteCatalogPrefix = SyntheticUsr.localizedStringPrefix + "/"
        legacyCatalogSuffixes = usrs
            .filter { $0.hasPrefix(absoluteCatalogPrefix) }
            .reduce(into: []) { suffixes, entry in
                let path = entry.dropFirst(SyntheticUsr.localizedStringPrefix.count)

                for index in path.indices where path[index] == "/" {
                    suffixes.insert(String(path[index...]))
                }
            }
    }

    func match(_ result: ScanResult) -> Match? {
        if matchesResultIds {
            return usrs.contains(result.id) ? .current : nil
        }

        if !result.usrs.isDisjoint(with: usrs) {
            return .current
        }

        if !result.legacyUsrs(projectRoot: projectRoot).isDisjoint(with: usrs) {
            return .legacy
        }

        if matchesLegacyCatalogEntry(result) {
            return .legacy
        }

        return nil
    }

    /// The entries of the baseline that a matched result accounts for.
    func entries(matchedBy result: ScanResult) -> Set<String> {
        if matchesResultIds {
            return usrs.contains(result.id) ? [result.id] : []
        }

        var matched = result.usrs.union(result.legacyUsrs(projectRoot: projectRoot)).intersection(usrs)

        if !legacyCatalogSuffixes.isEmpty, result.declaration.kind == .localizedString {
            let absoluteCatalogPrefix = SyntheticUsr.localizedStringPrefix + "/"

            for usr in result.usrs where usr.hasPrefix(SyntheticUsr.localizedStringPrefix) {
                let suffix = "/" + usr.dropFirst(SyntheticUsr.localizedStringPrefix.count)

                for entry in usrs where entry.hasPrefix(absoluteCatalogPrefix) && entry.hasSuffix(suffix) {
                    matched.insert(entry)
                }
            }
        }

        return matched
    }

    /// The entries of the baseline that no result matches.
    func staleEntries(given matchedEntries: Set<String>) -> [String] {
        usrs.subtracting(matchedEntries).sorted()
    }

    // MARK: - Private

    private func matchesLegacyCatalogEntry(_ result: ScanResult) -> Bool {
        guard !legacyCatalogSuffixes.isEmpty, result.declaration.kind == .localizedString else { return false }

        return result.usrs.contains { usr in
            guard usr.hasPrefix(SyntheticUsr.localizedStringPrefix) else { return false }

            return legacyCatalogSuffixes.contains("/" + usr.dropFirst(SyntheticUsr.localizedStringPrefix.count))
        }
    }
}
