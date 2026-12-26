import Extensions
import FilenameMatcher
import Foundation
import Shared
import SystemPackage

public final class Configuration {
    public static let defaultConfigurationFile = FilePath(".periphery.yml")
    /// Looked up in this order, the first existing file wins; `.outskirts.*` is accepted for projects that used Outskirts.
    public static let configurationFileNames = [".periphery.yml", ".periphery.yaml", ".outskirts.yml", ".outskirts.yaml"]

    public init() {}

    @Setting(key: "project", defaultValue: nil, convert: SettingConverter.filePath)
    public var project: FilePath?

    @Setting(key: "format", defaultValue: .default)
    public var outputFormat: OutputFormat

    @Setting(key: "schemes", defaultValue: [])
    public var schemes: [String]

    @Setting(key: "exclude_tests", defaultValue: false)
    public var excludeTests: Bool

    @Setting(key: "exclude_targets", defaultValue: [])
    public var excludeTargets: [String]

    @Setting(key: "index_exclude", defaultValue: ["**/*?.build/**/*", "**/SourcePackages/checkouts/**"], requireDefaultValues: true)
    public var indexExclude: [String]

    @Setting(key: "report_exclude", defaultValue: [], convert: SettingConverter.reportExclude)
    public var reportExclude: [ReportExcludeEntry]

    @Setting(key: "report_include", defaultValue: [])
    public var reportInclude: [String]

    @Setting(key: "build_arguments", defaultValue: [])
    public var buildArguments: [String]

    @Setting(key: "xcode_list_arguments", defaultValue: [])
    public var xcodeListArguments: [String]

    @Setting(key: "retain_assign_only_property_types", defaultValue: [])
    public var retainAssignOnlyPropertyTypes: [String]

    @Setting(key: "enable_unassigned_optional_analysis", defaultValue: false)
    public var enableUnassignedOptionalAnalysis: Bool

    @Setting(key: "external_encodable_protocols", defaultValue: [])
    public var externalEncodableProtocols: [String]

    @Setting(key: "external_codable_protocols", defaultValue: [])
    public var externalCodableProtocols: [String]

    @Setting(key: "external_test_case_classes", defaultValue: [])
    public var externalTestCaseClasses: [String]

    @Setting(key: "retain_objc_accessible", defaultValue: false)
    public var retainObjcAccessible: Bool

    @Setting(key: "retain_js_accessible", defaultValue: false)
    public var retainJsAccessible: Bool

    @Setting(key: "retain_objc_annotated", defaultValue: false)
    public var retainObjcAnnotated: Bool

    @Setting(key: "retain_files", defaultValue: [])
    public var retainFiles: [String]

    /// Also takes a list of modules in the configuration file, read as `retain_public_modules`.
    @Setting(key: "retain_public", defaultValue: false, kind: .boolOrStringList, convert: SettingConverter.bool)
    public var retainPublic: Bool

    @Setting(key: "retain_public_modules", defaultValue: [])
    public var retainPublicModules: [String]

    @Setting(key: "no_retain_spi", defaultValue: [])
    public var noRetainSPI: [String]

    @Setting(key: "retain_assign_only_properties", defaultValue: false)
    public var retainAssignOnlyProperties: Bool

    @Setting(key: "retain_unused_protocol_func_params", defaultValue: false)
    public var retainUnusedProtocolFuncParams: Bool

    @Setting(key: "retain_unused_parameters_without_default", defaultValue: false)
    public var retainUnusedParametersWithoutDefault: Bool

    @Setting(key: "retain_swift_ui_previews", defaultValue: false)
    public var retainSwiftUIPreviews: Bool

    @Setting(key: "disable_redundant_public_analysis", defaultValue: false)
    public var disableRedundantPublicAnalysis: Bool

    @Setting(key: "enable_redundant_public_members", defaultValue: false)
    public var enableRedundantPublicMembers: Bool

    @Setting(key: "enable_open_final_analysis", defaultValue: false)
    public var enableOpenFinalAnalysis: Bool

    @Setting(key: "enable_empty_extension_analysis", defaultValue: false)
    public var enableEmptyExtensionAnalysis: Bool

    @Setting(key: "enable_redundant_access_level_analysis", defaultValue: false)
    public var enableRedundantAccessLevelAnalysis: Bool

    @Setting(key: "report_unused_type_parameters", defaultValue: false)
    public var reportUnusedTypeParameters: Bool

    @Setting(key: "report_test_only", defaultValue: false)
    public var reportTestOnly: Bool

