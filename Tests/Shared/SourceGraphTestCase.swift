import Configuration
@testable import Indexer
import Logger
@testable import PeripheryKit
import Shared
@testable import SourceGraph
import SystemPackage
import XCTest

open class SourceGraphTestCase: XCTestCase {
    static var plan: IndexPlan!
    static var shell: Shell!
    static var logger: Logger!
    static var swiftVersion: SwiftVersion!
    static var results: [ScanResult] = []

    private static var graph: SourceGraph!
    private static var indexedConfiguration = Configuration()
    private static var allIndexedDeclarations: Set<Declaration> = []

    private var scopeStack: [DeclarationScope] = []

    override public class func setUp() {
        super.setUp()
        logger = Logger(quiet: true, verbose: false, colorMode: .never)
        shell = ShellImpl(logger: logger)
        do {
            swiftVersion = try SwiftVersion(shell: shell)
        } catch {
            fatalError("Failed to determine the Swift version: \(error.localizedDescription)")
        }
        let configuration = Configuration()
        configuration.quiet = true
        graph = SourceGraph(configuration: configuration, logger: logger)
    }

    override public final func tearDown() {
        super.tearDown()

        if (testRun?.failureCount ?? 0) > 0 {
            print(">>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>")
            SourceGraphDebugger(graph: Self.graph).describeGraph()
            print("<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<")
        }
    }

    final func index(sourceFiles: [FilePath]? = nil, indexExcludedModules: Set<String> = [], xcStringsModules: [FilePath: Set<String>] = [:], configuration: Configuration = .init()) {
        Self.index(sourceFiles: sourceFiles, indexExcludedModules: indexExcludedModules, xcStringsModules: xcStringsModules, configuration: configuration)
    }

    /// - Parameter indexExcludedModules: with `sourceFiles`, the modules some files of which `index_exclude` leaves out.
    /// - Parameter xcStringsModules: String Catalogs to read besides those of the plan, with their owning modules.
    static func index(
        sourceFiles: [FilePath]? = nil,
        indexExcludedModules: Set<String> = [],
        xibPaths: Set<FilePath> = [],
        plistPaths: Set<FilePath> = [],
        xcStringsModules: [FilePath: Set<String>] = [:],
        configuration: Configuration
    ) {
        var newPlan = plan!

        if let sourceFiles {
            newPlan = IndexPlan(
                sourceFiles: plan.sourceFiles.filter { sourceFiles.contains($0.key.path) },
                plistPaths: plan.plistPaths.union(plistPaths),
                xibPaths: plan.xibPaths.union(xibPaths),
                xcDataModelPaths: plan.xcDataModelPaths,
                xcMappingModelPaths: plan.xcMappingModelPaths,
                xcStringsPaths: plan.xcStringsPaths.union(xcStringsModules.keys),
                xcStringsModules: xcStringsModules,
                indexExcludedModules: indexExcludedModules,
                indexStorePaths: plan.indexStorePaths
            )
        } else if !xcStringsModules.isEmpty {
            newPlan = IndexPlan(
                sourceFiles: plan.sourceFiles,
                plistPaths: plan.plistPaths,
                xibPaths: plan.xibPaths,
                xcDataModelPaths: plan.xcDataModelPaths,
                xcMappingModelPaths: plan.xcMappingModelPaths,
                xcStringsPaths: plan.xcStringsPaths.union(xcStringsModules.keys),
                xcStringsModules: plan.xcStringsModules.merging(xcStringsModules) { $1 },
                expectedSourceFiles: plan.expectedSourceFiles,
                coverageTargets: plan.coverageTargets,
                unreadableUnits: plan.unreadableUnits,
                indexStorePaths: plan.indexStorePaths,
                globalAccentColorNames: plan.globalAccentColorNames
            )
        }

        indexedConfiguration = configuration
        graph = SourceGraph(configuration: configuration, logger: logger)
        let pipeline = IndexPipeline(
            plan: newPlan,
            graph: SourceGraphMutex(graph: graph),
            logger: logger.contextualized(with: "index"),
            configuration: configuration,
            swiftVersion: swiftVersion
        )
        try! pipeline.perform()

        allIndexedDeclarations = graph.allDeclarations
        try! SourceGraphMutatorRunner(
            graph: graph,
            logger: logger,
            configuration: configuration,
            swiftVersion: swiftVersion
        ).perform()
        results = ScanResultBuilder.build(for: graph, configuration: configuration)
    }

