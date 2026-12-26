import Configuration
import Foundation
import Logger
import Shared
import SourceGraph
import SystemPackage

public struct IndexPipeline {
    /// The global accent color of Xcode's app templates, assumed when no build setting names it.
    static let defaultGlobalAccentColorName = "AccentColor"

    private let plan: IndexPlan
    private let graph: SourceGraphMutex
    private let logger: ContextualLogger
    private let configuration: Configuration
    private let swiftVersion: SwiftVersion

    public init(plan: IndexPlan, graph: SourceGraphMutex, logger: ContextualLogger, configuration: Configuration, swiftVersion: SwiftVersion) {
        self.plan = plan
        self.graph = graph
        self.logger = logger
        self.configuration = configuration
        self.swiftVersion = swiftVersion
    }

    public func perform() throws {
        let gaps = try IndexCoverage(plan: plan, logger: logger, configuration: configuration).verify()

        if !configuration.explain.isEmpty {
            graph.withLock { graph in
                gaps.forEach { graph.addUnindexedSourceFiles($0.files, module: $0.target) }
            }
        }

        if !configuration.disableUnusedImportAnalysis, !plan.indexExcludedModules.isEmpty {
            graph.withLock { $0.addIndexExcludedModules(plan.indexExcludedModules) }
        }

        if configuration.reportTestOnly, !plan.modulesWithIndexedConsumers.isEmpty {
            graph.withLock { $0.addModulesWithIndexedConsumers(plan.modulesWithIndexedConsumers) }
        }
        if configuration.reportTestOnly, !plan.unreportedModules.isEmpty {
            graph.withLock { $0.addUnreportedModules(plan.unreportedModules) }
        }

        // Generated String Catalog symbols are mapped to their keys rather than indexed as source.
        let generatedStringSymbolFiles = plan.sourceFiles.filter { configuration.isAnalyzedGeneratedStringSymbolsFile($0.key.path) }
        try SwiftIndexer(
            sourceFiles: plan.sourceFiles.filter { generatedStringSymbolFiles[$0.key] == nil },
            graph: graph,
            logger: logger,
            configuration: configuration,
            swiftVersion: swiftVersion
        ).perform()

        if configuration.enableUnusedSystemImports, !configuration.disableUnusedImportAnalysis {
            try SystemModuleIndexer(indexStorePaths: plan.indexStorePaths, graph: graph, logger: logger).perform()
        }

        if !plan.plistPaths.isEmpty {
            try ResourceIndexer(
                files: plan.plistPaths,
                strategy: InfoPlistIndexing(configuration: configuration),
                graph: graph,
                logger: logger,
                configuration: configuration
            ).perform()
        }

        if !plan.xibPaths.isEmpty {
            try ResourceIndexer(
                files: plan.xibPaths,
                strategy: XibIndexing(configuration: configuration),
                graph: graph,
                logger: logger,
                configuration: configuration
            ).perform()
        }

        if !plan.xcDataModelPaths.isEmpty {
            try ResourceIndexer(
                files: plan.xcDataModelPaths,
                strategy: XCDataModelIndexing(),
                graph: graph,
                logger: logger,
                configuration: configuration
            ).perform()
        }

        if !plan.xcMappingModelPaths.isEmpty {
            try ResourceIndexer(
                files: plan.xcMappingModelPaths,
                strategy: XCMappingModelIndexing(),
                graph: graph,
                logger: logger,
                configuration: configuration
            ).perform()
        }

        if !plan.xcStringsPaths.isEmpty, !configuration.disableUnusedLocalizedStringAnalysis {
            graph.withLock { $0.addNonMainBundleCatalogs(plan.nonMainBundleCatalogs) }
            try GeneratedStringSymbolsIndexer(files: generatedStringSymbolFiles, graph: graph, logger: logger, configuration: configuration).perform()
            try XCStringsIndexer(
                files: plan.xcStringsPaths,
                modulesByFile: plan.xcStringsModules,
                testModules: plan.sourceFiles.keys.filter(\.isTestFile).reduce(into: Set<String>()) { $0.formUnion($1.modules) },
                interfaceBuilderFiles: plan.xibPaths,
                graph: graph,
                logger: logger,
                configuration: configuration
            ).perform()
        }

        if configuration.detectUnusedMetalFunctions {
            let projectRoot = configuration.projectRoot
            let root = projectRoot.isEmpty ? FilePath.current : projectRoot.makeAbsolute()
            try MetalFunctionIndexer(root: root, buildDirectories: plan.buildDirectories, graph: graph, logger: logger, configuration: configuration).perform()
        }

        if configuration.detectsUnusedAssetCatalogSymbols {
            let accentColorNames = plan.globalAccentColorNames.flatMap { $0.isEmpty ? nil : $0 } ?? [Self.defaultGlobalAccentColorName]
            graph.withLock { $0.addAssetCatalogNameReferences(accentColorNames) }
        }

        graph.withLock { $0.indexingComplete() }
    }
}
