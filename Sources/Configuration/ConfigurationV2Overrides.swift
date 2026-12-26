/// What the `overrides` of format 2 files add to the settings. An override is admitted only where the analysis
/// already scopes a setting to modules or files, and anything else is an error rather than ignored:
/// - `retain.public: true` for `modules` (module names) adds them to `retain_public_modules`;
/// - `retain.all: true` for `paths` adds the globs to `retain_files`;
/// - a rule of `overridableRules` turned `off` for `paths` adds the globs, limited to the results of the rule, to
///   `report_exclude`.
///
/// The entries of every file read are gathered, the extended files first, and added once all files are applied, so
/// that a file which sets one of these lists does not drop the entries of the files it extends.
struct ConfigurationV2Overrides {
    /// The rules an override can turn off, with the result kind (`report_exclude`) of their results: dropping them
    /// for some files does not change what the analysis retains.
    static let overridableRules: [RuleIdentifier: String] = [
        .unusedImport: "unused.module",
        .unusedParameter: "unused.var.parameter",
        .unassignedOptional: "unassignedOptionalProperty",
        .redundantPublic: "redundantPublicAccessibility",
        .redundantOpen: "redundantOpenAccessibility",
        .missingFinal: "missingFinal",
        .redundantAccessLevel: "redundantAccessLevel",
        .emptyExtension: "emptyExtension",
        .superfluousIgnore: "superfluousIgnoreCommand",
    ]

    private(set) var publicModules: [String] = []
    private(set) var retainedFiles: [String] = []
    private(set) var reportExclusions: [ReportExcludeEntry] = []

    /// Adds the entries of a file, returns their problems, each with the dotted path of the value it concerns.
    mutating func add(_ entries: [OverrideV2]) -> [(path: String?, message: String)] {
        entries.enumerated().flatMap { index, entry in add(entry, at: index) }
    }

    func apply(to configuration: Configuration) {
        configuration.retainPublicModules += publicModules.filter { !configuration.retainPublicModules.contains($0) }
        configuration.retainFiles += retainedFiles.filter { !configuration.retainFiles.contains($0) }
        configuration.reportExclude += reportExclusions.filter { !configuration.reportExclude.contains($0) }
    }

    // MARK: - Private

    private static var admittedSettings: String {
        let rules = overridableRules.keys.map(\.rawValue).sorted().joined(separator: ", ")
        return "an override sets 'retain.public: true' for 'modules', 'retain.all: true' for 'paths', or turns off for 'paths' the rules \(rules)"
    }

    private mutating func add(_ entry: OverrideV2, at index: Int) -> [(path: String?, message: String)] {
        let path = "overrides.\(index)"
        let shown = "overrides[\(index)]"
        let modules = entry.modules ?? []
        let paths = entry.paths ?? []
        var problems: [(path: String?, message: String)] = []

        if modules.isEmpty, paths.isEmpty {
            problems.append((path, "'\(shown)' must give 'modules' or 'paths'"))
        }
        if entry.retain?.publicDeclarations == nil, entry.retain?.all == nil, (entry.rules ?? [:]).isEmpty {
            problems.append((path, "'\(shown)' sets nothing: \(Self.admittedSettings)"))
        }

        if let retainsPublic = entry.retain?.publicDeclarations {
            let key = "\(shown).retain.public"
            let keyPath = "\(path).retain.public"

            if !retainsPublic {
                problems.append((keyPath, "'\(key)' can only be true: an override adds retention, it cannot remove what the top level retains"))
            } else if !paths.isEmpty {
                problems.append((keyPath, "'\(key)' applies to 'modules' only, public declarations cannot be retained by path"))
            } else {
                for (moduleIndex, module) in modules.enumerated() where module.contains(where: "*?[".contains) {
                    problems.append(("\(path).modules.\(moduleIndex)", "'\(shown).modules[\(moduleIndex)]' is a glob, 'retain.public' needs module names"))
                }
                publicModules += modules.filter { !$0.contains(where: "*?[".contains) }
            }
        }

        if let retainsAll = entry.retain?.all {
            let key = "\(shown).retain.all"
            let keyPath = "\(path).retain.all"

            if !retainsAll {
                problems.append((keyPath, "'\(key)' can only be true: an override adds retention, it cannot remove what the top level retains"))
            } else if !modules.isEmpty {
                problems.append((keyPath, "'\(key)' applies to 'paths' only, the declarations of a module cannot all be retained"))
            } else {
                retainedFiles += paths
            }
        }

        for (id, state) in (entry.rules ?? [:]).sorted(by: { $0.key < $1.key }) {
            let key = "\(shown).rules.\(id)"
            let keyPath = "\(path).rules.\(id)"

            guard let rule = RuleIdentifier(rawValue: id) else {
                problems.append((keyPath, "unknown rule '\(key)' ('periphery list-rules' lists the ids)"))
                continue
            }
            guard let kind = Self.overridableRules[rule] else {
                problems.append((keyPath, "'\(key)' cannot be set in an override: \(Self.admittedSettings)"))
                continue
            }

            if state == .on {
                problems.append((keyPath, "'\(key)' can only be off: an override turns rules off for the files it matches"))
            } else if !modules.isEmpty {
                problems.append((keyPath, "'\(key)' applies to 'paths' only, a rule cannot be turned off by module"))
            } else {
                reportExclusions += paths.map { .scoped(path: $0, kinds: [kind]) }
            }
        }

        return problems
    }
}
