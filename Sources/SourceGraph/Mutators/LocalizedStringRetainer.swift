import Configuration
import Foundation
import Shared

/// Retains localized string declarations from xcstrings files that are used in Swift source code.
///
/// A key built at runtime retains the catalogue keys starting with its literal prefix (every key without a prefix, only
/// with `retain_runtime_localized_keys`):
/// in the catalogues of the calling module for a `bundle: .module` lookup, in those of the main bundle for a lookup
/// without a bundle, in every catalogue otherwise. A catalogue
/// with an unknown owning module is matched against the runtime keys of every module.
///
/// A key built at runtime without a literal prefix usually comes from a literal held next to the lookup, e.g.
/// `let keys = ["key"]` then `Bundle.main.localizedString(forKey: key, ...)` in a loop: every string literal of a
/// file with such a lookup that equals a catalogue key marks that key as used. Literals of the other files are not
/// considered, so that one lookup does not turn every literal of its module into a key.
///
/// With `report_test_only`, a key that only test files use is retained for the tests only, so that it can still be
/// reported as test-only.
///
/// Based on agoodkind/periphery@544a77d and 5c5af4c by Alex Goodkind.
final class LocalizedStringRetainer: SourceGraphMutator {
    private let graph: SourceGraph
    private let configuration: Configuration

    required init(graph: SourceGraph, configuration: Configuration, swiftVersion _: SwiftVersion) {
        self.graph = graph
        self.configuration = configuration
    }

    func mutate() throws {
        let all = try KeyUses(
            keys: graph.usedLocalizedStringKeys.union(unprefixedRuntimeLookupCandidateKeys()),
            hashableKeyedKeys: graph.hashableKeyedLocalizedStringKeys,
            modulePrefixes: graph.runtimeLocalizedStringKeyPrefixesByModule,
            globalPrefixes: graph.runtimeLocalizedStringKeyPrefixes,
            graph: graph,
            configuration: configuration
        )

        guard !all.isEmpty else { return }

        let outsideTestFiles = try configuration.reportTestOnly ? usesOutsideTestFiles() : nil

        for declaration in graph.declarations(ofKind: .localizedString) {
            let key = declaration.name
            let file = declaration.location.file
            // A catalogue without a known owner may belong to any bundle.
            let isInMainBundle = !file.modules.isEmpty && !graph.nonMainBundleCatalogs.contains(file.path.lexicallyNormalized())
            let owners = isInMainBundle ? file.modules.union([SourceGraph.mainBundleScope]) : file.modules

            guard all.matches(key, owners: owners) else { continue }

            if outsideTestFiles?.matches(key, owners: owners) ?? true {
                graph.markRetained(declaration, reason: RetentionReason(Self.self, "localized string key used by the code"))
            } else {
                // Only test files use it: the full walk keeps it, the walk from the app does not start from it.
                graph.markRetainedForTestsOnly(declaration, reason: RetentionReason(Self.self, "localized string key used only by code in test files, so the app does not use it through this retention"))
            }
        }
    }

    private func usesOutsideTestFiles() throws -> KeyUses {
        let uses = graph.localizedStringKeyUsesOutsideTestFiles
        return try KeyUses(
            keys: uses.keys.union(unprefixedRuntimeLookupCandidateKeys(outsideTestFilesOnly: true)),
            hashableKeyedKeys: uses.hashableKeyedKeys,
            modulePrefixes: uses.runtimePrefixesByModule,
            globalPrefixes: uses.runtimePrefixes,
            graph: graph,
            configuration: configuration
        )
    }

    private func unprefixedRuntimeLookupCandidateKeys(outsideTestFilesOnly: Bool = false) -> Set<String> {
        let files = Set(graph.unprefixedRuntimeLocalizedStringKeyLocations.map(\.file))
            .filter { !outsideTestFilesOnly || !$0.isTestFile }

        return files.reduce(into: Set<String>()) {
            $0.formUnion(graph.localizedStringKeyCandidateLiteralsByFile[$1] ?? [])
        }
    }

    /// The catalogue keys that some code uses, literally or through the prefix of a key built at runtime.
    private struct KeyUses {
        private let matcher: LocalizedStringKeyMatcher
        private let modulePrefixes: [String: Set<String>]
        private let globalPrefixes: Set<String>
        private let allModulePrefixes: Set<String>

        init(
            keys: Set<String>,
            hashableKeyedKeys: Set<String>,
            modulePrefixes: [String: Set<String>],
            globalPrefixes: Set<String>,
            graph: SourceGraph,
            configuration: Configuration
        ) throws {
            matcher = try LocalizedStringKeyMatcher(
                usedKeys: keys.union(graph.declaresHashableLocalizedType ? hashableKeyedKeys : []),
                patterns: configuration.localizedStringKeyPatterns
            )
            self.modulePrefixes = modulePrefixes
            self.globalPrefixes = globalPrefixes
            allModulePrefixes = modulePrefixes.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        }

        var isEmpty: Bool {
            matcher.isEmpty && modulePrefixes.isEmpty && globalPrefixes.isEmpty
        }

        func matches(_ key: String, owners: Set<String>) -> Bool {
            let prefixes = owners.isEmpty
                ? globalPrefixes.union(allModulePrefixes)
                : owners.reduce(into: globalPrefixes) { $0.formUnion(modulePrefixes[$1] ?? []) }

            return matcher.matches(key) || prefixes.contains(where: { key.hasPrefix($0) })
        }
    }
}
