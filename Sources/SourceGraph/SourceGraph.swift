import Configuration
import Foundation
import Logger
import Shared
import SystemPackage

public final class SourceGraph {
    public private(set) var allDeclarations: Set<Declaration> = []
    public private(set) var usedDeclarations: Set<Declaration> = []
    /// With `report_test_only`, the entries of the test-only chains, the declarations reported as `testOnly`.
    public internal(set) var testOnlyDeclarations: Set<Declaration> = []
    /// With `report_test_only`, each declaration outside test files that only code in test files uses, and the entry
    /// of its chain.
    public internal(set) var testOnlyEntries: [Declaration: Declaration] = [:]
    /// With `report_test_only`, the retained declarations that only code in test files keeps, and nothing else.
    public internal(set) var retainedForTestsOnly: Set<Declaration> = []
    /// With `report_test_only`, the modules whose consumers are all scanned, such as those of the local Swift packages
    /// of an Xcode project: `retain_public` keeps their public declarations, but does not make them used by the app.
    public internal(set) var modulesWithIndexedConsumers: Set<String> = []
    /// With `report_test_only`, the public declarations of `modulesWithIndexedConsumers` that `retain_public` retains,
    /// and nothing else.
    public internal(set) var retainedAsPublicOnly: Set<Declaration> = []
    /// With `report_test_only`, the modules read only for their uses of the others: nothing located in them is reported.
    public internal(set) var unreportedModules: Set<String> = []
    public private(set) var redundantProtocols: [Declaration: (references: Set<Reference>, inherited: Set<Reference>)] = [:]
    /// Protocols that would be redundant were they not retained by an ignore comment.
    public private(set) var suppressedRedundantProtocols: Set<Declaration> = []
    public private(set) var rootDeclarations: Set<Declaration> = []
    public private(set) var redundantPublicAccessibility: [Declaration: Set<String>] = [:]
    public private(set) var redundantOpenAccessibility: [Declaration: Set<String>] = [:]
    public private(set) var missingFinalDeclarations: Set<Declaration> = []
    public private(set) var redundantAccessLevel: [Declaration: RedundantAccessLevel] = [:]
    public private(set) var emptyExtensions: Set<Declaration> = []
    public private(set) var rootReferences: Set<Reference> = []
    public private(set) var allReferences: Set<Reference> = []
    public private(set) var retainedDeclarations: Set<Declaration> = []
    public private(set) var ignoredDeclarations: Set<Declaration> = []
    public private(set) var assetReferences: Set<AssetReference> = []
    public private(set) var mainAttributedDeclarations: Set<Declaration> = []
    public private(set) var allReferencesByUsr: [String: Set<Reference>] = [:]
    public private(set) var indexedSourceFiles: [SourceFile] = []
    public private(set) var unusedModuleImports: Set<Declaration> = []
    public private(set) var assignOnlyProperties: Set<Declaration> = []
    public private(set) var suppressedAssignOnlyProperties: Set<Declaration> = []
    public private(set) var unassignedOptionalProperties: Set<Declaration> = []
    public private(set) var extensions: [Declaration: Set<Declaration>] = [:]
    public private(set) var commandIgnoredDeclarations: [Declaration: CommandIgnoreKind] = [:]
    public private(set) var functionsWithIgnoredParameters: Set<Declaration> = []
    public private(set) var platformConditionalNames: Set<String> = []
    public private(set) var parameterAttributeNames: Set<String> = []
    public private(set) var platformConditionalNamesByFile: [SourceFile: Set<String>] = [:]
    /// With `report_test_only`, the names written in the `#if` clauses of the files outside the test targets that the
    /// index does not show as compiled.
    public internal(set) var conditionalCompilationNames: Set<String> = []
    var localizedStringFacts = LocalizedStringFacts()
    public private(set) var synthesizedUses: Set<SynthesizedUse> = []
    /// Locations of the property components of key paths that are not the argument of a `keyPath:` subscript.
    public private(set) var keyPathComponentLocations: Set<Location> = []
    var assetCatalogFacts = AssetCatalogFacts()
    var metalFacts = MetalFacts()

    /// Whether the graph records why declarations are retained or used, and why references are discarded, for
    /// `--explain`. Nothing is recorded otherwise, so a normal scan pays nothing.
    public let recordsExplanations: Bool
    public private(set) var retentionReasons: [Declaration: [RetentionReason]] = [:]
    public private(set) var discardedReferencesByUsr: [String: [DiscardedReference]] = [:]
    public private(set) var usePredecessors: [Declaration: UsePredecessor] = [:]
    /// Source files without index data, by module (target), recorded only for `--explain`.
    public private(set) var unindexedSourceFilesByModule: [String: [FilePath]] = [:]

