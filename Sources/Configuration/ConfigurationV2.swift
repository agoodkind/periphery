import Shared
import Yams

/// The options of the configuration file format 2, grouped by section. Every value is optional: a value left out keeps
/// the default. `ConfigurationKeyMapping` gives the section and key of each v1 key. A file with `version: 2` loads through it.
struct ConfigurationV2: Codable, Equatable, Sendable {
    var version: Int?
    var preview: PreviewVersion?
    var extends: ExtendsV2?
    var overrides: [OverrideV2]?
    var project: ProjectSectionV2?
    var build: BuildSectionV2?
    var exclude: ExcludeSectionV2?
    var rules: [RuleIdentifier: RuleState]?
    var retain: RetainSectionV2?
    var analysis: AnalysisSectionV2?
    var report: ReportSectionV2?
    var baseline: BaselineSectionV2?
    var variants: VariantsSectionV2?

    init(yaml: String) throws {
        self = try YAMLDecoder().decode(Self.self, from: yaml)
    }

    /// The sections of the format 2, in the order of the documentation.
    enum Section: String, CaseIterable, Sendable {
        case project
        case build
        case exclude
        case rules
        case retain
        case analysis
        case report
        case baseline
        case variants

        /// The keys the model reads in the section.
        var modelKeys: [String] {
            switch self {
            case .project: ProjectSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .build: BuildSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .exclude: ExcludeSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .rules: RuleIdentifier.allCases.map(\.rawValue)
            case .retain: RetainSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .analysis: AnalysisSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .report: ReportSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .baseline: BaselineSectionV2.CodingKeys.allCases.map(\.stringValue)
            case .variants: VariantsSectionV2.CodingKeys.allCases.map(\.stringValue)
            }
        }
    }

    /// Whether a rule is checked: `on` or `off`. YAML 1.1 reads an unquoted on/off as a boolean, so a boolean is read too.
    enum RuleState: Codable, Equatable, Sendable {
        case on
        case off

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()

            switch try container.decode(String.self).lowercased() {
            case "on", "true", "yes":
                self = .on
            case "off", "false", "no":
                self = .off
            case let value:
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected 'on' or 'off', got '\(value)'")
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(self == .on ? "on" : "off")
        }
    }
}

/// The Objective-C declarations retained: `off`, `annotated`, `accessible`, or a list of them.
struct ObjcRetentionV2: Codable, Equatable, Sendable {
    enum Mode: String, CaseIterable, Codable, Sendable {
        case annotated
        case accessible
    }

    var modes: Set<Mode>

    init(from decoder: Decoder) throws {
        if var list = try probeShape({ try decoder.unkeyedContainer() }) {
            var modes = Set<Mode>()
            while !list.isAtEnd {
                try modes.insert(list.decode(Mode.self))
            }
            self.modes = modes
            return
        }

        let container = try decoder.singleValueContainer()
        let value = try container.decode(String.self)
        if value == "off" {
            modes = []
        } else if let mode = Mode(rawValue: value) {
            modes = [mode]
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected 'off', 'annotated', 'accessible' or a list of them, got '\(value)'")
        }
    }

    func encode(to encoder: Encoder) throws {
        if modes.isEmpty {
            var container = encoder.singleValueContainer()
            try container.encode("off")
        } else {
            var container = encoder.unkeyedContainer()
            try container.encode(contentsOf: modes.map(\.rawValue).sorted())
        }
    }
}

/// The protocols whose conforming types keep all their properties (`retain.properties_of`).
enum PropertyRetentionProtocolV2: String, CaseIterable, Codable, Sendable {
    case codable = "Codable"
    case encodable = "Encodable"
    case equatable = "Equatable"
    case hashable = "Hashable"
}

/// An entry of `exclude.report`: a path glob, or a glob limited to some result kinds.
enum ReportExclusionV2: Codable, Equatable, Sendable {
    case glob(String)
    case scoped(path: String, kinds: [String])

    private enum CodingKeys: String, CodingKey {
        case path
        case kinds
    }

    init(from decoder: Decoder) throws {
        if let container = try probeShape({ try decoder.container(keyedBy: CodingKeys.self) }) {
            self = try .scoped(path: container.decode(String.self, forKey: .path), kinds: container.decode([String].self, forKey: .kinds))
        } else {
            self = try .glob(decoder.singleValueContainer().decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case let .glob(glob):
            var container = encoder.singleValueContainer()
            try container.encode(glob)
        case let .scoped(path, kinds):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path, forKey: .path)
            try container.encode(kinds, forKey: .kinds)
        }
    }
}