    /// What `scan --explain` prints for the query, from the last analysis.
    final func explanation(of query: String) -> String {
        DeclarationExplainer(graph: Self.graph, configuration: Self.indexedConfiguration).explain([query])
    }

    /// The number of entries the last analysis recorded for `--explain`, which is zero without it.
    final var recordedExplanationEntryCount: Int {
        Self.graph.retentionReasons.count + Self.graph.usePredecessors.count + Self.graph.discardedReferencesByUsr.count
            + Self.graph.unindexedSourceFilesByModule.count
    }

    /// The declarations the last analysis marked test-only, before the results are built.
    final var markedTestOnlyDeclarations: Set<Declaration> {
        Self.graph.testOnlyDeclarations
    }

    /// Each declaration the last analysis marked test-only, and the entry of its chain.
    final var testOnlyEntries: [Declaration: Declaration] {
        Self.graph.testOnlyEntries
    }

    /// The indexed declaration with the given name, and whether the last analysis marked it used.
    final func indexedDeclaration(named name: String) -> (declaration: Declaration, isUsed: Bool)? {
        Self.allIndexedDeclarations.first { $0.name == name }.map { ($0, Self.graph.usedDeclarations.contains($0)) }
    }

    /// The indexed declaration with the given name in the file whose path ends with the given suffix.
    final func indexedDeclaration(named name: String, inFileEndingWith suffix: String) -> Declaration? {
        Self.allIndexedDeclarations.first { $0.name == name && $0.location.file.path.string.hasSuffix(suffix) }
    }

    /// Whether the last analysis retained the declaration.
    final func isRetained(_ declaration: Declaration) -> Bool {
        Self.graph.isRetained(declaration)
    }

    /// The declarations the last analysis retained for code in test files only.
    final var retainedForTestsOnly: Set<Declaration> {
        Self.graph.retainedForTestsOnly
    }

    /// The modules whose import is reported unused in the source file with the given name.
    final func unusedImportedModules(inFileNamed fileName: String) -> Set<String> {
        Set(Self.graph.unusedModuleImports
            .filter { $0.location.file.path.lastComponent?.string == fileName }
            .map(\.name))
    }

    final func assertReferenced(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        if case .module = description.kind {
            if let declaration = Self.graph.unusedModuleImports.first(where: { $0.name == description.name }) {
                XCTFail("Expected declaration to be referenced: \(declaration)", file: file, line: line)
            }
        } else {
            guard let declaration = materialize(description, file: file, line: line) else { return }

            if !Self.graph.usedDeclarations.contains(declaration) {
                XCTFail("Expected declaration to be referenced: \(declaration)", file: file, line: line)
            }

            scopeStack.append(.declaration(declaration))
            scopedAssertions?()
            scopeStack.removeLast()
        }
    }

    final func assertNotReferenced(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        if case .module = description.kind {
            if Self.graph.unusedModuleImports.first(where: { $0.name == description.name }) == nil {
                XCTFail("Expected module to not be referenced: \(description.name)", file: file, line: line)
            }

        } else {
            guard let declaration = materialize(description, file: file, line: line) else { return }

            if !Self.results.unusedDeclarations.contains(declaration) {
                XCTFail("Expected declaration to not be referenced: \(declaration)", file: file, line: line)
            }
        }
    }

    final func assertNotIndexed(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        if let declaration = materialize(description, in: Self.allIndexedDeclarations, fail: false, file: file, line: line) {
            XCTFail("Expected declaration to not be indexed: \(declaration)", file: file, line: line)
        }
    }

    final func assertRedundantProtocol(
        _ name: String,
        implementedBy conformances: DeclarationDescription...,
        inherits inheritedProtocols: DeclarationDescription...,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        guard let declaration = materialize(.protocol(name), file: file, line: line) else { return }

        if let tuple = Self.results.redundantProtocolDeclarations[declaration] {
            let decls = tuple.references.compactMap(\.parent)

            for conformance in conformances where !decls.contains(where: { $0.kind == conformance.kind && $0.name == conformance.name }) {
                XCTFail("Expected \(conformance) to implement protocol '\(name)'.", file: file, line: line)
            }

            for inherited in inheritedProtocols where !tuple.inherited.contains(inherited.name) {
                XCTFail("Expected \(name) to inherit protocol '\(inherited.name)'.", file: file, line: line)
            }
        } else {
            XCTFail("Expected '\(name)' to be redundant.", file: file, line: line)
        }
    }