    private var indexedModules: Set<String> = []
    private var indexExcludedModules: Set<String> = []
    private var indexedSystemModules: Set<String> = []
    private var systemModulesByUsr: [String: Set<String>] = [:]
    private var unindexedExportedModules: Set<String> = []
    private var allDeclarationsByKind: [Declaration.Kind: Set<Declaration>] = [:]
    private var allDeclarationsByUsr: [String: Declaration] = [:]
    private var moduleToExportingModules: [String: Set<String>] = [:]
    private var syntheticUsrLocations: [String: [Location]] = [:]
    private(set) var variantTwins = VariantTwins()

    private let configuration: Configuration
    /// Whether declarations sharing a USR across build variants are kept as twins, only with `every_variant`.
    public let keepsVariantTwins: Bool
    let logger: Logger

    public init(configuration: Configuration, logger: Logger) {
        self.configuration = configuration
        self.logger = logger
        recordsExplanations = !configuration.explain.isEmpty
        keepsVariantTwins = configuration.everyVariant
    }

    public func indexingComplete() {
        rootDeclarations = allDeclarations.filter { $0.parent == nil }
        rootReferences = allReferences.filter { $0.parent == nil }
        unindexedExportedModules = Set(moduleToExportingModules.keys)
            .subtracting(indexedModules.subtracting(indexExcludedModules))
            .subtracting(indexedSystemModules)
    }

    public var unusedDeclarations: Set<Declaration> {
        allDeclarations.subtracting(usedDeclarations)
    }

    public func declarations(ofKind kind: Declaration.Kind) -> Set<Declaration> {
        allDeclarationsByKind[kind] ?? []
    }

    public func declarations(ofKinds kinds: Set<Declaration.Kind>) -> Set<Declaration> {
        declarations(ofKinds: Array(kinds))
    }

    public func declarations(ofKinds kinds: [Declaration.Kind]) -> Set<Declaration> {
        kinds.flatMapSet { allDeclarationsByKind[$0, default: []] }
    }

    public func declaration(withUsr usr: String) -> Declaration? {
        allDeclarationsByUsr[usr]
    }

    public func references(to decl: Declaration) -> Set<Reference> {
        decl.usrs.flatMapSet { references(to: $0) }
    }

    public func references(to usr: String) -> Set<Reference> {
        allReferencesByUsr[usr, default: []]
    }

    public func hasReferences(to decl: Declaration) -> Bool {
        decl.usrs.contains { !allReferencesByUsr[$0, default: []].isEmpty }
    }

    func markRedundantProtocol(_ declaration: Declaration, references: Set<Reference>, inherited: Set<Reference>) {
        redundantProtocols[declaration] = (references, inherited)
    }

    func markSuppressedRedundantProtocol(_ declaration: Declaration) {
        _ = suppressedRedundantProtocols.insert(declaration)
    }

    func markRedundantPublicAccessibility(_ declaration: Declaration, modules: Set<String>) {
        redundantPublicAccessibility[declaration] = modules
    }

    func unmarkRedundantPublicAccessibility(_ declaration: Declaration) {
        _ = redundantPublicAccessibility.removeValue(forKey: declaration)
    }

    func markRedundantOpenAccessibility(_ declaration: Declaration, modules: Set<String>) {
        redundantOpenAccessibility[declaration] = modules
    }

    func markMissingFinal(_ declaration: Declaration) {
        missingFinalDeclarations.insert(declaration)
    }

    func markRedundantAccessLevel(_ declaration: Declaration, accessibility: Accessibility, context: Accessibility?) {
        redundantAccessLevel[declaration] = RedundantAccessLevel(accessibility: accessibility, context: context)
    }

    func markIgnored(_ declaration: Declaration) {
        _ = ignoredDeclarations.insert(declaration)
    }

    public func markCommandIgnored(_ declaration: Declaration, kind: CommandIgnoreKind) {
        commandIgnoredDeclarations[declaration] = kind
    }

    public func markHasIgnoredParameters(_ declaration: Declaration) {
        _ = functionsWithIgnoredParameters.insert(declaration)
    }

