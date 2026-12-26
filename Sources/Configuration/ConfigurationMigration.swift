import Extensions
import Foundation
import Shared
import SystemPackage
import Yams

/// The result of `Configuration.migratedToV2(file:)`.
public enum ConfigurationMigrationResult: Equatable {
    /// The file rewritten in the format 2.
    case migrated(String)
    /// The file already declares `version: 2`.
    case alreadyVersion2
}

public extension Configuration {
    /// The format 2 equivalent of a format 1 file, which loads into the same settings, read from the current directory
    /// as the scan reads it. Each key the file gives is written at its place in `ConfigurationKeyMapping`, in the order
    /// of the sections then of the mapping. `exclude.index` holds only the globs the file gives, the format 2 adding
    /// the default globs as the format 1 does. When the file is not in the current directory, its relative paths and
    /// globs are rewritten from the file's directory, which the format 2 resolves them from. Comments are kept: those
    /// above a key and at the end of its line move with it, those inside a value move above it, the header stays at
    /// the top, and the schema comment points to the format 2 schema. The result is loaded again and must give the
    /// same settings as the file. A file that warns, or that gives a key the format 2 does not take, is an error.
    static func migratedToV2(file path: FilePath) throws -> ConfigurationMigrationResult {
        let document = try readDocument(at: path)
        if let document, try version(of: document.mapping, path: path) == 2 {
            return .alreadyVersion2
        }

        var warnings: [String] = []
        let v1 = Configuration()
        try v1.load(from: path) { warnings.append($0) }
        guard warnings.isEmpty else {
            throw PeripheryError.usageError("Fix the configuration before migrating it:\n" + warnings.joined(separator: "\n"))
        }

        let root = FilePath.current.lexicallyNormalized()
        let directory = V2FileName(path).directory
        let relocation = ConfigurationMigration.Relocation(from: root, to: directory)
        let entries = try ConfigurationMigration.entries(of: v1, relocation: relocation) { key, reason in
            throw PeripheryError.usageError("'\(key)' has no format 2 equivalent (\(reason)), remove it before migrating")
        }
        let yaml = try String(contentsOf: path.url, encoding: .utf8)
        let aliases = v1.$retainPublic.isGiven ? [:] : ["retain_public": v1.$retainPublicModules.key]
        let comments = ConfigurationMigration.comments(in: yaml, aliases: aliases)
        let migrated = try ConfigurationMigration.render(entries, comments: comments)

        let v2 = Configuration()
        do {
            guard let node = try Yams.compose(yaml: migrated) else {
                throw PeripheryError.usageError("The migrated configuration of \(path.string) is empty, please report it")
            }

            try v2.loadV2(root: node, path: path)
        } catch let PeripheryError.invalidConfigurationFile(problems) {
            throw PeripheryError.usageError("The migrated configuration of \(path.string) does not load, please report it:\n" + problems.joined(separator: "\n"))
        }

        let differences = ConfigurationMigration.differences(v1: v1, v2: v2, relocation: relocation)
        guard differences.isEmpty else {
            throw PeripheryError.usageError("The migrated configuration of \(path.string) does not give the same settings, please report it:\n" + differences.joined(separator: "\n"))
        }

        return .migrated(migrated)
    }
}

enum ConfigurationMigration {
    /// The v1 keys whose value holds globs, relative to the current directory.
    static let globKeys: Set = ["index_exclude", "report_exclude", "report_include", "retain_files", "localized_string_catalog_exclude"]

    /// The v1 keys whose value holds paths, relative to the current directory.
    static let pathKeys: Set = [
        "project", "json_package_manifest_path", "include_local_packages", "generic_project_config", "bazel_index_store", "index_store_path", "derived_data_path",
        "relative_results_base", "write_results", "baseline", "write_baseline",
    ]

    /// A key of the format 2 with its value, and the v1 keys whose comments it takes. A key of a section has a `path`;
    /// a key of the top level, beside `version`, has none.
    struct Entry {
        let path: ConfigurationKeyMapping.Path?
        let key: String
        var value: Node
        var v1Keys: [String]

        init(path: ConfigurationKeyMapping.Path, value: Node, v1Keys: [String]) {
            self.path = path
            key = path.key
            self.value = value
            self.v1Keys = v1Keys
        }

        init(topLevelKey: String, value: Node, v1Keys: [String]) {
            path = nil
            key = topLevelKey
            self.value = value
            self.v1Keys = v1Keys
        }
    }

    /// The comments of a format 1 file: the header, those of each v1 key, and the footer.
    struct Comments {
        var header: [String] = []
        var leading: [String: [String]] = [:]
        var inline: [String: String] = [:]
        var footer: [String] = []
    }