    @Setting(key: "disable_platform_conditional_retention", defaultValue: true)
    public var disablePlatformConditionalRetention: Bool

    @Setting(key: "disable_unused_import_analysis", defaultValue: false)
    public var disableUnusedImportAnalysis: Bool

    @Setting(key: "enable_unused_system_imports", defaultValue: false)
    public var enableUnusedSystemImports: Bool

    @Setting(key: "disable_unused_localized_string_analysis", defaultValue: false)
    public var disableUnusedLocalizedStringAnalysis: Bool

    @Setting(key: "localized_string_catalog_exclude", defaultValue: ["**/InfoPlist.xcstrings", "**/AppShortcuts.xcstrings"])
    public var localizedStringCatalogExclude: [String]

    @Setting(key: "localized_string_key_patterns", defaultValue: [])
    public var localizedStringKeyPatterns: [String]

    @Setting(key: "localized_string_key_literal_match", defaultValue: false)
    public var localizedStringKeyLiteralMatch: Bool

    @Setting(key: "retain_runtime_localized_keys", defaultValue: true)
    public var retainRuntimeLocalizedKeys: Bool

    @Setting(key: "superfluous_ignore_comments", defaultValue: true)
    public var superfluousIgnoreComments: Bool

    @Setting(key: "retain_unused_imported_modules", defaultValue: [])
    public var retainUnusedImportedModules: [String]

    @Setting(key: "retain_codable_properties", defaultValue: false)
    public var retainCodableProperties: Bool

    @Setting(key: "retain_encodable_properties", defaultValue: false)
    public var retainEncodableProperties: Bool

    @Setting(key: "retain_equatable_properties", defaultValue: false)
    public var retainEquatableProperties: Bool

    @Setting(key: "retain_hashable_properties", defaultValue: false)
    public var retainHashableProperties: Bool

    @Setting(key: "verbose", defaultValue: false)
    public var verbose: Bool

    @Setting(key: "quiet", defaultValue: false)
    public var quiet: Bool

    @Setting(key: "color", defaultValue: .default)
    public var color: ColorOption

    @Setting(key: "disable_update_check", defaultValue: false)
    public var disableUpdateCheck: Bool

    @Setting(key: "strict", defaultValue: false)
    public var strict: Bool

    @Setting(key: "exit_codes", defaultValue: .default)
    public var exitCodes: ExitCodes

    @Setting(key: "index_store_path", defaultValue: [], convert: SettingConverter.filePathList)
    public var indexStorePath: [FilePath]

    @Setting(key: "derived_data_path", defaultValue: [], convert: SettingConverter.filePathList)
    public var derivedDataPath: [FilePath]

    @Setting(key: "skip_build", defaultValue: false)
    public var skipBuild: Bool

    @Setting(key: "skip_schemes_validation", defaultValue: false)
    public var skipSchemesValidation: Bool

    @Setting(key: "clean_build", defaultValue: false)
    public var cleanBuild: Bool

    @Setting(key: "strict_index", defaultValue: false)
    public var strictIndex: Bool

    @Setting(key: "strict_index_coverage", defaultValue: false)
    public var strictIndexCoverage: Bool

    @Setting(key: "every_variant", defaultValue: false)
    public var everyVariant: Bool

    @Setting(key: "variant_platforms", defaultValue: [])
    public var variantPlatforms: [String]

    @Setting(key: "variant_configurations", defaultValue: [])
    public var variantConfigurations: [String]

    @Setting(key: "variant_conditions", defaultValue: [])
    public var variantConditions: [String]

    @Setting(key: "variant_triples", defaultValue: [])
    public var variantTriples: [String]
    @Setting(key: "index_built_from", defaultValue: nil, convert: SettingConverter.optionalString)
    public var indexBuiltFrom: String?

    @Setting(key: "relative_results", defaultValue: false)
    public var relativeResults: Bool

    @Setting(key: "relative_results_base", defaultValue: nil, convert: SettingConverter.filePath)
    public var relativeResultsBase: FilePath?

    @Setting(key: "changed_since", defaultValue: nil, convert: SettingConverter.optionalString)
    public var changedSince: String?

    @Setting(key: "changed_lines", defaultValue: false)
    public var changedLines: Bool

    @Setting(key: "json_package_manifest_path", defaultValue: nil, convert: SettingConverter.filePath)
    public var jsonPackageManifestPath: FilePath?

    @Setting(key: "include_local_packages", defaultValue: [], convert: SettingConverter.filePathList)
    public var includeLocalPackages: [FilePath]