    public func markRetained(_ declaration: Declaration) {
        retainedForTestsOnly.remove(declaration)
        retainedAsPublicOnly.remove(declaration)

        if let parent = declaration.parent {
            for usr in declaration.usrs {
                let reference = Reference(
                    name: declaration.name,
                    kind: .retained,
                    declarationKind: declaration.kind,
                    usr: usr,
                    location: declaration.location
                )
                reference.parent = parent
                add(reference, from: parent)
            }
        } else {
            _ = retainedDeclarations.insert(declaration)
        }
    }

    /// Retains the declaration, and records the reason when explanations are recorded. The reason is only built in
    /// that case.
    public func markRetained(_ declaration: Declaration, reason: @autoclosure () -> RetentionReason) {
        if recordsExplanations {
            recordRetentionReason(reason(), for: declaration)
        }

        markRetained(declaration)
    }

    public func markRetained(_ declarations: Set<Declaration>, reason: @autoclosure () -> RetentionReason) {
        guard recordsExplanations else {
            markRetained(declarations)
            return
        }

        let reason = reason()
        declarations.forEach { markRetained($0, reason: reason) }
    }

    func unmarkRetained(_ declaration: Declaration) {
        if recordsExplanations {
            retentionReasons.removeValue(forKey: declaration)
        }

        retainedDeclarations.remove(declaration)
        retainedForTestsOnly.remove(declaration)
        retainedAsPublicOnly.remove(declaration)

        let retainedReferences = declaration.usrs.flatMapSet { usr in
            allReferencesByUsr[usr, default: []]
        }.filter { reference in
            reference.kind == .retained && reference.parent === declaration.parent
        }

        for reference in retainedReferences {
            remove(reference)
        }
    }

    public func markRetained(_ declarations: Set<Declaration>) {
        declarations.forEach { markRetained($0) }
    }

    func markAssignOnlyProperty(_ declaration: Declaration) {
        _ = assignOnlyProperties.insert(declaration)
    }

    func markSuppressedAssignOnlyProperty(_ declaration: Declaration) {
        _ = suppressedAssignOnlyProperties.insert(declaration)
    }

    func markUnassignedOptionalProperty(_ declaration: Declaration) {
        _ = unassignedOptionalProperties.insert(declaration)
    }

    func markMainAttributed(_ declaration: Declaration) {
        _ = mainAttributedDeclarations.insert(declaration)
    }

    public func isRetained(_ declaration: Declaration) -> Bool {
        retainedDeclarations.contains(declaration) || references(to: declaration).contains { $0.kind == .retained }
    }

    public func add(_ declaration: Declaration) {
        allDeclarations.insert(declaration)
        allDeclarationsByKind[declaration.kind, default: []].insert(declaration)
        for usr in declaration.usrs {
            if let existingDecl = allDeclarationsByUsr[usr] {
                if keepsVariantTwins, VariantTwins.areTwins(declaration, existingDecl) {
                    addVariantTwin(declaration, of: existingDecl, usr: usr)
                    continue
                }

                logger.warn("""
                Declaration conflict detected: a declaration with the USR '\(usr)' has already been indexed.
                This issue can cause inconsistent and incorrect results.
                Existing declaration: \(existingDecl), declared in modules: \(existingDecl.location.file.modules.sorted())
                Conflicting declaration: \(declaration), declared in modules: \(declaration.location.file.modules.sorted())
                To resolve this warning, make sure all build modules are uniquely named.
                """)
                // Keep the declaration that sorts first to ensure deterministic results
                // regardless of indexing order.
                if declaration < existingDecl {
                    allDeclarationsByUsr[usr] = declaration
                }
            } else {
                allDeclarationsByUsr[usr] = declaration
            }
        }
    }

    public func add(_ declarations: Set<Declaration>) {
        declarations.forEach { add($0) }
    }

    /// Keeps both twins without a warning. The twin that sorts first is the canonical one, whatever the indexing
    /// order: `declaration(withUsr:)` returns it, the graph sets hold it and it parents the children of every twin,
    /// so that it is the one reported, once.
    private func addVariantTwin(_ declaration: Declaration, of existing: Declaration, usr: String) {
        guard variantTwins.add(declaration, of: existing, usr: usr), declaration < existing else { return }

        allDeclarationsByUsr[usr] = declaration
        variantTwins.moveChildren(from: existing, to: declaration)
        if allDeclarations.remove(existing) != nil {
            allDeclarations.insert(declaration)
        }
        if allDeclarationsByKind[existing.kind]?.remove(existing) != nil {
            allDeclarationsByKind[declaration.kind, default: []].insert(declaration)
        }
    }