    /// How the relative paths and globs of a file read from `root` are rewritten for its `directory`.
    struct Relocation {
        let root: FilePath
        private let prefix: [String]

        init(from root: FilePath, to directory: FilePath) {
            self.root = root
            let rootComponents = Array(root.components)
            let directoryComponents = Array(directory.components)
            let common = zip(rootComponents, directoryComponents).prefix { $0 == $1 }.count
            prefix = Array(repeating: "..", count: directoryComponents.count - common) + rootComponents[common...].map(\.string)
        }

        var isNeeded: Bool {
            !prefix.isEmpty
        }

        /// A relative glob rewritten from the directory; a glob that starts with `/` or `*` is kept, as the format 2 keeps it.
        func glob(_ glob: String) -> String {
            guard isNeeded, !glob.hasPrefix("/"), !glob.hasPrefix("*") else { return glob }

            return (prefix + [glob]).joined(separator: "/")
        }

        func path(_ path: String) -> String {
            guard isNeeded, !FilePath(path).isAbsolute else { return path }

            return (prefix + [path]).joined(separator: "/")
        }
    }

    /// The keys of the format 2 that the included settings set, by default those given in the file, in the order they
    /// are written. A setting without a value is left out, the format 2 having no null. `notPorted` receives the key
    /// and the reason of an included setting with a non-default value that the format 2 does not take.
    static func entries(
        of configuration: Configuration,
        relocation: Relocation,
        including isIncluded: (any AbstractSetting) -> Bool = \.isGiven,
        notPorted: (_ key: String, _ reason: String) throws -> Void
    ) throws -> [Entry] {
        let settings = Dictionary(uniqueKeysWithValues: configuration.settings.map { ($0.key, $0) })
        var entries: [Entry] = []
        var memberEntries: [ConfigurationKeyMapping.Path: Int] = [:]

        for (key, destination) in ConfigurationKeyMapping.entries {
            guard let setting = settings[key], isIncluded(setting), !isNil(setting.wrappedValue) else { continue }

            switch destination {
            case let .value(path, inverted):
                var value = try node(of: setting, relocation: relocation)
                if inverted, let bool = setting.wrappedValue as? Bool {
                    value = try (!bool).represented()
                }
                entries.append(Entry(path: path, value: value, v1Keys: [key]))
            case let .listMember(path, _):
                if let index = memberEntries[path] {
                    entries[index].v1Keys.append(key)
                } else {
                    memberEntries[path] = entries.count
                    entries.append(Entry(path: path, value: Node(""), v1Keys: [key]))
                }
            case let .rules(rules):
                guard let isTrue = setting.wrappedValue as? Bool else {
                    preconditionFailure("'\(key)' turns rules on or off but is not a boolean")
                }

                for rule in rules {
                    let state = isTrue != rule.v1KeyTurnsRuleOff ? "on" : "off"
                    entries.append(Entry(path: .init(.rules, rule.rawValue), value: Node(state), v1Keys: [key]))
                }
            case let .topLevel(name):
                try entries.append(Entry(topLevelKey: name, value: node(of: setting, relocation: relocation), v1Keys: [key]))
            case let .notPorted(reason):
                guard setting.hasNonDefaultValue else { continue }

                try notPorted(key, reason)
            }
        }

        for (path, index) in memberEntries {
            entries[index].value = membersNode(of: path, settings: settings)
        }

        return sortedBySection(entries)
    }

