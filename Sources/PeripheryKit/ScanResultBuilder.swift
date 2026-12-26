import Configuration
import Foundation
import SourceGraph

public enum ScanResultBuilder {
    private static let typeKindsWithPhantomGenericParameters: Set<Declaration.Kind> = [.struct, .class, .enum]

    public static func build(for graph: SourceGraph, configuration: Configuration) -> [ScanResult] {
        let assignOnlyProperties = graph.assignOnlyProperties
        let removableDeclarations = graph.unusedDeclarations
            .subtracting(assignOnlyProperties)
            .union(graph.unusedModuleImports)
        let redundantProtocols = graph.redundantProtocols.filter { !removableDeclarations.contains($0.0) }
        let redundantPublicAccessibility = graph.redundantPublicAccessibility.filter { !removableDeclarations.contains($0.0) }
        let redundantOpenAccessibility = graph.redundantOpenAccessibility.filter { !removableDeclarations.contains($0.0) }
        let missingFinalDeclarations = graph.missingFinalDeclarations.subtracting(removableDeclarations)
        let redundantAccessLevel = graph.redundantAccessLevel.filter { !removableDeclarations.contains($0.key) }

        let annotatedRemovableDeclarations: [ScanResult] = removableDeclarations.flatMap { removableDeclaration in
            var extensionResults = [ScanResult]()

            if removableDeclaration.kind.isExtendableKind,
               !graph.retainedDeclarations.contains(removableDeclaration),
               !graph.ignoredDeclarations.contains(removableDeclaration)
            {
                let decls = removableDeclaration.descendentDeclarations.union([removableDeclaration])

                for decl in decls {
                    let extensions = graph.extensions[decl, default: []]
                    for ext in extensions {
                        extensionResults.append(ScanResult(declaration: ext, annotation: .unused))
                    }
                }
            }

            if let symbol = graph.unusedAssetCatalogSymbols[removableDeclaration] {
                return [ScanResult(declaration: removableDeclaration, annotation: .unusedAssetCatalogSymbol(symbol))]
            }

            return [ScanResult(declaration: removableDeclaration, annotation: .unused)] + extensionResults
        }
        let annotatedAssignOnlyProperties: [ScanResult] = assignOnlyProperties.map {
            .init(declaration: $0, annotation: .assignOnlyProperty)
        }
        let annotatedUnassignedOptionalProperties: [ScanResult] = graph.unassignedOptionalProperties
            .subtracting(removableDeclarations)
            .map { .init(declaration: $0, annotation: .unassignedOptionalProperty) }
        let annotatedRedundantProtocols: [ScanResult] = redundantProtocols.map { decl, tuple in
            let (references, inherited) = tuple
            let inheritedNames = inherited.compactMapSet { $0.name }
            return .init(declaration: decl, annotation: .redundantProtocol(references: references, inherited: inheritedNames))
        }
        let annotatedRedundantPublicAccessibility: [ScanResult] = redundantPublicAccessibility.map {
            .init(declaration: $0.0, annotation: .redundantPublicAccessibility(modules: $0.1))
        }
        let annotatedRedundantOpenAccessibility: [ScanResult] = redundantOpenAccessibility.map {
            .init(declaration: $0.0, annotation: .redundantOpenAccessibility(modules: $0.1))
        }
        let annotatedMissingFinal: [ScanResult] = missingFinalDeclarations.map {
            .init(declaration: $0, annotation: .missingFinal)
        }
        let annotatedRedundantAccessLevel: [ScanResult] = redundantAccessLevel.map {
            .init(declaration: $0.key, annotation: .redundantAccessLevel($0.value))
        }

        let annotatedEmptyExtensions: [ScanResult] = graph.emptyExtensions.map {
            .init(declaration: $0, annotation: .emptyExtension)
        }

        let annotatedMissingMetalFunctions: [ScanResult] = graph.missingMetalFunctions.map {
            .init(declaration: $0, annotation: .missingMetalFunction)
        }

        let annotatedTestOnlyDeclarations: [ScanResult] = graph.testOnlyDeclarations.map {
            .init(declaration: $0, annotation: .testOnly)
        }

        let annotatedSuperfluousIgnoreCommands: [ScanResult] = {
            guard configuration.superfluousIgnoreComments else { return [] }

            // Detect superfluous ignore commands.
            let superfluousDeclarations = graph.commandIgnoredDeclarations
                .filter { _, kind in kind == .declaration }
                .keys
                .filter { decl in
                    hasReferencesFromNonIgnoredCode(decl, graph: graph, outsideTestFilesOnly: configuration.reportTestOnly)
                        && !graph.suppressedAssignOnlyProperties.contains(decl)
                        && !graph.suppressedRedundantProtocols.contains(decl)
                }

            // 2. Parameters with ignore comments that are actually used (not in unusedParameters)
            let superfluousParamResults = findSuperfluousParameterIgnores(graph: graph)

            return superfluousDeclarations
                .map { .init(declaration: $0, annotation: .superfluousIgnoreCommand) }
                + superfluousParamResults
        }()

        let allAnnotatedDeclarations = annotatedRemovableDeclarations +
            annotatedAssignOnlyProperties +
            annotatedUnassignedOptionalProperties +
            annotatedRedundantProtocols +
            annotatedRedundantPublicAccessibility +
            annotatedRedundantOpenAccessibility +
            annotatedMissingFinal +
            annotatedRedundantAccessLevel +
            annotatedEmptyExtensions +
            annotatedMissingMetalFunctions +
            annotatedTestOnlyDeclarations +
            annotatedSuperfluousIgnoreCommands

        return allAnnotatedDeclarations
            .filter { result in
                guard !result.declaration.isImplicit,
                      !result.declaration.kind.isAccessorKind,
                      !graph.ignoredDeclarations.contains(result.declaration),
                      !graph.isUnreported(result.declaration.location.file)
                else { return false }

                // The generic parameter of a type may be a phantom type, which marks a specialization
                // (`Tagged<UserTag>`) without appearing in any member. Removing it would break the specializations.
                if !configuration.reportUnusedTypeParameters,
                   result.declaration.kind == .genericTypeParam,
                   let parent = result.declaration.parent,
                   Self.typeKindsWithPhantomGenericParameters.contains(parent.kind)
                {
                    return false
                }

                // Superfluous ignore command results must bypass the retained filter below.
                // Declarations with ignore comments are always in retainedDeclarations (that's
                // how ignore comments work), so filtering them out would prevent us from ever
                // reporting superfluous ignore commands.
                if case .superfluousIgnoreCommand = result.annotation {
                    return true
                }

                return !graph.retainedDeclarations.contains(result.declaration) || isRetainedForTestsOnly(result, graph: graph)
            }
    }