    public func remove(_ declaration: Declaration) {
        declaration.parent?.declarations.remove(declaration)
        allDeclarations.remove(declaration)
        allDeclarationsByKind[declaration.kind]?.remove(declaration)
        rootDeclarations.remove(declaration)
        usedDeclarations.remove(declaration)
        assignOnlyProperties.remove(declaration)
        suppressedAssignOnlyProperties.remove(declaration)
        unassignedOptionalProperties.remove(declaration)
        declaration.usrs.forEach { allDeclarationsByUsr.removeValue(forKey: $0) }
        variantTwins.remove(usrs: declaration.usrs)
    }

    public func add(_ reference: Reference) {
        _ = allReferences.insert(reference)
        allReferencesByUsr[reference.usr, default: []].insert(reference)
    }

    func addRootReference(_ reference: Reference) {
        rootReferences.insert(reference)
        add(reference)
    }

    public func add(_ references: Set<Reference>) {
        allReferences.formUnion(references)
        references.forEach { allReferencesByUsr[$0.usr, default: []].insert($0) }
    }

    public func add(_ reference: Reference, from declaration: Declaration) {
        if reference.kind == .related {
            _ = declaration.related.insert(reference)
        } else {
            _ = declaration.references.insert(reference)
        }

        add(reference)
    }

    /// Removes the reference, and records why when explanations are recorded.
    func remove(_ reference: Reference, discardedBy mutator: Any.Type, detail: @autoclosure () -> String) {
        if recordsExplanations {
            let discarded = DiscardedReference(reference: reference, mutator: String(describing: mutator), detail: detail())
            discardedReferencesByUsr[reference.usr, default: []].append(discarded)
        }

        remove(reference)
    }

    func remove(_ reference: Reference) {
        _ = allReferences.remove(reference)
        allReferencesByUsr[reference.usr]?.remove(reference)

        if let parent = reference.parent {
            parent.references.remove(reference)
            parent.related.remove(reference)
        }
    }

    public func add(_ assetReference: AssetReference) {
        _ = assetReferences.insert(assetReference)
    }

    /// A literal naming a Metal function that no `.metal` file declares, recorded once per location.
    func markMissingMetalFunction(named name: String, at location: Location) {
        let id = SyntheticUsr.missingMetalFunction(name, in: location.file.path, projectRoot: configuration.projectRoot)
        guard let usr = numberedSyntheticUsr(id, at: location) else { return }

        metalFacts.missingMetalFunctions.insert(Declaration(name: name, kind: .metalFunction, usrs: [usr], location: location))
    }

    public func addSynthesizedUses(_ uses: Set<SynthesizedUse>) {
        synthesizedUses.formUnion(uses)
    }

    public func addKeyPathComponentLocations(_ locations: Set<Location>) {
        keyPathComponentLocations.formUnion(locations)
    }

    func markUsed(_ declaration: Declaration) {
        _ = usedDeclarations.insert(declaration)
    }

    /// Records how the used-declaration traversal first reached the declaration, keeping the first predecessor.
    func recordUsePredecessor(_ predecessor: UsePredecessor, for declaration: Declaration) {
        guard recordsExplanations, usePredecessors[declaration] == nil else { return }

        usePredecessors[declaration] = predecessor
    }

    public func addUnindexedSourceFiles(_ files: [FilePath], module: String) {
        guard recordsExplanations else { return }

        unindexedSourceFilesByModule[module, default: []].append(contentsOf: files)
    }

    func recordRetentionReason(_ reason: RetentionReason, for declaration: Declaration) {
        if !retentionReasons[declaration, default: []].contains(reason) {
            retentionReasons[declaration, default: []].append(reason)
        }
    }

    func isUsed(_ declaration: Declaration) -> Bool {
        usedDeclarations.contains(declaration)
    }

    func isExternal(_ reference: Reference) -> Bool {
        declaration(withUsr: reference.usr) == nil
    }

    public func addIndexedSourceFile(_ file: SourceFile) {
        indexedSourceFiles.append(file)
    }

    public func addPlatformConditionalNames(_ names: Set<String>, in file: SourceFile) {
        platformConditionalNames.formUnion(names)
        platformConditionalNamesByFile[file, default: []].formUnion(names)
    }

    public func addParameterAttributeNames(_ names: Set<String>) {
        parameterAttributeNames.formUnion(names)
    }

    public func addIndexedModules(_ modules: Set<String>) {
        indexedModules.formUnion(modules)
    }

    public func isModuleIndexed(_ module: String) -> Bool {
        indexedModules.contains(module)
    }

