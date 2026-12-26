/// Where each key of the configuration format 1 lives in the format 2. Every setting of `Configuration` has exactly one
/// destination, `ConfigurationKeyMappingTest` checks it.
enum ConfigurationKeyMapping {
    /// A key of a section of the format 2, written `section.key`.
    struct Path: Hashable, CustomStringConvertible, Sendable {
        let section: ConfigurationV2.Section
        let key: String

        init(_ section: ConfigurationV2.Section, _ key: String) {
            self.section = section
            self.key = key
        }

        var description: String {
            "\(section.rawValue).\(key)"
        }
    }

    enum Destination: Equatable, Sendable {
        /// The v1 value is the value at `path`; a boolean is negated when `inverted`, e.g. `disable_update_check`.
        case value(Path, inverted: Bool = false)
        /// A v1 boolean that is true when the list at `path` holds `member`, e.g. `retain_objc_annotated` for
        /// `retain.objc: [annotated]`.
        case listMember(Path, member: String)
        /// A v1 boolean that turns these rules on or off together, at `rules.<id>`; `RuleIdentifier.v1KeyTurnsRuleOff`
        /// says in which direction.
        case rules([RuleIdentifier])
        /// A key written at the top level of the format 2, beside `version`, e.g. `preview`.
        case topLevel(String)
        /// A key the format 2 does not take, for the given reason.
        case notPorted(reason: String)

        /// The v2 paths the destination writes, with the list member for `listMember`.
        var slots: [(path: Path, member: String?)] {
            switch self {
            case let .value(path, _): [(path, nil)]
            case let .listMember(path, member): [(path, member)]
            case let .rules(rules): rules.map { (Path(.rules, $0.rawValue), nil) }
            case .topLevel, .notPorted: []
            }
        }
    }

    /// The destination of a v1 key, nil for a key that is not a setting.
    static func destination(ofV1Key key: String) -> Destination? {
        table[key]
    }

    /// Every v1 key with its destination, in the order of the format 2 sections.
    static let entries: [(v1Key: String, destination: Destination)] =
        topLevel + project + build + exclude + retain + analysis + report + baseline + rules + variants + notPorted

    /// The keys written at the top level of the format 2, beside `version`.
    static let topLevelKeys: [String] = entries.compactMap { entry in
        guard case let .topLevel(key) = entry.destination else { return nil }

        return key
    }

    /// The v2 paths that no v1 key reaches: the rules that are always checked, which the format 1 cannot turn off.
    static let v2OnlyPaths: Set<Path> = Set(RuleIdentifier.allCases.filter { $0.v1Key == nil }.map { Path(.rules, $0.rawValue) })

    // MARK: - Private

    private static let table = Dictionary(uniqueKeysWithValues: entries.map { ($0.v1Key, $0.destination) })

    private static func value(_ section: ConfigurationV2.Section, _ key: String, inverted: Bool = false) -> Destination {
        .value(Path(section, key), inverted: inverted)
    }

    private static let topLevel: [(String, Destination)] = [
        ("preview", .topLevel("preview")),
    ]

    private static let project: [(String, Destination)] = [
        ("project", value(.project, "path")),
        ("schemes", value(.project, "schemes")),
        ("skip_schemes_validation", value(.project, "skip_schemes_validation")),
        ("xcode_list_arguments", value(.project, "xcode_list_arguments")),
        ("json_package_manifest_path", value(.project, "package_manifest")),
        ("include_local_packages", value(.project, "include_local_packages")),
        ("generic_project_config", value(.project, "generic_config")),
        ("bazel", value(.project, "bazel")),
        ("bazel_filter", value(.project, "bazel_filter")),
        ("bazel_query", value(.project, "bazel_query")),
        ("bazel_index_store", value(.project, "bazel_index_store")),
        ("bazel_check_visibility", value(.project, "bazel_check_visibility")),
    ]

    private static let build: [(String, Destination)] = [
        ("build_arguments", value(.build, "arguments")),
        ("skip_build", value(.build, "skip")),
        ("clean_build", value(.build, "clean")),
        ("index_store_path", value(.build, "index_store_paths")),
        ("derived_data_path", value(.build, "derived_data_paths")),
        ("index_built_from", value(.build, "index_built_from")),
        ("strict_index", value(.build, "strict_index")),
        ("strict_index_coverage", value(.build, "strict_index_coverage")),
        ("cache_max_age_days", value(.build, "cache_max_age_days")),
        ("cache_max_size_gb", value(.build, "cache_max_size_gb")),
    ]

    private static let exclude: [(String, Destination)] = [
        ("index_exclude", value(.exclude, "index")),
        ("report_exclude", value(.exclude, "report")),
        ("exclude_targets", value(.exclude, "targets")),
        ("exclude_tests", value(.exclude, "tests")),
        ("localized_string_catalog_exclude", value(.exclude, "localized_string_catalogs")),
    ]

