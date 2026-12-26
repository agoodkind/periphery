extension ConfigurationV2 {
    /// The value at `path`, shaped like the value of the format 1 key that maps to it; nil when the file leaves it out.
    /// The rules are read by their identifier, from `rules`.
    func v1Value(at path: ConfigurationKeyMapping.Path) -> Any? {
        switch path.section {
        case .project: project?.v1Value(of: Self.key(path))
        case .build: build?.v1Value(of: Self.key(path))
        case .exclude: exclude?.v1Value(of: Self.key(path))
        case .retain: retain?.v1Value(of: Self.key(path))
        case .analysis: analysis?.v1Value(of: Self.key(path))
        case .report: report?.v1Value(of: Self.key(path))
        case .baseline: baseline?.v1Value(of: Self.key(path))
        case .variants: variants?.v1Value(of: Self.key(path))
        case .rules: preconditionFailure("\(path) is a rule, read from 'rules'")
        }
    }

    /// The value of a key of the top level, shaped like the value of the format 1 key that maps to it.
    func v1Value(ofTopLevelKey key: String) -> Any? {
        switch key {
        case "preview": preview?.rawValue
        default: preconditionFailure("'\(key)' is not a top-level key of the model")
        }
    }

    private static func key<Key: RawRepresentable<String>>(_ path: ConfigurationKeyMapping.Path) -> Key {
        guard let key = Key(rawValue: path.key) else {
            preconditionFailure("\(path) is not a key of the model")
        }

        return key
    }
}

extension ProjectSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .path: path
        case .schemes: schemes
        case .skipSchemesValidation: skipSchemesValidation
        case .xcodeListArguments: xcodeListArguments
        case .packageManifest: packageManifest
        case .includeLocalPackages: includeLocalPackages
        case .genericConfig: genericConfig
        case .bazel: bazel
        case .bazelFilter: bazelFilter
        case .bazelQuery: bazelQuery
        case .bazelIndexStore: bazelIndexStore
        case .bazelCheckVisibility: bazelCheckVisibility
        }
    }
}

extension BuildSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .arguments: arguments
        case .skip: skip
        case .clean: clean
        case .indexStorePaths: indexStorePaths
        case .derivedDataPaths: derivedDataPaths
        case .indexBuiltFrom: indexBuiltFrom
        case .strictIndex: strictIndex
        case .strictIndexCoverage: strictIndexCoverage
        case .cacheMaxAgeDays: cacheMaxAgeDays
        case .cacheMaxSizeGB: cacheMaxSizeGB
        }
    }
}

extension ExcludeSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .index: index
        case .report: report?.map(\.v1Value)
        case .targets: targets
        case .tests: tests
        case .localizedStringCatalogs: localizedStringCatalogs
        }
    }
}

extension ReportExclusionV2 {
    /// The entry as `report_exclude` reads it: a glob, or an object with `path` and `kinds`.
    var v1Value: Any {
        switch self {
        case let .glob(glob): glob
        case let .scoped(path, kinds): ["path": path, "kinds": kinds] as [String: Any]
        }
    }
}

extension RetainSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .publicDeclarations: publicDeclarations
        case .publicModules: publicModules
        case .publicExcludedSPIs: publicExcludedSPIs
        case .files: files
        case .attributes: attributes
        case .objc: objc?.modes.map(\.rawValue).sorted()
        case .jsAccessible: jsAccessible
        case .propertiesOf: propertiesOf?.map(\.rawValue)
        case .assignOnlyPropertyTypes: assignOnlyPropertyTypes
        case .externalCodableProtocols: externalCodableProtocols
        case .externalTestCaseClasses: externalTestCaseClasses
        case .unusedProtocolParameters: unusedProtocolParameters
        case .unusedParametersWithoutDefault: unusedParametersWithoutDefault
        case .swiftUIPreviews: swiftUIPreviews
        case .importedModules: importedModules
        case .synthesizedUses: synthesizedUses
        case .platformConditional: platformConditional
        case .localizedStringKeys: localizedStringKeys
        case .localizedStringLiterals: localizedStringLiterals
        case .runtimeLocalizedKeys: runtimeLocalizedKeys
        }
    }
}

extension AnalysisSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .redundantPublicMembers: redundantPublicMembers
        case .unusedSystemImports: unusedSystemImports
        case .unusedTypeParameters: unusedTypeParameters
        }
    }
}

extension ReportSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .format: format?.rawValue
        case .include: include
        case .relative: relative
        case .relativeTo: relativeTo
        case .changedSince: changedSince
        case .changedLines: changedLines
        case .write: write
        case .skipStdout: skipStdout
        case .strict: strict
        case .exitCodes: exitCodes?.rawValue
        case .verbose: verbose
        case .quiet: quiet
        case .color: color?.rawValue
        case .updateCheck: updateCheck
        }
    }
}

extension BaselineSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .path: path
        case .write: write
        case .prune: prune
        case .strict: strict
        case .format: format?.rawValue
        }
    }
}

extension VariantsSectionV2 {
    func v1Value(of key: CodingKeys) -> Any? {
        switch key {
        case .every: every
        case .platforms: platforms
        case .configurations: configurations
        case .conditions: conditions
        case .triples: triples
        }
    }
}
