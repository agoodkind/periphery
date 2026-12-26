import Foundation

/// The Metal facts of the graph, documented on the `SourceGraph` properties that read them.
struct MetalFacts {
    var metalFunctionNameReferences: Set<MetalFunctionNameReference> = []
    var metalRuntimeLibrarySites: Set<MetalRuntimeLibrarySite> = []
    var declaredMetalFunctionNames: Set<String> = []
    var declaredMetalFunctionNamesAreComplete = false
    var missingMetalFunctions: Set<Declaration> = []
}

public extension SourceGraph {
    /// Swift expressions that name a Metal function.
    var metalFunctionNameReferences: Set<MetalFunctionNameReference> {
        metalFacts.metalFunctionNameReferences
    }

    /// Swift calls that create a Metal library at run time (from source, a file, data or a binary archive).
    var metalRuntimeLibrarySites: Set<MetalRuntimeLibrarySite> {
        metalFacts.metalRuntimeLibrarySites
    }

    /// Every Metal function name of the `.metal` files, including those of conditionally compiled blocks, which
    /// are never reported.
    var declaredMetalFunctionNames: Set<String> {
        metalFacts.declaredMetalFunctionNames
    }

    /// Whether the declared Metal function names are complete, so that a literal naming none of them can be
    /// reported: false when no `.metal` file was read, or when a macro may declare functions.
    var declaredMetalFunctionNamesAreComplete: Bool {
        metalFacts.declaredMetalFunctionNamesAreComplete
    }

    /// Swift literals naming a Metal function that no `.metal` file declares.
    var missingMetalFunctions: Set<Declaration> {
        metalFacts.missingMetalFunctions
    }

    func addMetalFunctionNameReferences(_ references: Set<MetalFunctionNameReference>) {
        metalFacts.metalFunctionNameReferences.formUnion(references)
    }

    func addMetalRuntimeLibrarySites(_ sites: Set<MetalRuntimeLibrarySite>) {
        metalFacts.metalRuntimeLibrarySites.formUnion(sites)
    }

    func addDeclaredMetalFunctionNames(_ names: Set<String>, isComplete: Bool) {
        metalFacts.declaredMetalFunctionNames.formUnion(names)
        metalFacts.declaredMetalFunctionNamesAreComplete = isComplete
    }
}