    private static let retain: [(String, Destination)] = [
        ("retain_public", value(.retain, "public")),
        ("retain_public_modules", value(.retain, "public_modules")),
        ("no_retain_spi", value(.retain, "public_excluded_spis")),
        ("retain_files", value(.retain, "files")),
        ("retain_attributes", value(.retain, "attributes")),
        ("retain_objc_annotated", .listMember(Path(.retain, "objc"), member: ObjcRetentionV2.Mode.annotated.rawValue)),
        ("retain_objc_accessible", .listMember(Path(.retain, "objc"), member: ObjcRetentionV2.Mode.accessible.rawValue)),
        ("retain_js_accessible", value(.retain, "js_accessible")),
        ("retain_codable_properties", .listMember(Path(.retain, "properties_of"), member: PropertyRetentionProtocolV2.codable.rawValue)),
        ("retain_encodable_properties", .listMember(Path(.retain, "properties_of"), member: PropertyRetentionProtocolV2.encodable.rawValue)),
        ("retain_equatable_properties", .listMember(Path(.retain, "properties_of"), member: PropertyRetentionProtocolV2.equatable.rawValue)),
        ("retain_hashable_properties", .listMember(Path(.retain, "properties_of"), member: PropertyRetentionProtocolV2.hashable.rawValue)),
        ("retain_assign_only_property_types", value(.retain, "assign_only_property_types")),
        ("external_codable_protocols", value(.retain, "external_codable_protocols")),
        ("external_test_case_classes", value(.retain, "external_test_case_classes")),
        ("retain_unused_protocol_func_params", value(.retain, "unused_protocol_parameters")),
        ("retain_unused_parameters_without_default", value(.retain, "unused_parameters_without_default")),
        ("retain_swift_ui_previews", value(.retain, "swiftui_previews")),
        ("retain_unused_imported_modules", value(.retain, "imported_modules")),
        ("retain_synthesized_uses", value(.retain, "synthesized_uses")),
        ("disable_platform_conditional_retention", value(.retain, "platform_conditional", inverted: true)),
        ("localized_string_key_patterns", value(.retain, "localized_string_keys")),
        ("localized_string_key_literal_match", value(.retain, "localized_string_literals")),
        ("retain_runtime_localized_keys", value(.retain, "runtime_localized_keys")),
    ]

    private static let analysis: [(String, Destination)] = [
        ("enable_redundant_public_members", value(.analysis, "redundant_public_members")),
        ("enable_unused_system_imports", value(.analysis, "unused_system_imports")),
        ("report_unused_type_parameters", value(.analysis, "unused_type_parameters")),
    ]

    private static let report: [(String, Destination)] = [
        ("format", value(.report, "format")),
        ("report_include", value(.report, "include")),
        ("relative_results", value(.report, "relative")),
        ("relative_results_base", value(.report, "relative_to")),
        ("changed_since", value(.report, "changed_since")),
        ("changed_lines", value(.report, "changed_lines")),
        ("write_results", value(.report, "write")),
        ("skip_stdout_results", value(.report, "skip_stdout")),
        ("strict", value(.report, "strict")),
        ("exit_codes", value(.report, "exit_codes")),
        ("verbose", value(.report, "verbose")),
        ("quiet", value(.report, "quiet")),
        ("color", value(.report, "color")),
        ("disable_update_check", value(.report, "update_check", inverted: true)),
    ]

    private static let baseline: [(String, Destination)] = [
        ("baseline", value(.baseline, "path")),
        ("write_baseline", value(.baseline, "write")),
        ("prune_baseline", value(.baseline, "prune")),
        ("strict_baseline", value(.baseline, "strict")),
        ("baseline_format", value(.baseline, "format")),
    ]

    /// The v1 keys of the rules, each with the rules it turns on or off, from `RuleIdentifier`.
    private static let rules: [(String, Destination)] = {
        var keys: [String] = []
        var rulesByKey: [String: [RuleIdentifier]] = [:]
        for rule in RuleIdentifier.allCases {
            guard let key = rule.v1Key else { continue }

            if rulesByKey[key] == nil {
                keys.append(key)
            }
            rulesByKey[key, default: []].append(rule)
        }

        return keys.compactMap { key in rulesByKey[key].map { (key, .rules($0)) } }
    }()

    private static let variants: [(String, Destination)] = [
        ("every_variant", value(.variants, "every")),
        ("variant_platforms", value(.variants, "platforms")),
        ("variant_configurations", value(.variants, "configurations")),
        ("variant_conditions", value(.variants, "conditions")),
        ("variant_triples", value(.variants, "triples")),
    ]

    private static let notPorted: [(String, Destination)] = [
        ("external_encodable_protocols", .notPorted(reason: "deprecated in 3.32.0 and removed in 4.0: external_codable_protocols has the same effect")),
    ]
}