/// The files a file extends (`extends`): one path or a list of paths, relative to the file that declares them.
struct ExtendsV2: Codable, Equatable, Sendable {
    var paths: [String]

    init(from decoder: Decoder) throws {
        if var list = try probeShape({ try decoder.unkeyedContainer() }) {
            var paths: [String] = []
            while !list.isAtEnd {
                try paths.append(list.decode(String.self))
            }
            self.paths = paths
        } else {
            paths = try [decoder.singleValueContainer().decode(String.self)]
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(contentsOf: paths)
    }
}

/// An entry of `overrides`: settings for the modules (`modules`, target names) or the files (`paths`, globs) it
/// matches. The rule ids are checked when the entry is applied, so that an unknown one is reported with the others.
struct OverrideV2: Codable, Equatable, Sendable {
    var modules: [String]?
    var paths: [String]?
    var retain: OverrideRetainV2?
    var rules: [String: ConfigurationV2.RuleState]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case modules
        case paths
        case retain
        case rules
    }
}

struct OverrideRetainV2: Codable, Equatable, Sendable {
    var publicDeclarations: Bool?
    var all: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case publicDeclarations = "public"
        case all
    }
}

struct ProjectSectionV2: Codable, Equatable, Sendable {
    var path: String?
    var schemes: [String]?
    var skipSchemesValidation: Bool?
    var xcodeListArguments: [String]?
    var packageManifest: String?
    var includeLocalPackages: [String]?
    var genericConfig: String?
    var bazel: Bool?
    var bazelFilter: String?
    var bazelQuery: String?
    var bazelIndexStore: String?
    var bazelCheckVisibility: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case path
        case schemes
        case skipSchemesValidation = "skip_schemes_validation"
        case xcodeListArguments = "xcode_list_arguments"
        case packageManifest = "package_manifest"
        case includeLocalPackages = "include_local_packages"
        case genericConfig = "generic_config"
        case bazel
        case bazelFilter = "bazel_filter"
        case bazelQuery = "bazel_query"
        case bazelIndexStore = "bazel_index_store"
        case bazelCheckVisibility = "bazel_check_visibility"
    }
}

struct BuildSectionV2: Codable, Equatable, Sendable {
    var arguments: [String]?
    var skip: Bool?
    var clean: Bool?
    var indexStorePaths: [String]?
    var derivedDataPaths: [String]?
    var indexBuiltFrom: String?
    var strictIndex: Bool?
    var strictIndexCoverage: Bool?
    var cacheMaxAgeDays: Int?
    var cacheMaxSizeGB: Int?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case arguments
        case skip
        case clean
        case indexStorePaths = "index_store_paths"
        case derivedDataPaths = "derived_data_paths"
        case indexBuiltFrom = "index_built_from"
        case strictIndex = "strict_index"
        case strictIndexCoverage = "strict_index_coverage"
        case cacheMaxAgeDays = "cache_max_age_days"
        case cacheMaxSizeGB = "cache_max_size_gb"
    }
}

struct ExcludeSectionV2: Codable, Equatable, Sendable {
    var index: [String]?
    var report: [ReportExclusionV2]?
    var targets: [String]?
    var tests: Bool?
    var localizedStringCatalogs: [String]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case index
        case report
        case targets
        case tests
        case localizedStringCatalogs = "localized_string_catalogs"
    }
}

struct RetainSectionV2: Codable, Equatable, Sendable {
    var publicDeclarations: Bool?
    var publicModules: [String]?
    var publicExcludedSPIs: [String]?
    var files: [String]?
    var attributes: [String]?
    var objc: ObjcRetentionV2?
    var jsAccessible: Bool?
    var propertiesOf: [PropertyRetentionProtocolV2]?
    var assignOnlyPropertyTypes: [String]?
    var externalCodableProtocols: [String]?
    var externalTestCaseClasses: [String]?
    var unusedProtocolParameters: Bool?
    var unusedParametersWithoutDefault: Bool?
    var swiftUIPreviews: Bool?
    var importedModules: [String]?
    var synthesizedUses: Bool?
    var platformConditional: Bool?
    var localizedStringKeys: [String]?
    var localizedStringLiterals: Bool?
    var runtimeLocalizedKeys: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case publicDeclarations = "public"
        case publicModules = "public_modules"
        case publicExcludedSPIs = "public_excluded_spis"
        case files
        case attributes
        case objc
        case jsAccessible = "js_accessible"
        case propertiesOf = "properties_of"
        case assignOnlyPropertyTypes = "assign_only_property_types"
        case externalCodableProtocols = "external_codable_protocols"
        case externalTestCaseClasses = "external_test_case_classes"
        case unusedProtocolParameters = "unused_protocol_parameters"
        case unusedParametersWithoutDefault = "unused_parameters_without_default"
        case swiftUIPreviews = "swiftui_previews"
        case importedModules = "imported_modules"
        case synthesizedUses = "synthesized_uses"
        case platformConditional = "platform_conditional"
        case localizedStringKeys = "localized_string_keys"
        case localizedStringLiterals = "localized_string_literals"
        case runtimeLocalizedKeys = "runtime_localized_keys"
    }
}