    public func addIndexExcludedModules(_ modules: Set<String>) {
        indexExcludedModules.formUnion(modules)
    }

    /// Whether every declaration of the module is known: it is indexed and `index_exclude` leaves none of its files
    /// out, so that a reference to it cannot go unseen.
    public func isModuleFullyIndexed(_ module: String) -> Bool {
        indexedModules.contains(module) && !indexExcludedModules.contains(module)
    }

    public func addExportedModule(_ module: String, exportedBy exportingModules: Set<String>) {
        moduleToExportingModules[module, default: []].formUnion(exportingModules)
    }

    public func moduleExportsUnindexedModules(_ module: String) -> Bool {
        unindexedExportedModules.contains { unindexedModule in
            isModule(unindexedModule, exportedBy: module)
        }
    }

    public func isModule(_ module: String, exportedBy exportingModule: String) -> Bool {
        // Walk the modules exporting `module`, directly or transitively. System modules can export each other
        // (a Swift overlay and its Clang module share a name), so visited modules are tracked.
        var visited: Set<String> = [module]
        var pending = [module]

        while let current = pending.popLast() {
            for exporter in moduleToExportingModules[current, default: []] {
                if exporter == exportingModule {
                    return true
                }

                if visited.insert(exporter).inserted {
                    pending.append(exporter)
                }
            }
        }

        return false
    }

    /// Records the system modules found in the index store, the modules each of them may export, and the system
    /// modules declaring the given external USRs. `targets` are the target triples the system units were built for.
    public func addSystemModules(
        _ modules: Set<String>,
        exports: [String: Set<String>],
        modulesByUsr: [String: Set<String>],
        targets: Set<String>
    ) {
        indexedSystemModules.formUnion(modules)

        let knownExports = SystemModuleExports.known(forTargets: targets)
        for (module, exportedModules) in exports.merging(knownExports, uniquingKeysWith: { $0.union($1) }) {
            for exportedModule in exportedModules
                where exportedModule != module && !SystemModuleExports.implicitlyImported.contains(exportedModule)
            {
                moduleToExportingModules[exportedModule, default: []].insert(module)
            }
        }

        for (usr, usrModules) in modulesByUsr {
            systemModulesByUsr[usr, default: []].formUnion(usrModules)
        }
    }

    public func isSystemModuleIndexed(_ module: String) -> Bool {
        indexedSystemModules.contains(module)
    }

    /// The system modules that may declare the given USR, or `nil` when none is known.
    public func systemModules(forUsr usr: String) -> Set<String>? {
        let modules = systemModulesByUsr[usr, default: []].union(SystemModuleUsr.modules(in: usr))
        return modules.isEmpty ? nil : modules
    }

    func markUnusedModuleImport(_ statement: ImportStatement) {
        let file = statement.location.file.path
        let id = SyntheticUsr.moduleImport(statement.module, in: file, projectRoot: configuration.projectRoot)
        guard let usr = numberedSyntheticUsr(id, at: statement.location) else { return }

        let decl = Declaration(name: statement.module, kind: .module, usrs: [usr], location: statement.location)
        unusedModuleImports.insert(decl)
    }

    /// Empty extensions are absent from the index store, so they are recorded from the syntax tree.
    public func markEmptyExtension(extendedTypeName: String, location: Location) {
        let id = SyntheticUsr.emptyExtension(of: extendedTypeName, in: location.file.path, projectRoot: configuration.projectRoot)
        guard let usr = numberedSyntheticUsr(id, at: location) else { return }

        let decl = Declaration(name: extendedTypeName, kind: .extension, usrs: [usr], location: location)
        emptyExtensions.insert(decl)
    }

    /// Results of one kind that share a file, such as two empty extensions of one type, share their base id. They are
    /// numbered in the order they are marked, which is source order within a file. A location that is already marked,
    /// as when a file belongs to several targets, yields `nil`.
    private func numberedSyntheticUsr(_ id: String, at location: Location) -> String? {
        var locations = syntheticUsrLocations[id, default: []]
        guard !locations.contains(location) else { return nil }

        locations.append(location)
        syntheticUsrLocations[id] = locations
        return SyntheticUsr.numbered(id, occurrence: locations.count)
    }

    func markExtension(_ extensionDecl: Declaration, extending extendedDecl: Declaration) {
        _ = extensions[extendedDecl, default: []].insert(extensionDecl)
    }