    /// The entries of the top level first, then in the order of the sections, keeping their order within a section.
    static func sortedBySection(_ entries: [Entry]) -> [Entry] {
        let sectionOrder = Dictionary(uniqueKeysWithValues: ConfigurationV2.Section.allCases.enumerated().map { ($1, $0) })
        let order = { (entry: Entry) in entry.path.map { sectionOrder[$0.section] ?? 0 } ?? -1 }
        return entries.enumerated()
            .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }
            .map(\.element)
    }

    /// The file of the format 2: the schema comment and the header, `version: 2`, then each section with its keys.
    static func render(_ entries: [Entry], comments: Comments) throws -> String {
        var lines = ["# yaml-language-server: $schema=\(Configuration.v2SchemaURL)"] + comments.header
        if !comments.header.isEmpty {
            lines.append("")
        }
        lines += comments.leading["version", default: []]
        lines.append("version: 2" + (comments.inline["version"].map { " " + $0 } ?? ""))
        var placed: Set = ["version"]
        var section: ConfigurationV2.Section?

        for entry in entries {
            let indentation = entry.path == nil ? "" : "  "
            if let path = entry.path, path.section != section {
                section = path.section
                lines += ["", "\(path.section.rawValue):"]
            }

            let keys = entry.v1Keys.filter { placed.insert($0).inserted }
            var inline = keys.compactMap { comments.inline[$0] }
            let leading = keys.flatMap { comments.leading[$0, default: []] } + (inline.count > 1 ? inline : [])
            if inline.count > 1 {
                inline = []
            }

            lines += leading.map { $0.isEmpty ? "" : indentation + $0 }
            var value = try Yams.serialize(node: .mapping(.init([(Node(entry.key), entry.value)])))
                .split(separator: "\n", omittingEmptySubsequences: false).map { indentation + $0 }
            while value.last == indentation {
                value.removeLast()
            }
            if let comment = inline.first {
                value[0] += " " + comment
            }
            lines += value
        }

        let orphans = comments.leading.keys.sorted().filter { !placed.contains($0) }.flatMap { comments.leading[$0] ?? [] } +
            comments.inline.keys.sorted().filter { !placed.contains($0) }.compactMap { comments.inline[$0] }
        let footer = orphans + (orphans.isEmpty || comments.footer.isEmpty ? [] : [""]) + comments.footer
        if !footer.isEmpty {
            lines += [""] + footer
        }

        return lines.joined(separator: "\n") + "\n"
    }

    /// The settings that the format 1 file and its migration set differently; when the file is not in the current
    /// directory, the relative paths and globs of the format 1 are compared from the current directory, as the format
    /// 2 resolves them from the file's directory.
    static func differences(v1: Configuration, v2: Configuration, relocation: Relocation) -> [String] {
        if relocation.isNeeded {
            anchor(v1, to: relocation.root)
        }

        let lhs = Dictionary(uniqueKeysWithValues: v1.settings.map { ($0.key, "\($0.wrappedValue)") })
        let rhs = Dictionary(uniqueKeysWithValues: v2.settings.map { ($0.key, "\($0.wrappedValue)") })
        return lhs.keys.sorted().filter { lhs[$0] != rhs[$0] }.map { "\($0): \(lhs[$0] ?? "") became \(rhs[$0] ?? "")" }
    }

    /// The comments of a format 1 file, attached to the v1 key they document; `aliases` attaches those of a key to
    /// another key. The schema comment of the format 1 is dropped.
    static func comments(in yaml: String, aliases: [String: String] = [:]) -> Comments {
        var comments = Comments()
        var pending: [String] = []
        var current: String?
        var inBlockScalar = false

        func attach(_ lines: [String], to key: String?) {
            guard let key, !lines.isEmpty else { return }

            comments.leading[key, default: []] += lines
        }

        for line in yaml.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                if inBlockScalar, line.first?.isWhitespace == true || trimmed.isEmpty {
                    continue
                }
                if !trimmed.hasPrefix("# yaml-language-server:") {
                    pending.append(trimmed)
                }
                continue
            }

            let isTopLevel = !(line.first?.isWhitespace ?? true)
            if inBlockScalar, !isTopLevel {
                continue
            }
            inBlockScalar = false

            let (content, inline) = splitInlineComment(line)
            if isTopLevel, let key = topLevelKey(content).map({ aliases[$0] ?? $0 }) {
                if current == nil {
                    // The comments before the first key are the header, but for those after its last blank line.
                    let split = pending.lastIndex(of: "").map { $0 + 1 } ?? pending.count
                    comments.header = trimmingBlankLines(Array(pending[..<split]))
                    pending = Array(pending[split...])
                }
                attach(trimmingBlankLines(pending), to: key)
                if let inline {
                    comments.inline[key] = inline
                }
                current = key
            } else {
                // A comment inside the value of the current key moves above it.
                attach(pending.filter { !$0.isEmpty } + (inline.map { [$0] } ?? []), to: current)
            }
            pending = []

            inBlockScalar = content.trimmingCharacters(in: .whitespaces).range(of: #":\s*[|>][-+0-9]*$"#, options: .regularExpression) != nil
        }

        if current == nil {
            comments.header = trimmingBlankLines(pending)
        } else {
            comments.footer = trimmingBlankLines(pending)
        }

        return comments
    }

    // MARK: - Private

    /// Whether a setting value is an optional without a value.
    private static func isNil(_ value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional && mirror.children.isEmpty
    }

    /// The value of a setting as the format 2 writes it.
    private static func node(of setting: any AbstractSetting, relocation: Relocation) throws -> Node {
        let key = setting.key
        let rewrite: (String) -> String = if globKeys.contains(key) {
            { relocation.glob($0) }
        } else if pathKeys.contains(key) {
            { relocation.path($0) }
        } else {
            { $0 }
        }

        switch setting.wrappedValue {
        case let value as Bool:
            return try value.represented()
        case let value as Int:
            return try value.represented()
        case let value as String:
            return try rewrite(value).represented()
        case let value as FilePath:
            return try rewrite(value.string).represented()
        case let values as [String]:
            let defaults = key == "index_exclude" ? Configuration().indexExclude : []
            return try .sequence(.init(values.filter { !defaults.contains($0) }.map { try rewrite($0).represented() }))
        case let values as [FilePath]:
            return try .sequence(.init(values.map { try rewrite($0.string).represented() }))
        case let values as [ReportExcludeEntry]:
            return try .sequence(.init(values.map { entry in
                switch entry {
                case let .pattern(glob):
                    try rewrite(glob).represented()
                case let .scoped(path, kinds):
                    try .mapping(.init([(Node("path"), rewrite(path).represented()), (Node("kinds"), kinds.represented())]))
                case let .malformed(description):
                    throw PeripheryError.usageError("'\(key)' has an invalid entry (\(description)), fix it before migrating")
                }
            }))
        case let value as any RawRepresentable:
            if let raw = value.rawValue as? String {
                return try raw.represented()
            }
            if let raw = value.rawValue as? Int {
                return try raw.represented()
            }
        default:
            break
        }

        preconditionFailure("'\(key)' has a value of a type the migration does not write: \(type(of: setting.wrappedValue))")
    }

    /// The list of the members of `path` whose v1 boolean is true, `off` for `retain.objc` when there is none.
    private static func membersNode(of path: ConfigurationKeyMapping.Path, settings: [String: any AbstractSetting]) -> Node {
        let members = ConfigurationKeyMapping.entries.compactMap { key, destination -> String? in
            guard case let .listMember(memberPath, member) = destination, memberPath == path,
                  settings[key]?.wrappedValue as? Bool == true
            else { return nil }

            return member
        }

        if members.isEmpty, path == .init(.retain, "objc") {
            return Node("off")
        }

        return .sequence(.init(members.map { Node($0) }, .implicit, .flow))
    }

    /// Rewrites the relative paths and globs of a format 1 configuration as absolute from `root`, as the format 2
    /// resolves those of a file outside the current directory.
    private static func anchor(_ configuration: Configuration, to root: FilePath) {
        let glob = { (glob: String) in ConfigurationV2.resolve(glob: glob, from: root) }
        let path = { (path: FilePath) in FilePath(ConfigurationV2.resolve(path: path.string, from: root)) }

        configuration.indexExclude = configuration.indexExclude.map(glob)
        configuration.reportInclude = configuration.reportInclude.map(glob)
        configuration.retainFiles = configuration.retainFiles.map(glob)
        configuration.localizedStringCatalogExclude = configuration.localizedStringCatalogExclude.map(glob)
        configuration.reportExclude = configuration.reportExclude.map { entry in
            switch entry {
            case let .pattern(pattern): .pattern(glob(pattern))
            case let .scoped(scopedPath, kinds): .scoped(path: glob(scopedPath), kinds: kinds)
            case .malformed: entry
            }
        }
        configuration.project = configuration.project.map(path)
        configuration.jsonPackageManifestPath = configuration.jsonPackageManifestPath.map(path)
        configuration.includeLocalPackages = configuration.includeLocalPackages.map(path)
        configuration.genericProjectConfig = configuration.genericProjectConfig.map(path)
        configuration.bazelIndexStore = configuration.bazelIndexStore.map(path)
        configuration.indexStorePath = configuration.indexStorePath.map(path)
        configuration.derivedDataPath = configuration.derivedDataPath.map(path)
        configuration.relativeResultsBase = configuration.relativeResultsBase.map(path)
        configuration.writeResults = configuration.writeResults.map(path)
        configuration.baseline = configuration.baseline.map(path)
        configuration.writeBaseline = configuration.writeBaseline.map(path)
    }

    /// The key of a line that starts a top-level key, `key: value` or `key:`.
    private static func topLevelKey(_ line: String) -> String? {
        guard !line.hasPrefix("-"), !line.hasPrefix("{"), !line.hasPrefix("["), !line.hasPrefix("---"),
              let colon = line.firstIndex(of: ":")
        else { return nil }

        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        return key.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    /// The line without its trailing comment, and the comment: a `#` after a blank, outside quotes.
    private static func splitInlineComment(_ line: String) -> (content: String, comment: String?) {
        var quote: Character?
        var previous: Character = " "

        for index in line.indices {
            let character = line[index]
            if let open = quote {
                if character == open, !(open == "\"" && previous == "\\") {
                    quote = nil
                }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#", previous.isWhitespace {
                return (String(line[..<index]), String(line[index...]))
            }
            previous = character
        }

        return (line, nil)
    }

    private static func trimmingBlankLines(_ lines: [String]) -> [String] {
        Array(lines.drop { $0.isEmpty }.reversed().drop { $0.isEmpty }.reversed())
    }
}