    final func assertNotRedundantProtocol(_ name: String, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(.protocol(name), file: file, line: line) else { return }

        if Self.results.redundantProtocolDeclarations.keys.contains(declaration) {
            XCTFail("Expected '\(name)' to not be redundant.", file: file, line: line)
        }
    }

    final func assertAccessibility(_ description: DeclarationDescription, _ accessibility: Accessibility, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else { return }

        if declaration.accessibility.value != accessibility {
            XCTFail("Expected \(description) to have \(accessibility) accessibility, but found \(declaration.accessibility.value).", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertRedundantPublicAccessibility(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if !Self.results.redundantPublicAccessibilityDeclarations.contains(declaration) {
            XCTFail("Expected declaration to have redundant public accessibility: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertNotRedundantPublicAccessibility(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if Self.results.redundantPublicAccessibilityDeclarations.contains(declaration) {
            XCTFail("Expected declaration to not have redundant public accessibility: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertRedundantOpenAccessibility(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if !Self.results.redundantOpenAccessibilityDeclarations.contains(declaration) {
            XCTFail("Expected declaration to have redundant open accessibility: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertNotRedundantOpenAccessibility(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if Self.results.redundantOpenAccessibilityDeclarations.contains(declaration) {
            XCTFail("Expected declaration to not have redundant open accessibility: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertMissingFinal(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if !Self.results.missingFinalDeclarations.contains(declaration) {
            XCTFail("Expected declaration to be reported as missing final: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertNotMissingFinal(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if Self.results.missingFinalDeclarations.contains(declaration) {
            XCTFail("Expected declaration to not be reported as missing final: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertRedundantAccessLevel(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if !Self.results.redundantAccessLevelDeclarations.contains(declaration) {
            XCTFail("Expected declaration to have a redundant access level: \(declaration)", file: file, line: line)
        }
    }

    final func assertNotRedundantAccessLevel(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if Self.results.redundantAccessLevelDeclarations.contains(declaration) {
            XCTFail("Expected declaration to not have a redundant access level: \(declaration)", file: file, line: line)
        }
    }

    final func assertUsedParameter(_ name: String, file: StaticString = #file, line: UInt = #line) {
        let declaration = materialize(.varParameter(name), fail: false, file: file, line: line)

        if declaration != nil {
            XCTFail("Expected parameter '\(name)' to be used.", file: file, line: line)
        }
    }

    final func assertAssignOnlyProperty(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else { return }

        if !Self.results.assignOnlyPropertyDeclarations.contains(declaration) {
            XCTFail("Expected property to be assign-only: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertUnassignedOptionalProperty(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else { return }

        if !Self.results.unassignedOptionalPropertyDeclarations.contains(declaration) {
            XCTFail("Expected property to be an unassigned optional: \(declaration)", file: file, line: line)
        }
    }

    final func assertNotUnassignedOptionalProperty(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else { return }

        if Self.results.unassignedOptionalPropertyDeclarations.contains(declaration) {
            XCTFail("Expected property to not be an unassigned optional: \(declaration)", file: file, line: line)
        }
    }

    final func assertNotAssignOnlyProperty(_ description: DeclarationDescription, scopedAssertions: (() -> Void)? = nil, file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else { return }

        if Self.graph.assignOnlyProperties.contains(declaration) {
            XCTFail("Expected property to not be assign-only: \(declaration)", file: file, line: line)
        }

        scopeStack.append(.declaration(declaration))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    final func assertSuperfluousIgnoreCommand(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        // For parameters, we need to check results directly since they're created at result-building time
        if description.kind == .varParameter {
            let found = Self.results.superfluousIgnoreCommandDeclarations.contains {
                $0.kind == description.kind && $0.name == description.name
            }
            if !found {
                XCTFail("Expected superfluous ignore command for parameter: \(description.name)", file: file, line: line)
            }
            return
        }

        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if !Self.results.superfluousIgnoreCommandDeclarations.contains(declaration) {
            XCTFail("Expected declaration to have superfluous ignore command: \(declaration)", file: file, line: line)
        }
    }

    final func assertNotSuperfluousIgnoreCommand(_ description: DeclarationDescription, file: StaticString = #file, line: UInt = #line) {
        // For parameters, we need to check results directly since they're created at result-building time
        if description.kind == .varParameter {
            let found = Self.results.superfluousIgnoreCommandDeclarations.contains {
                $0.kind == description.kind && $0.name == description.name
            }
            if found {
                XCTFail("Expected no superfluous ignore command for parameter: \(description.name)", file: file, line: line)
            }
            return
        }

        guard let declaration = materialize(description, in: Self.allIndexedDeclarations, file: file, line: line) else { return }

        if Self.results.superfluousIgnoreCommandDeclarations.contains(declaration) {
            XCTFail("Expected declaration to not have superfluous ignore command: \(declaration)", file: file, line: line)
        }
    }

    final func assertOverrides(_ description: DeclarationDescription, _ overrides: [CommentCommand.Override], file: StaticString = #file, line: UInt = #line) {
        guard let declaration = materialize(description, file: file, line: line) else {
            XCTFail("Failed to materialize \(description)", file: file, line: line)
            return
        }

        let declOverrides = declaration.commentCommands.flatMap {
            if case let .override(overrides) = $0 {
                return overrides
            }

            return []
        }

        for override in overrides {
            if !declOverrides.contains(override) {
                XCTFail("Expected override: \(override)", file: file, line: line)
            }
        }
    }

    final func module(_ name: String, scopedAssertions: (() -> Void)? = nil) {
        scopeStack.append(.module(name))
        scopedAssertions?()
        scopeStack.removeLast()
    }

    // MARK: - Private

    private func materialize(_ description: DeclarationDescription, in defaultDeclarations: Set<Declaration>? = nil, fail: Bool = true, file: StaticString, line: UInt) -> Declaration? {
        let declarations = scopedDeclarations(from: defaultDeclarations)
        let matchingDeclarations = declarations.filter { $0.kind == description.kind && $0.name == description.name }
        let matchedDeclaration = if let line = description.line {
            matchingDeclarations.first(where: { $0.location.line == line })
        } else {
            matchingDeclarations.first
        }

        if matchedDeclaration == nil, fail {
            XCTFail("Declaration not found: \(description).", file: file, line: line)
        }

        return matchedDeclaration
    }

    private func scopedDeclarations(from defaultDeclarations: Set<Declaration>? = nil) -> Set<Declaration> {
        let allDeclarations = defaultDeclarations ?? Self.graph.rootDeclarations

        guard !scopeStack.isEmpty else {
            return allDeclarations
        }

        return scopeStack.reduce(into: allDeclarations) { result, scope in
            switch scope {
            case let .declaration(declaration):
                if result.contains(declaration) {
                    result = declaration.declarations.union(declaration.unusedParameters)
                }
            case let .module(module):
                result = result.filter { $0.location.file.modules.contains(module) }
            }
        }
    }
}

private extension [ScanResult] {
    var unusedDeclarations: Set<Declaration> {
        compactMapSet {
            if case .unused = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var assignOnlyPropertyDeclarations: Set<Declaration> {
        compactMapSet {
            if case .assignOnlyProperty = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var unassignedOptionalPropertyDeclarations: Set<Declaration> {
        compactMapSet {
            if case .unassignedOptionalProperty = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var redundantProtocolDeclarations: [Declaration: (references: Set<Reference>, inherited: Set<String>)] {
        reduce(into: .init()) { result, scanResult in
            if case let .redundantProtocol(references, inherited) = scanResult.annotation {
                result[scanResult.declaration] = (references, inherited)
            }
        }
    }

    var redundantPublicAccessibilityDeclarations: Set<Declaration> {
        compactMapSet {
            if case .redundantPublicAccessibility = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var redundantOpenAccessibilityDeclarations: Set<Declaration> {
        compactMapSet {
            if case .redundantOpenAccessibility = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var redundantAccessLevelDeclarations: Set<Declaration> {
        compactMapSet {
            if case .redundantAccessLevel = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var missingFinalDeclarations: Set<Declaration> {
        compactMapSet {
            if case .missingFinal = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }

    var superfluousIgnoreCommandDeclarations: Set<Declaration> {
        compactMapSet {
            if case .superfluousIgnoreCommand = $0.annotation {
                return $0.declaration
            }

            return nil
        }
    }
}