    @Setting(key: "cache_max_age_days", defaultValue: 14)
    public var cacheMaxAgeDays: Int

    @Setting(key: "cache_max_size_gb", defaultValue: 20)
    public var cacheMaxSizeGB: Int

    @Setting(key: "baseline", defaultValue: nil, convert: SettingConverter.filePath)
    public var baseline: FilePath?

    @Setting(key: "write_baseline", defaultValue: nil, convert: SettingConverter.filePath)
    public var writeBaseline: FilePath?

    @Setting(key: "prune_baseline", defaultValue: false)
    public var pruneBaseline: Bool

    @Setting(key: "strict_baseline", defaultValue: false)
    public var strictBaseline: Bool

    @Setting(key: "baseline_format", defaultValue: .default)
    public var baselineFormat: BaselineFormat

    @Setting(key: "write_results", defaultValue: nil, convert: SettingConverter.filePath)
    public var writeResults: FilePath?

    @Setting(key: "skip_stdout_results", defaultValue: false)
    public var skipStdoutResults: Bool

    @Setting(key: "generic_project_config", defaultValue: nil, convert: SettingConverter.filePath)
    public var genericProjectConfig: FilePath?

    @Setting(key: "bazel", defaultValue: false)
    public var bazel: Bool

    @Setting(key: "bazel_filter", defaultValue: nil, convert: SettingConverter.optionalString)
    public var bazelFilter: String?

    @Setting(key: "bazel_query", defaultValue: nil, convert: SettingConverter.optionalString)
    public var bazelQuery: String?

    @Setting(key: "bazel_index_store", defaultValue: nil, convert: SettingConverter.filePath)
    public var bazelIndexStore: FilePath?

    @Setting(key: "bazel_check_visibility", defaultValue: false)
    public var bazelCheckVisibility: Bool

    @Setting(key: "retain_synthesized_uses", defaultValue: false)
    public var retainSynthesizedUses: Bool

    @Setting(key: "retain_attributes", defaultValue: [])
    public var retainAttributes: [String]

    @Setting(key: "detect_unused_asset_catalog_colors", defaultValue: false)
    public var detectUnusedAssetCatalogColors: Bool

    @Setting(key: "detect_unused_asset_catalog_images", defaultValue: false)
    public var detectUnusedAssetCatalogImages: Bool

    @Setting(key: "detect_unused_metal_functions", defaultValue: false)
    public var detectUnusedMetalFunctions: Bool

    /// The preview turned on (`--preview 4.0`), nil without one; see `PreviewDefaults`.
    @Setting(key: "preview", defaultValue: nil, kind: .enumeration(PreviewVersion.allCases.map(\.rawValue)), convert: SettingConverter.previewVersion)
    public var preview: PreviewVersion?

    // Non user facing.
    public var guidedSetup: Bool = false
    public var projectRoot: FilePath = .init()

    /// The options that Bazel mode gives to the scan that Bazel runs. The saved configuration cannot replace them: a
    /// path from a configuration file must be inside the project, a path that the user types may be anywhere.
    public var bazelScanArguments: [String] = []

    /// The declarations to explain (`--explain`, command line only): names, USRs, result ids (`p2_…`) or `file:line` locations.
    public var explain: [String] = []
    /// Prints the build commands instead of scanning (`--print-commands`, command line only).
    public var printCommands = false
    /// The configuration file the last load read when it is of the format 1 (no `version`, an empty file included),
    /// nil when it read none or a file of the format 2.
    public internal(set) var loadedFormat1File: FilePath?

    public var hasNonDefaultValues: Bool {
        settings.contains(where: \.hasNonDefaultValue)
    }

    // MARK: - Helpers

    /// Applies a value given on the command line, which takes precedence over the configuration file whatever it is,
    /// the default included. A nil value was not given and leaves the setting untouched.
    public func apply<T: Equatable>(_ path: KeyPath<Configuration, Setting<T>>, _ value: T?) {
        guard let value else { return }

        self[keyPath: path].wrappedValue = value
        self[keyPath: path].isGiven = true
    }

    public func apply<T: Equatable>(_ path: KeyPath<Configuration, Setting<T?>>, _ value: T?) {
        guard let value else { return }

        self[keyPath: path].wrappedValue = value
        self[keyPath: path].isGiven = true
    }

    /// Whether some public declarations are retained, by `retain_public` or `retain_public_modules`.
    public var retainsPublicDeclarations: Bool {
        retainPublic || !retainPublicModules.isEmpty
    }