/// Options of the analysis that are not a rule turned on or off.
struct AnalysisSectionV2: Codable, Equatable, Sendable {
    var redundantPublicMembers: Bool?
    var unusedSystemImports: Bool?
    var unusedTypeParameters: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case redundantPublicMembers = "redundant_public_members"
        case unusedSystemImports = "unused_system_imports"
        case unusedTypeParameters = "unused_type_parameters"
    }
}

struct ReportSectionV2: Codable, Equatable, Sendable {
    var format: OutputFormat?
    var include: [String]?
    var relative: Bool?
    var relativeTo: String?
    var changedSince: String?
    var changedLines: Bool?
    var write: String?
    var skipStdout: Bool?
    var strict: Bool?
    var exitCodes: ExitCodes?
    var verbose: Bool?
    var quiet: Bool?
    var color: ColorOption?
    var updateCheck: Bool?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case format
        case include
        case relative
        case relativeTo = "relative_to"
        case changedSince = "changed_since"
        case changedLines = "changed_lines"
        case write
        case skipStdout = "skip_stdout"
        case strict
        case exitCodes = "exit_codes"
        case verbose
        case quiet
        case color
        case updateCheck = "update_check"
    }
}

struct BaselineSectionV2: Codable, Equatable, Sendable {
    var path: String?
    var write: String?
    var prune: Bool?
    var strict: Bool?
    var format: BaselineFormat?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case path
        case write
        case prune
        case strict
        case format
    }
}

/// The builds scanned together, one per variant.
struct VariantsSectionV2: Codable, Equatable, Sendable {
    var every: Bool?
    var platforms: [String]?
    var configurations: [String]?
    var conditions: [String]?
    var triples: [String]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case every
        case platforms
        case configurations
        case conditions
        case triples
    }
}

/// The container that `body` opens, nil when the value has another shape (a scalar for a list, ...).
private func probeShape<Container>(_ body: () throws -> Container) throws -> Container? {
    do {
        return try body()
    } catch DecodingError.typeMismatch {
        return nil
    }
}

extension RuleIdentifier: Codable, CodingKeyRepresentable {}

extension OutputFormat: Codable {
    public init(from decoder: Decoder) throws {
        self = try decodeCase(from: decoder)
    }
}

extension ColorOption: Codable {
    public init(from decoder: Decoder) throws {
        self = try decodeCase(from: decoder)
    }
}

extension ExitCodes: Codable {
    public init(from decoder: Decoder) throws {
        self = try decodeCase(from: decoder)
    }
}

extension BaselineFormat: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(Int.self)

        guard let format = Self(rawValue: rawValue) else {
            let accepted = Self.allCases.map { "\($0.rawValue)" }.joined(separator: ", ")
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected one of \(accepted), got \(rawValue)")
        }

        self = format
    }
}

extension ObjcRetentionV2.Mode {
    init(from decoder: Decoder) throws {
        self = try decodeCase(from: decoder)
    }
}

extension PropertyRetentionProtocolV2 {
    init(from decoder: Decoder) throws {
        self = try decodeCase(from: decoder)
    }
}

/// A case of a string enum, an invalid value being reported with the accepted ones.
private func decodeCase<Value: RawRepresentable & CaseIterable>(from decoder: Decoder) throws -> Value where Value.RawValue == String {
    let container = try decoder.singleValueContainer()
    let rawValue = try container.decode(String.self)

    guard let value = Value(rawValue: rawValue) else {
        let accepted = Value.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "expected one of \(accepted), got '\(rawValue)'")
    }

    return value
}
