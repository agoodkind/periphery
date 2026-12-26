import Configuration
import Foundation
import Shared

/// Retains the Metal functions of `.metal` files that a Swift string literal names, and records the literals naming
/// a function that no `.metal` file declares.
///
/// An expression that is not a plain string literal may name any function, so it retains every Metal function.
/// With `retain_public`, the `[[stitchable]]` and `[[visible]]` functions are public API: a client of the library
/// looks them up by name, through `ShaderLibrary` for instance. With `report_test_only`, a function that only test
/// files name is retained for the tests only, so that it can still be reported as test-only.
final class MetalFunctionRetainer: SourceGraphMutator {
    private let graph: SourceGraph
    private let configuration: Configuration

    required init(graph: SourceGraph, configuration: Configuration, swiftVersion _: SwiftVersion) {
        self.graph = graph
        self.configuration = configuration
    }

    func mutate() throws {
        guard configuration.detectUnusedMetalFunctions else { return }

        let references = graph.metalFunctionNameReferences
        let names = Set(references.compactMap(\.name))
        let retainsEverything = references.contains { $0.name == nil }
        let referencesOutsideTestFiles = configuration.reportTestOnly
            ? references.filter { !$0.location.file.isTestFile }
            : references
        let namesOutsideTestFiles = Set(referencesOutsideTestFiles.compactMap(\.name))
        let retainsEverythingOutsideTestFiles = referencesOutsideTestFiles.contains { $0.name == nil }

        for declaration in graph.declarations(ofKind: .metalFunction) {
            if retainsEverythingOutsideTestFiles || namesOutsideTestFiles.contains(declaration.name) {
                graph.markRetained(declaration, reason: RetentionReason(Self.self, "named by a Metal function"))
            } else if configuration.retainPublic, declaration.attributes.contains(.metalExported) {
                graph.markRetained(declaration, reason: RetentionReason(Self.self, "Metal exported function with --retain-public"))
            } else if retainsEverything || names.contains(declaration.name) {
                // Only test files name it: the full walk keeps it, the walk from the app does not start from it.
                graph.markRetainedForTestsOnly(declaration, reason: RetentionReason(Self.self, "named only by code in test files, so the app does not use it through this retention"))
            }
        }

        guard graph.declaredMetalFunctionNamesAreComplete else { return }

        // A library compiled or loaded at run time may declare any function.
        if let site = graph.metalRuntimeLibrarySites.min() {
            logRuntimeLibrary(site)
            return
        }

        let declaredNames = graph.declaredMetalFunctionNames

        for reference in references.sorted(by: { $0.location < $1.location }) {
            guard let name = reference.name, !declaredNames.contains(name) else { continue }

            graph.markMissingMetalFunction(named: name, at: reference.location)
        }
    }

    private func logRuntimeLibrary(_ site: MetalRuntimeLibrarySite) {
        graph.logger.debug("Metal library created at run time at \(site.location.file.path.string):\(site.location.line) (\(site.call)): literals naming unknown Metal functions are not reported")
    }
}
