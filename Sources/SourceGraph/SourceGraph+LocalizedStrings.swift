import Foundation
import SystemPackage

/// The String Catalog key facts of the graph, documented on the `SourceGraph` properties that read them.
struct LocalizedStringFacts {
    var usedLocalizedStringKeys: Set<String> = []
    var hashableKeyedLocalizedStringKeys: Set<String> = []
    var declaresHashableLocalizedType = false
    var runtimeLocalizedStringKeyPrefixesByModule: [String: Set<String>] = [:]
    var runtimeLocalizedStringKeyPrefixes: Set<String> = []
    var unprefixedRuntimeLocalizedStringKeyLocations: Set<Location> = []
    var localizedStringKeyCandidateLiteralsByFile: [SourceFile: Set<String>] = [:]
    var localizedStringKeyUsesOutsideTestFiles = LocalizedStringKeyUses()
    var nonMainBundleCatalogs: Set<FilePath> = []
}

public extension SourceGraph {
    /// Stands for the main bundle in the prefixes by module. It is not a valid module name.
    static let mainBundleScope = "main bundle"

    /// The catalogues that Swift package targets declare as resources of their own bundles. A lookup in the main bundle
    /// cannot find their keys.
    var nonMainBundleCatalogs: Set<FilePath> {
        localizedStringFacts.nonMainBundleCatalogs
    }

    func addNonMainBundleCatalogs(_ paths: Set<FilePath>) {
        localizedStringFacts.nonMainBundleCatalogs.formUnion(paths)
    }

    var usedLocalizedStringKeys: Set<String> {
        localizedStringFacts.usedLocalizedStringKeys
    }

    /// Literals passed as `Dictionary` keys or `Set` elements, keys only when `declaresHashableLocalizedType`.
    var hashableKeyedLocalizedStringKeys: Set<String> {
        localizedStringFacts.hashableKeyedLocalizedStringKeys
    }

    var declaresHashableLocalizedType: Bool {
        localizedStringFacts.declaresHashableLocalizedType
    }

    /// Literal prefixes of keys built at runtime and looked up in the calling module's bundle, by module.
    var runtimeLocalizedStringKeyPrefixesByModule: [String: Set<String>] {
        localizedStringFacts.runtimeLocalizedStringKeyPrefixesByModule
    }

    /// Literal prefixes of keys built at runtime and looked up in an unknown bundle.
    var runtimeLocalizedStringKeyPrefixes: Set<String> {
        localizedStringFacts.runtimeLocalizedStringKeyPrefixes
    }

    /// Call sites of keys built at runtime without a literal prefix, whose catalogue keys cannot be determined.
    var unprefixedRuntimeLocalizedStringKeyLocations: Set<Location> {
        localizedStringFacts.unprefixedRuntimeLocalizedStringKeyLocations
    }

    /// String literals without interpolation of the Swift sources, by file: the candidate keys of the lookups of
    /// keys built at runtime without a literal prefix in the same file.
    var localizedStringKeyCandidateLiteralsByFile: [SourceFile: Set<String>] {
        localizedStringFacts.localizedStringKeyCandidateLiteralsByFile
    }

    /// The part of the String Catalog key facts above that files outside the test targets give, read with
    /// `report_test_only`.
    var localizedStringKeyUsesOutsideTestFiles: LocalizedStringKeyUses {
        localizedStringFacts.localizedStringKeyUsesOutsideTestFiles
    }

    func addUsedLocalizedStringKeys(_ keys: Set<String>) {
        localizedStringFacts.usedLocalizedStringKeys.formUnion(keys)
    }

    func addHashableKeyedLocalizedStringKeys(_ keys: Set<String>) {
        localizedStringFacts.hashableKeyedLocalizedStringKeys.formUnion(keys)
    }

    func markHashableLocalizedTypeDeclared() {
        localizedStringFacts.declaresHashableLocalizedType = true
    }

    func addRuntimeLocalizedStringKeyPrefixes(_ prefixes: Set<String>, modules: Set<String>) {
        for module in modules {
            localizedStringFacts.runtimeLocalizedStringKeyPrefixesByModule[module, default: []].formUnion(prefixes)
        }
    }

    func addRuntimeLocalizedStringKeyPrefixes(_ prefixes: Set<String>) {
        localizedStringFacts.runtimeLocalizedStringKeyPrefixes.formUnion(prefixes)
    }

    func addUnprefixedRuntimeLocalizedStringKeyLocations(_ locations: Set<Location>) {
        localizedStringFacts.unprefixedRuntimeLocalizedStringKeyLocations.formUnion(locations)
    }

    func addLocalizedStringKeyCandidateLiterals(_ literals: Set<String>, file: SourceFile) {
        localizedStringFacts.localizedStringKeyCandidateLiteralsByFile[file, default: []].formUnion(literals)
    }

    /// With `report_test_only`, records the keys that a file outside the test targets uses.
    func addLocalizedStringKeysOutsideTestFiles(_ keys: Set<String>, hashableKeyedKeys: Set<String> = []) {
        localizedStringFacts.localizedStringKeyUsesOutsideTestFiles.keys.formUnion(keys)
        localizedStringFacts.localizedStringKeyUsesOutsideTestFiles.hashableKeyedKeys.formUnion(hashableKeyedKeys)
    }

    /// With `report_test_only`, records the prefixes of the keys that a file outside the test targets builds at runtime
    /// and looks up in the bundle of its modules.
    func addRuntimeLocalizedStringKeyPrefixesOutsideTestFiles(_ prefixes: Set<String>, modules: Set<String>) {
        for module in modules {
            localizedStringFacts.localizedStringKeyUsesOutsideTestFiles.runtimePrefixesByModule[module, default: []]
                .formUnion(prefixes)
        }
    }

    /// With `report_test_only`, records the prefixes of the keys that a file outside the test targets builds at runtime
    /// and looks up in an unknown bundle.
    func addRuntimeLocalizedStringKeyPrefixesOutsideTestFiles(_ prefixes: Set<String>) {
        localizedStringFacts.localizedStringKeyUsesOutsideTestFiles.runtimePrefixes.formUnion(prefixes)
    }
}
