import Configuration
import Extensions
import Foundation
import Indexer
import Logger
import PeripheryKit
import ProjectDrivers
import Shared
import SourceGraph
import SystemPackage

final class Scan {
    private let configuration: Configuration
    private let logger: Logger
    private let graph: SourceGraph
    private let swiftVersion: SwiftVersion

    required init(configuration: Configuration, logger: Logger, swiftVersion: SwiftVersion) {
        self.configuration = configuration
        self.logger = logger
        self.swiftVersion = swiftVersion
        graph = SourceGraph(configuration: configuration, logger: logger)
    }

    struct Output {
        let results: [ScanResult]
        /// The call sites of the localized string keys built at runtime without a literal prefix, which may look up
        /// any key.
        let unprefixedRuntimeLocalizedStringKeyLocations: Set<Location>
        /// The driver that built the project, to build it again after a fix.
        let driver: ProjectDriver
        /// The Swift source files of each module of the project's own targets.
        let projectModuleSources: [String: [FilePath]]
        /// The modules of the unused imports that the analysis treats as system modules.
        let systemModules: Set<String>
        /// The directories the build writes to, such as the scratch paths of a Swift package.
        let scratchPaths: [FilePath]
    }

    func perform(project: Project) throws -> Output {
        if let notice = Self.everyVariantPreviewNotice(configuration) {
            logger.info(notice)
        }
        Self.everyVariantWarnings(configuration).forEach { logger.warn($0) }

        if !configuration.derivedDataPath.isEmpty {
            configuration.indexStorePath = try DerivedDataIndexStore.merge(
                indexStorePaths: configuration.indexStorePath,
                derivedDataPaths: configuration.derivedDataPath
            )
        }

        if !configuration.indexStorePath.isEmpty {
            let option = configuration.derivedDataPath.isEmpty ? "--index-store-path" : "--derived-data-path"
            logger.warn("When using the '\(option)' option please ensure that Xcode is not running. False-positives can occur if Xcode writes to the index store while periphery is running.")

            if !configuration.skipBuild {
                logger.warn("The '\(option)' option implies '--skip-build', specify it to silence this warning.")
                configuration.skipBuild = true
            }
        }

        if let warning = Self.ignoredCleanBuildWarning(configuration) {
            logger.warn(warning)
        }

        let driver = try setup(project)

        // Output configuration after project setup as the driver may alter it.
        if configuration.verbose {
            let configYaml = try configuration.asYaml()
            logger.debug("[configuration:begin]\n\(configYaml.trimmed)\n[configuration:end]")
        }

        try build(driver)
        let indexPlan = try index(driver)
        try analyze()
        explain()
        let results = buildResults()
        let systemModules = results.compactMapSet { result in
            result.unusedImport.flatMap { graph.isSystemModuleIndexed($0.module) ? $0.module : nil }
        }
        return Output(
            results: results,
            unprefixedRuntimeLocalizedStringKeyLocations: graph.unprefixedRuntimeLocalizedStringKeyLocations,
            driver: driver,
            projectModuleSources: try driver.projectModuleSources(),
            systemModules: systemModules,
            scratchPaths: indexPlan.buildDirectories.sorted { $0.string < $1.string }
        )
    }

    /// `--clean-build` cleans the build periphery runs: it has no effect when the build is skipped, explicitly or as
    /// implied by `--index-store-path` and `--derived-data-path`.
    static func ignoredCleanBuildWarning(_ configuration: Configuration) -> String? {
        guard configuration.cleanBuild, configuration.skipBuild else { return nil }

        let reason = if !configuration.derivedDataPath.isEmpty {
            "'--derived-data-path' skips the build"
        } else if !configuration.indexStorePath.isEmpty {
            "'--index-store-path' skips the build"
        } else {
            "'--skip-build' is set"
        }
        return "The '--clean-build' option has no effect as \(reason): rebuild the index store yourself to start from an empty one."
    }

    /// `every_variant` is a 4.0 preview; the preview's own line announces it when the preview filled it.
    static func everyVariantPreviewNotice(_ configuration: Configuration) -> String? {
        guard configuration.everyVariant, !PreviewDefaults.everyVariantComesFromThePreview(configuration) else { return nil }

        return "every_variant is a 4.0 preview: results and options may change"
    }

    /// The options that `every_variant` ignores or makes redundant.
    static func everyVariantWarnings(_ configuration: Configuration) -> [String] {
        guard configuration.everyVariant else { return [] }

        var warnings: [String] = []
        if !configuration.indexStorePath.isEmpty || !configuration.derivedDataPath.isEmpty {
            warnings.append("every_variant is ignored: the given index stores are scanned as they are")
        }
        if !configuration.disablePlatformConditionalRetention, !PreviewDefaults.everyVariantComesFromThePreview(configuration) {
            warnings.append("platform conditional retention is redundant with every_variant and will be replaced in 4.0")
        }
        return warnings
    }

    // MARK: - Private

    private func setup(_ project: Project) throws -> ProjectDriver {
        let driverSetupInterval = logger.beginInterval("driver:setup")
        let driver = try project.driver()
        logger.endInterval(driverSetupInterval)
        return driver
    }

    private func build(_ driver: ProjectDriver) throws {
        let driverBuildInterval = logger.beginInterval("driver:build")
        try driver.build()
        logger.endInterval(driverBuildInterval)
    }

    private func index(_ driver: ProjectDriver) throws -> IndexPlan {
        let indexInterval = logger.beginInterval("index")

        if configuration.outputFormat.supportsAuxiliaryOutput {
            let asterisk = logger.colorize("*", .boldGreen)
            logger.info("\(asterisk) Indexing...")
        }

        let indexLogger = logger.contextualized(with: "index")
        let plan = try driver.plan(logger: indexLogger)
        let graphMutex = SourceGraphMutex(graph: graph)
        let pipeline = IndexPipeline(plan: plan, graph: graphMutex, logger: indexLogger, configuration: configuration, swiftVersion: swiftVersion)
        try pipeline.perform()
        logger.endInterval(indexInterval)
        return plan
    }

    private func analyze() throws {
        let analyzeInterval = logger.beginInterval("analyze")

        if configuration.outputFormat.supportsAuxiliaryOutput {
            let asterisk = logger.colorize("*", .boldGreen)
            logger.info("\(asterisk) Analyzing...")
        }

        try SourceGraphMutatorRunner(
            graph: graph,
            logger: logger,
            configuration: configuration,
            swiftVersion: swiftVersion
        ).perform()
        logger.endInterval(analyzeInterval)
    }

    /// Prints the explanations asked with `--explain`, before the results.
    private func explain() {
        guard !configuration.explain.isEmpty else { return }

        let explanation = DeclarationExplainer(graph: graph, configuration: configuration).explain(configuration.explain)
        logger.info("", canQuiet: false)
        logger.info(explanation, canQuiet: false)
    }

    private func buildResults() -> [ScanResult] {
        let resultInterval = logger.beginInterval("result:build")
        let results = ScanResultBuilder.build(for: graph, configuration: configuration)
        logger.endInterval(resultInterval)
        return results
    }
}