    /// Whether the public declarations of a file compiled into the given modules are retained.
    public func retainsPublicDeclarations(inModules modules: Set<String>) -> Bool {
        retainPublic || retainPublicModules.contains(where: modules.contains)
    }

    public var indexExcludeMatchers: [FilenameMatcher] = []
    public var retainFilesMatchers: [FilenameMatcher] = []
    public var reportIncludeMatchers: [FilenameMatcher] = []
    public var localizedStringCatalogExcludeMatchers: [FilenameMatcher] = []

    /// Name of the Swift file Xcode generates for the symbols of asset catalog resources.
    public static let generatedAssetSymbolsFileName = "GeneratedAssetSymbols.swift"
    public static let generatedStringSymbolsFileNamePrefix = "GeneratedStringSymbols_"

    /// Whether any kind of unused asset catalog symbol is detected.
    public var detectsUnusedAssetCatalogSymbols: Bool {
        detectUnusedAssetCatalogColors || detectUnusedAssetCatalogImages
    }

    /// Whether the file holds generated asset catalog symbols that must be analyzed, which is only the case when
    /// unused asset catalog symbols are detected.
    public func isAnalyzedGeneratedAssetSymbolsFile(_ path: FilePath) -> Bool {
        detectsUnusedAssetCatalogSymbols && path.lastComponent?.string == Self.generatedAssetSymbolsFileName
    }

    /// Whether the file holds the String Catalog symbols Xcode generates (`GeneratedStringSymbols_<Table>.swift`)
    /// and must be read, which is only the case when unused localized strings are detected.
    public func isAnalyzedGeneratedStringSymbolsFile(_ path: FilePath) -> Bool {
        guard !disableUnusedLocalizedStringAnalysis, path.extension == "swift",
              let name = path.lastComponent?.string
        else { return false }

        return name.hasPrefix(Self.generatedStringSymbolsFileNamePrefix)
    }

    // MARK: - Private

    lazy var settings: [any AbstractSetting] = [
        $project, $schemes, $excludeTargets, $excludeTests, $indexExclude, $reportExclude, $reportInclude, $outputFormat,
        $retainPublic, $retainPublicModules, $noRetainSPI, $retainFiles, $retainAssignOnlyProperties, $retainAssignOnlyPropertyTypes, $enableUnassignedOptionalAnalysis, $retainObjcAccessible,
        $retainJsAccessible, $retainObjcAnnotated, $retainUnusedProtocolFuncParams, $retainUnusedParametersWithoutDefault, $retainSwiftUIPreviews, $disableRedundantPublicAnalysis, $enableRedundantPublicMembers, $enableOpenFinalAnalysis, $enableEmptyExtensionAnalysis, $enableRedundantAccessLevelAnalysis, $reportUnusedTypeParameters, $reportTestOnly,
        $disablePlatformConditionalRetention, $disableUnusedImportAnalysis, $enableUnusedSystemImports, $disableUnusedLocalizedStringAnalysis, $localizedStringCatalogExclude, $localizedStringKeyPatterns, $localizedStringKeyLiteralMatch, $retainRuntimeLocalizedKeys, $superfluousIgnoreComments, $retainUnusedImportedModules,
        $externalEncodableProtocols, $externalCodableProtocols, $externalTestCaseClasses, $verbose, $quiet, $color,
        $disableUpdateCheck, $strict, $exitCodes, $indexStorePath, $derivedDataPath,
        $skipBuild, $skipSchemesValidation, $cleanBuild, $strictIndex, $strictIndexCoverage, $everyVariant, $variantPlatforms, $variantConfigurations, $variantConditions, $variantTriples, $indexBuiltFrom, $cacheMaxAgeDays, $cacheMaxSizeGB, $buildArguments, $xcodeListArguments, $relativeResults, $relativeResultsBase, $changedSince, $changedLines,
        $jsonPackageManifestPath, $includeLocalPackages, $retainCodableProperties, $retainEncodableProperties, $retainEquatableProperties,
        $retainHashableProperties, $baseline, $writeBaseline, $pruneBaseline, $strictBaseline, $baselineFormat,
        $writeResults, $skipStdoutResults, $genericProjectConfig,
        $bazel, $bazelFilter, $bazelQuery, $bazelIndexStore, $bazelCheckVisibility,
        $retainSynthesizedUses, $retainAttributes, $detectUnusedAssetCatalogColors, $detectUnusedAssetCatalogImages,
        $detectUnusedMetalFunctions, $preview,
    ]
}