    func inheritedTypeReferences(of decl: Declaration, seenDeclarations: Set<Declaration> = []) -> Set<Reference> {
        var references = Set<Reference>()

        for reference in decl.immediateInheritedTypeReferences {
            references.insert(reference)

            if let inheritedDecl = declaration(withUsr: reference.usr) {
                // Detect circular references. The following is valid Swift.
                // class SomeClass {}
                // extension SomeClass: SomeProtocol {}
                // protocol SomeProtocol: SomeClass {}
                guard !seenDeclarations.contains(inheritedDecl) else { continue }

                references = inheritedTypeReferences(of: inheritedDecl, seenDeclarations: seenDeclarations.union([decl])).union(references)
            }
        }

        return references
    }

    func inheritedDeclarations(of decl: Declaration) -> [Declaration] {
        inheritedTypeReferences(of: decl).compactMap { declaration(withUsr: $0.usr) }
    }

    func immediateSubclasses(of decl: Declaration) -> Set<Declaration> {
        references(to: decl)
            .filter { $0.kind == .related && $0.declarationKind == .class }
            .flatMap { $0.parent?.usrs ?? [] }
            .compactMapSet { declaration(withUsr: $0) }
    }

    func subclasses(of decl: Declaration) -> Set<Declaration> {
        let immediate = immediateSubclasses(of: decl)
        let allSubclasses = immediate.flatMapSet { subclasses(of: $0) }
        return immediate.union(allSubclasses)
    }

    func extendedDeclarationReference(forExtension extensionDeclaration: Declaration) throws -> Reference? {
        guard let extendedKind = extensionDeclaration.kind.extendedKind else {
            throw PeripheryError.sourceGraphIntegrityError(message: "Unknown extended reference kind for extension '\(extensionDeclaration.kind.rawValue)'")
        }

        return extensionDeclaration.references
            .filter { $0.declarationKind == extendedKind && $0.name == extensionDeclaration.name }
            .min()
    }

    func extendedDeclaration(forExtension extensionDeclaration: Declaration) throws -> Declaration? {
        guard let extendedReference = try extendedDeclarationReference(forExtension: extensionDeclaration) else { return nil }

        return declaration(withUsr: extendedReference.usr)
    }

    func allSuperDeclarationsInOverrideChain(from decl: Declaration) -> Set<Declaration> {
        guard decl.isOverride else { return [] }

        let overridenDecl = decl.related
            .filter { $0.declarationKind == decl.kind && $0.name == decl.name }
            .compactMap { declaration(withUsr: $0.usr) }
            .min()

        guard let overridenDecl else {
            return []
        }

        return Set([overridenDecl]).union(allSuperDeclarationsInOverrideChain(from: overridenDecl))
    }

    func baseDeclaration(fromOverride decl: Declaration) -> (declaration: Declaration, isResolved: Bool) {
        guard decl.isOverride else { return (decl, true) }

        let baseDecl = references(to: decl)
            .filter {
                $0.kind == .related &&
                    $0.declarationKind == decl.kind &&
                    $0.name == decl.name
            }
            .compactMap(\.parent)
            .min()

        guard let baseDecl else {
            // Base reference is external, return the current function as it's the closest.
            return (decl, false)
        }

        return baseDeclaration(fromOverride: baseDecl)
    }

    func allOverrideDeclarations(fromBase decl: Declaration) -> Set<Declaration> {
        decl.relatedEquivalentReferences
            .compactMap { declaration(withUsr: $0.usr) }
            .reduce(into: .init()) { result, decl in
                guard decl.isOverride else { return }

                result.insert(decl)
                result.formUnion(allOverrideDeclarations(fromBase: decl))
            }
    }

    func isCodable(_ decl: Declaration) -> Bool {
        conforms(decl, to: ["Codable", "Decodable", "Encodable"] + configuration.externalEncodableProtocols + configuration.externalCodableProtocols)
    }

    func isEncodable(_ decl: Declaration) -> Bool {
        conforms(decl, to: ["Encodable"] + configuration.externalEncodableProtocols + configuration.externalCodableProtocols)
    }

    func isEquatable(_ decl: Declaration) -> Bool {
        conforms(decl, to: ["Equatable", "Hashable", "Comparable"])
    }

    func isHashable(_ decl: Declaration) -> Bool {
        conforms(decl, to: ["Hashable"])
    }

    private func conforms(_ decl: Declaration, to typeNames: [String]) -> Bool {
        inheritedTypeReferences(of: decl).contains {
            [.protocol, .typealias].contains($0.declarationKind) && typeNames.contains($0.name)
        }
    }
}