    /// A declaration retained for the tests alone, or by `retain_public` alone in a module whose consumers are all
    /// scanned, is still reported as test-only.
    private static func isRetainedForTestsOnly(_ result: ScanResult, graph: SourceGraph) -> Bool {
        guard case .testOnly = result.annotation else { return false }

        return graph.retainedForTestsOnly.contains(result.declaration) || graph.retainedAsPublicOnly.contains(result.declaration)
    }

    /// Checks if a declaration has references from code that is not part of the command ignored set.
    /// This indicates that the declaration would have been marked as used even without the ignore command.
    /// With `report_test_only`, the declaration of a file outside the test targets would be test-only without the
    /// command unless the app uses it: only the references outside test files, from declarations that are not
    /// test-only, count.
    private static func hasReferencesFromNonIgnoredCode(_ decl: Declaration, graph: SourceGraph, outsideTestFilesOnly: Bool) -> Bool {
        let references = graph.references(to: decl)
        let isProtocolMember = decl.parent?.kind == .protocol
        let outsideTestFilesOnly = outsideTestFilesOnly && !decl.location.file.isTestFile

        for ref in references {
            guard ref.kind != .retained, let parent = ref.parent else { continue }

            if outsideTestFilesOnly, ref.location.file.isTestFile || graph.testOnlyEntries[parent] != nil {
                continue
            }

            // Protocol members naturally accumulate related references from conformances and
            // default implementations even when genuinely unused. Only normal references indicate
            // actual usage.
            if isProtocolMember, ref.kind != .normal {
                continue
            }

            if graph.commandIgnoredDeclarations[parent] == nil {
                if graph.usedDeclarations.contains(parent) {
                    return true
                }
            }
        }

        return false
    }

    /// Finds parameters that have `// periphery:ignore:parameters` comments but are actually used.
    /// If a parameter is ignored but NOT in unusedParameters, it means it's used and the ignore is superfluous.
    private static func findSuperfluousParameterIgnores(graph: SourceGraph) -> [ScanResult] {
        var results: [ScanResult] = []

        for decl in graph.functionsWithIgnoredParameters {
            let ignoredParamNames = decl.commentCommands.ignoredParameterNames
            let unusedParamNames = Set(decl.unusedParameters.compactMap(\.name))

            for ignoredParamName in ignoredParamNames {
                if !unusedParamNames.contains(ignoredParamName) {
                    // The ignored parameter is actually used - create a result for it
                    let parentUsrs = decl.usrs.sorted().joined(separator: "-")
                    let usr = "param-\(ignoredParamName)-\(decl.name)-\(parentUsrs)"
                    let paramDecl = Declaration(
                        name: ignoredParamName,
                        kind: .varParameter,
                        usrs: [usr],
                        location: decl.location
                    )
                    paramDecl.parent = decl
                    results.append(.init(declaration: paramDecl, annotation: .superfluousIgnoreCommand))
                }
            }
        }

        return results
    }
}
