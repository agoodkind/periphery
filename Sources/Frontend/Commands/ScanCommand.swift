import ArgumentParser
import Configuration
import CStdio
import Foundation
import Logger
import PeripheryKit
import Shared
import SourceGraph
import SystemPackage

/// The arguments of the scan command, which `fix` takes too. `fix` cannot take the scan command itself as an option
/// group: ArgumentParser would then name both commands in its usage errors, 'periphery scan fix --help'.
struct ScanArguments: ParsableArguments {
    @Argument(help: "Arguments following '--' will be passed to the underlying build tool, which is either 'swift build' or 'xcodebuild' depending on your project")
    var buildArguments: [String] = defaultConfiguration.$buildArguments.defaultValue

    @OptionGroup(title: "Project")
    var projectOptions: ProjectOptions

    @OptionGroup(title: "Build")
    var buildOptions: BuildOptions

    @OptionGroup(title: "Analysis")
    var analysisOptions: AnalysisOptions

    @OptionGroup(title: "Retention")
    var retentionOptions: RetentionOptions

    @OptionGroup(title: "Results")
    var resultsOptions: ResultsOptions

    @OptionGroup(title: "Baseline")
    var baselineOptions: BaselineOptions

    @OptionGroup(title: "Localized strings")
    var localizedStringOptions: LocalizedStringOptions

    @OptionGroup(title: "Miscellaneous")
    var miscellaneousOptions: MiscellaneousOptions

    func validate() throws {
        // Selected before anything can fail, the configuration file included: only the option applies to its failure.
        if let exitCodes = resultsOptions.exitCodes {
            ExitCodes.selected = exitCodes
        } else if miscellaneousOptions.preview == .v4 {
            ExitCodes.selected = .v2
        }

        if let maxResults = resultsOptions.maxResults, maxResults < 1 {
            throw ValidationError("'--max-results' must be at least 1")
        }
    }
}

struct ScanCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "scan",
        abstract: "Scan for unused code"
    )

    @OptionGroup
    var arguments: ScanArguments

    init() {}

    init(arguments: ScanArguments) {
        self.arguments = arguments
    }

    var buildArguments: [String] {
        arguments.buildArguments
    }

    var projectOptions: ProjectOptions {
        arguments.projectOptions
    }

    var buildOptions: BuildOptions {
        arguments.buildOptions
    }

    var analysisOptions: AnalysisOptions {
        arguments.analysisOptions
    }

    var retentionOptions: RetentionOptions {
        arguments.retentionOptions
    }

    var resultsOptions: ResultsOptions {
        arguments.resultsOptions
    }

    var baselineOptions: BaselineOptions {
        arguments.baselineOptions
    }

    var localizedStringOptions: LocalizedStringOptions {
        arguments.localizedStringOptions
    }

    var miscellaneousOptions: MiscellaneousOptions {
        arguments.miscellaneousOptions
    }

    /// Applies the options given on the command line to a configuration that holds the values of the configuration file.
    func apply(to configuration: Configuration) {
        configuration.apply(\.$project, projectOptions.project)
        configuration.apply(\.$preview, miscellaneousOptions.preview)
        configuration.apply(\.$schemes, given(projectOptions.schemes))
        configuration.apply(\.$indexExclude, given(buildOptions.indexExclude))
        configuration.apply(\.$reportExclude, given(resultsOptions.reportExclude).map { $0.map { .pattern($0) } })
        configuration.apply(\.$reportInclude, given(resultsOptions.reportInclude))
        configuration.apply(\.$outputFormat, resultsOptions.format)
        configuration.apply(\.$retainFiles, given(retentionOptions.retainFiles))
        configuration.apply(\.$retainPublic, retentionOptions.retainPublic)
        configuration.apply(\.$retainPublicModules, given(retentionOptions.retainPublicModules) ?? (retentionOptions.retainPublic == false ? [] : nil))
        configuration.apply(\.$noRetainSPI, given(retentionOptions.noRetainSPI))
        configuration.apply(\.$retainAssignOnlyProperties, retentionOptions.retainAssignOnlyProperties)
        configuration.apply(\.$retainAssignOnlyPropertyTypes, given(retentionOptions.retainAssignOnlyPropertyTypes))
        configuration.apply(\.$enableUnassignedOptionalAnalysis, analysisOptions.enableUnassignedOptionalAnalysis)
        configuration.apply(\.$retainObjcAccessible, retentionOptions.retainObjcAccessible)
        configuration.apply(\.$retainJsAccessible, retentionOptions.retainJsAccessible)
        configuration.apply(\.$retainObjcAnnotated, retentionOptions.retainObjcAnnotated)
        configuration.apply(\.$retainUnusedProtocolFuncParams, retentionOptions.retainUnusedProtocolFuncParams)
        configuration.apply(\.$retainUnusedParametersWithoutDefault, retentionOptions.retainUnusedParametersWithoutDefault)
        configuration.apply(\.$retainSwiftUIPreviews, retentionOptions.retainSwiftUIPreviews)
        configuration.apply(\.$disableRedundantPublicAnalysis, analysisOptions.disableRedundantPublicAnalysis)
        configuration.apply(\.$enableRedundantPublicMembers, analysisOptions.enableRedundantPublicMembers)
        configuration.apply(\.$enableOpenFinalAnalysis, analysisOptions.enableOpenFinalAnalysis)
        configuration.apply(\.$enableEmptyExtensionAnalysis, analysisOptions.enableEmptyExtensionAnalysis)
        configuration.apply(\.$enableRedundantAccessLevelAnalysis, analysisOptions.enableRedundantAccessLevelAnalysis)
        configuration.apply(\.$reportUnusedTypeParameters, analysisOptions.reportUnusedTypeParameters)
        configuration.apply(\.$reportTestOnly, analysisOptions.reportTestOnly)
        configuration.apply(\.$disablePlatformConditionalRetention, analysisOptions.disablePlatformConditionalRetention)
        configuration.apply(\.$disableUnusedImportAnalysis, analysisOptions.disableUnusedImportAnalysis)
        configuration.apply(\.$enableUnusedSystemImports, analysisOptions.enableUnusedSystemImports)
        configuration.apply(\.$superfluousIgnoreComments, analysisOptions.superfluousIgnoreComments)
        configuration.apply(\.$disableUnusedLocalizedStringAnalysis, localizedStringOptions.disableUnusedLocalizedStringAnalysis)
        configuration.apply(\.$localizedStringCatalogExclude, given(localizedStringOptions.localizedStringCatalogExclude))
        configuration.apply(\.$localizedStringKeyPatterns, given(localizedStringOptions.localizedStringKeyPatterns))
        configuration.apply(\.$localizedStringKeyLiteralMatch, localizedStringOptions.localizedStringKeyLiteralMatch)
        configuration.apply(\.$retainRuntimeLocalizedKeys, localizedStringOptions.retainRuntimeLocalizedKeys)
        configuration.apply(\.$retainUnusedImportedModules, given(retentionOptions.retainUnusedImportedModules))
        configuration.apply(\.$externalEncodableProtocols, given(retentionOptions.externalEncodableProtocols))
        configuration.apply(\.$externalCodableProtocols, given(retentionOptions.externalCodableProtocols))
        configuration.apply(\.$externalTestCaseClasses, given(retentionOptions.externalTestCaseClasses))
        configuration.apply(\.$verbose, miscellaneousOptions.verbose)
        configuration.apply(\.$quiet, miscellaneousOptions.quiet)
        configuration.apply(\.$color, miscellaneousOptions.noColor ? .never : miscellaneousOptions.color)
        configuration.apply(\.$disableUpdateCheck, miscellaneousOptions.disableUpdateCheck)
        configuration.apply(\.$strict, resultsOptions.strict)
        configuration.apply(\.$exitCodes, resultsOptions.exitCodes)
        configuration.apply(\.$indexStorePath, given(buildOptions.indexStorePath))
        configuration.apply(\.$derivedDataPath, given(buildOptions.derivedDataPath))
        configuration.apply(\.$skipBuild, buildOptions.skipBuild)
        configuration.apply(\.$excludeTests, buildOptions.excludeTests)
        configuration.apply(\.$excludeTargets, given(buildOptions.excludeTargets))
        configuration.apply(\.$skipSchemesValidation, buildOptions.skipSchemesValidation)
        configuration.apply(\.$cleanBuild, buildOptions.cleanBuild)
        configuration.apply(\.$strictIndex, buildOptions.strictIndex)
        configuration.apply(\.$strictIndexCoverage, buildOptions.strictIndexCoverage)
        configuration.apply(\.$everyVariant, buildOptions.everyVariant)
        configuration.apply(\.$variantPlatforms, given(buildOptions.variantPlatforms))
        configuration.apply(\.$variantConfigurations, given(buildOptions.variantConfigurations))
        configuration.apply(\.$variantConditions, given(buildOptions.variantConditions))
        configuration.apply(\.$variantTriples, given(buildOptions.variantTriples))
        configuration.apply(\.$indexBuiltFrom, buildOptions.indexBuiltFrom)
        configuration.apply(\.$cacheMaxAgeDays, buildOptions.cacheMaxAgeDays)
        configuration.apply(\.$cacheMaxSizeGB, buildOptions.cacheMaxSizeGb)
        configuration.apply(\.$buildArguments, given(buildArguments))
        configuration.apply(\.$relativeResults, resultsOptions.relativeResults)
        configuration.apply(\.$relativeResultsBase, resultsOptions.relativeTo)
        configuration.apply(\.$changedSince, resultsOptions.changedSince)
        configuration.apply(\.$changedLines, resultsOptions.changedLines)
        configuration.apply(\.$retainCodableProperties, retentionOptions.retainCodableProperties)
        configuration.apply(\.$retainEncodableProperties, retentionOptions.retainEncodableProperties)
        configuration.apply(\.$retainEquatableProperties, retentionOptions.retainEquatableProperties)
        configuration.apply(\.$retainHashableProperties, retentionOptions.retainHashableProperties)
        configuration.apply(\.$jsonPackageManifestPath, projectOptions.jsonPackageManifestPath)
        configuration.apply(\.$includeLocalPackages, given(projectOptions.includeLocalPackages))
        configuration.apply(\.$baseline, baselineOptions.baseline)
        configuration.apply(\.$writeBaseline, baselineOptions.writeBaseline)
        configuration.apply(\.$pruneBaseline, baselineOptions.pruneBaseline)
        configuration.apply(\.$strictBaseline, baselineOptions.strictBaseline)
        configuration.apply(\.$baselineFormat, baselineOptions.baselineFormat)
        configuration.apply(\.$writeResults, resultsOptions.writeResults)
        configuration.apply(\.$skipStdoutResults, resultsOptions.skipStdoutResults)
        configuration.apply(\.$genericProjectConfig, projectOptions.genericProjectConfig)
        configuration.apply(\.$bazel, projectOptions.bazel)
        configuration.apply(\.$bazelFilter, projectOptions.bazelFilter)
        configuration.apply(\.$bazelQuery, projectOptions.bazelQuery)
        configuration.apply(\.$bazelIndexStore, projectOptions.bazelIndexStore)
        configuration.apply(\.$bazelCheckVisibility, projectOptions.bazelCheckVisibility)
        configuration.apply(\.$retainSynthesizedUses, retentionOptions.retainSynthesizedUses)
        configuration.apply(\.$retainAttributes, given(retentionOptions.retainAttributes))
        configuration.apply(\.$detectUnusedAssetCatalogColors, analysisOptions.detectUnusedAssetCatalogColors)
        configuration.apply(\.$detectUnusedAssetCatalogImages, analysisOptions.detectUnusedAssetCatalogImages)
        configuration.apply(\.$detectUnusedMetalFunctions, analysisOptions.detectUnusedMetalFunctions)
    }

    /// Applies `--enable-rule` and `--disable-rule`, after the other options: a rule given there wins over the key
    /// that turns it on or off, whether in the configuration file or on the command line.
    func applyRules(to configuration: Configuration) throws {
        try configuration.applyRuleOptions(enabling: analysisOptions.enabledRules, disabling: analysisOptions.disabledRules)
    }

    /// What a command needs to run the scan: the configuration, validated, and the project to scan.
    struct PreparedScan {
        let configuration: Configuration
        let logger: Logger
        let shell: ShellImpl
        let swiftVersion: SwiftVersion
        let project: Project
        let baseline: Baseline?
    }

    /// Loads and validates the configuration, then identifies the project; nothing is built yet.
    /// - Parameter messagesToStderr: Sends progress and debug messages to stderr whatever the output format.
    func prepareScan(messagesToStderr: Bool = false) throws -> PreparedScan {
        let projectRoot = try changeToProjectRoot()
        let (configuration, configurationWarnings, previewDefaults) = try loadConfiguration(projectRoot: projectRoot)
        let logger = Logger(configuration: configuration, messagesToStderr: messagesToStderr)
        if let notice = PreviewDefaults.notice(for: configuration, applied: previewDefaults) {
            // The settings the preview changed alter the scan and its exit statuses: announced even with --quiet.
            fputs(notice + "\n", periphery_stderr())
        }
        let baseline = try validate(configuration, logger: logger)

        // A misspelt key or an invalid value changes what the scan does: it is reported even with --quiet.
        configurationWarnings.forEach { logger.warn($0, canQuiet: false) }
        ScanPreflight.applyOutputFormatRequirements(to: configuration, logger: logger)
        ScanPreflight.ignoredOptionWarnings(of: configuration).forEach { logger.warn($0) }
        // The format 1 still works: a suggestion, which --quiet silences.
        if let warning = ScanPreflight.format1Warning(of: configuration) {
            logger.warn(warning)
        }
        // Deprecations are announced before 4.0 removes them, so even with --quiet.
        ScanPreflight.deprecationWarnings(of: configuration, noColor: miscellaneousOptions.noColor).forEach { logger.warn($0, canQuiet: false) }
        logger.contextualized(with: "version").debug(PeripheryVersion)
        let shell = makeShell(logger: logger)
        let swiftVersion = try SwiftVersion(shell: shell)
        logger.debug(swiftVersion.fullVersion)
        try swiftVersion.validateVersion()

        let project = try makeProject(configuration: configuration, shell: shell, logger: logger)
        PreviewDefaults.applyPlatformConditionalRetention(to: configuration, projectKind: project.kind)
        if let warning = PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: project.kind) {
            logger.warn(warning, canQuiet: false)
        }
        return PreparedScan(configuration: configuration, logger: logger, shell: shell, swiftVersion: swiftVersion, project: project, baseline: baseline)
    }

    func run() throws {
        let prepared = try prepareScan()
        let configuration = prepared.configuration
        let logger = prepared.logger

        if configuration.printCommands {
            let driver = try prepared.project.driver()
            try logger.output(BuildPlanReport.render(BuildPlanReport.plan(of: driver, configuration: configuration), configuration: configuration))
            return
        }

        let updateChecker = UpdateChecker(logger: logger, configuration: configuration)
        updateChecker.run()

        let scanOutput = try Scan(
            configuration: configuration,
            logger: logger,
            swiftVersion: prepared.swiftVersion
        ).perform(project: prepared.project)

        let interval = logger.beginInterval("result:output")

        let outputFilter = OutputDeclarationFilter(configuration: configuration, logger: logger)
        let filteredResults = try outputFilter.filter(scanOutput.results, with: prepared.baseline)
        try writeBaselines(configuration: configuration, outputFilter: outputFilter, filteredResults: filteredResults, baseline: prepared.baseline, logger: logger)

        let reportedResults = try ChangedSinceFilter(configuration: configuration, logger: logger).filter(filteredResults)
        try outputResults(reportedResults, configuration: configuration, logger: logger)

        logger.endInterval(interval)

        updateChecker.notifyIfAvailable()

        try checkExitStatus(reportedResultCount: reportedResults.count, staleEntryCount: outputFilter.staleBaselineEntries.count, configuration: configuration)
    }

    private var bazelScanArguments: [String] {
        let paths = [
            ("--write-results", resultsOptions.writeResults),
            ("--write-baseline", baselineOptions.writeBaseline),
            ("--baseline", baselineOptions.baseline),
        ]
        return paths.flatMap { name, path in path.map { [name, $0.string] } ?? [] }
            + resultsOptions.explain.flatMap { ["--explain", $0] }
    }

    private func changeToProjectRoot() throws -> FilePath {
        try Self.changeToProjectRoot(projectOptions.projectRoot)
    }

    /// Changes to the project root and returns it absolute and resolved: a relative root means nothing once the working
    /// directory has changed, and a link must give the same paths as the real directory.
    static func changeToProjectRoot(_ projectRoot: FilePath?) throws -> FilePath {
        // `bazel run` sets this variable to the workspace, and starts the tool in its runfiles directory.
        let bazelWorkspace = ProcessInfo.processInfo.environment["BUILD_WORKSPACE_DIRECTORY"].map { FilePath($0) }
        let projectRoot = projectRoot ?? bazelWorkspace ?? FilePath(FileManager.default.currentDirectoryPath)
        if !FileManager.default.changeCurrentDirectoryPath(projectRoot.string) {
            throw PeripheryError.changeCurrentDirectoryFailed(projectRoot)
        }
        return FilePath(RealPath.resolve(FileManager.default.currentDirectoryPath))
    }

    private func loadConfiguration(projectRoot: FilePath) throws -> (Configuration, [String], [PreviewDefault]) {
        let configuration = Configuration()
        var configurationWarnings: [String] = []

        if !projectOptions.setup {
            do {
                try configuration.load(from: projectOptions.config) { configurationWarnings.append($0) }
            } catch let PeripheryError.invalidConfigurationFile(problems) {
                // A `version: 2` file with problems still gives the status contract when its own value is valid; the
                // option wins. Nothing is built.
                if resultsOptions.exitCodes == nil {
                    configuration.apply(\.$preview, miscellaneousOptions.preview)
                    ExitCodes.selected = PreviewDefaults.exitCodes(of: configuration)
                }
                throw PeripheryError.invalidConfigurationFile(problems: problems)
            }
        }

        configuration.guidedSetup = projectOptions.setup
        configuration.explain = resultsOptions.explain
        configuration.printCommands = buildOptions.printCommands
        configuration.bazelScanArguments = bazelScanArguments
        configuration.projectRoot = projectRoot
        apply(to: configuration)
        let previewDefaults = PreviewDefaults.apply(to: configuration, projectKind: PreviewDefaults.projectKind(of: configuration))
        ExitCodes.selected = configuration.exitCodes
        try PreviewDefaults.rejectRemovedOptions(of: configuration, noColor: miscellaneousOptions.noColor)
        try applyRules(to: configuration)
        return (configuration, configurationWarnings, previewDefaults)
    }

    private func validate(_ configuration: Configuration, logger: Logger) throws -> Baseline? {
        try Self.validateOptionCombinations(of: configuration)
        configuration.buildFilenameMatchers(debug: logger.debug)
        _ = try ReportExcludeRule.resolve(configuration)
        _ = try AttributeRetentionRule.resolve(configuration)
        return try ScanPreflight.validatePaths(of: configuration)
    }

    /// The settings that only make sense together, checked by the scan and by `config check`.
    static func validateOptionCombinations(of configuration: Configuration) throws {
        if configuration.cacheMaxAgeDays < 0 {
            throw PeripheryError.usageError("The 'cache_max_age_days' setting must be 0 or more.")
        }
        if configuration.cacheMaxSizeGB < 0 {
            throw PeripheryError.usageError("The 'cache_max_size_gb' setting must be 0 or more.")
        }

        if configuration.skipStdoutResults, configuration.writeResults == nil {
            throw PeripheryError.usageError("The '--skip-stdout-results' option requires '--write-results', otherwise the results would not be output anywhere.")
        }

        if configuration.changedLines, configuration.changedSince == nil {
            throw PeripheryError.usageError("The '--changed-lines' option requires '--changed-since', otherwise there is nothing to compare the lines with.")
        }
    }

    private func makeShell(logger: Logger) -> ShellImpl {
        ShellImpl(logger: logger) {
            logger.warn(
                "Termination can result in a corrupt index. Try the '--clean-build' flag if you get erroneous results such as false-positives and incorrect source file locations.",
                newlinePrefix: true // Print a newline after ^C
            )
        }
    }

    private func makeProject(configuration: Configuration, shell: ShellImpl, logger: Logger) throws -> Project {
        if configuration.guidedSetup {
            try GuidedSetup(configuration: configuration, shell: shell, logger: logger).perform()
        } else {
            try Project(configuration: configuration, shell: shell, logger: logger)
        }
    }

    private func writeBaselines(configuration: Configuration, outputFilter: OutputDeclarationFilter, filteredResults: [ScanResult], baseline: Baseline?, logger: Logger) throws {
        if configuration.pruneBaseline, let baselinePath = OutputPath(configuration.baseline, option: baselineOptions.baseline) {
            let pruned = Baseline.pruned(keeping: outputFilter.baselineMatchedResults, format: baseline?.format ?? .default, projectRoot: configuration.projectRoot)
            try Self.writeBaseline(pruned, to: baselinePath.path, configuredIn: baselinePath.configuredIn(configuration.projectRoot))
            logger.info("Pruned \(outputFilter.staleBaselineEntries.count) stale entries from \(baselinePath.path.string)")
        }

        if let baselinePath = OutputPath(configuration.writeBaseline, option: baselineOptions.writeBaseline) {
            let written = Baseline.written(from: filteredResults, union: baseline, format: configuration.baselineFormat, projectRoot: configuration.projectRoot)
            try Self.writeBaseline(written, to: baselinePath.path, configuredIn: baselinePath.configuredIn(configuration.projectRoot))

            if let baseline, baseline.format != configuration.baselineFormat {
                logger.info("The baseline is in version \(baseline.version): '--write-baseline' keeps it in version \(written.version). Run 'periphery baseline migrate' to convert it to version 3.")
            }
        }
    }

    private func outputResults(_ reportedResults: [ScanResult], configuration: Configuration, logger: Logger) throws {
        let outputFormat = configuration.outputFormat
        let formatter = outputFormat.formatter.init(configuration: configuration, logger: logger)
        if let agentFormatter = formatter as? AgentFormatter {
            agentFormatter.maxResults = resultsOptions.maxResults
        } else if resultsOptions.maxResults != nil {
            logger.warn("'--max-results' only applies to '--format agent'; it is ignored with '--format \(outputFormat.rawValue)'.")
        }
        let colored = outputFormat.supportsColoredOutput && logger.isColoredOutputEnabled

        let formattedOutput = try formatter.format(reportedResults, colored: colored)

        if let output = formattedOutput, Self.shouldPrintToStdout(
            configuration: configuration,
            resultCount: reportedResults.count,
            stdoutRequested: resultsOptions.skipStdoutResults == false
        ) {
            if outputFormat.supportsAuxiliaryOutput {
                logger.info("", canQuiet: true)
            }

            logger.output(output)
        }

        if let resultsPath = OutputPath(configuration.writeResults, option: resultsOptions.writeResults) {
            let output: String = if colored {
                // The formatted output contains ANSI escape codes, so we need to re-format
                // with coloring disabled.
                try formatter.format(reportedResults, colored: false) ?? ""
            } else {
                formattedOutput ?? ""
            }

            // A path from the configuration file is project content, which a link must not lead out of the project.
            if resultsPath.isFromConfigurationFile {
                try OutputFile.writeConfigured(Data(output.utf8), to: resultsPath.path, projectRoot: configuration.projectRoot)
            } else {
                try OutputFile.write(Data(output.utf8), to: resultsPath.path)
            }
        }
    }

    private func checkExitStatus(reportedResultCount: Int, staleEntryCount: Int, configuration: Configuration) throws {
        if reportedResultCount > 0, configuration.strict {
            throw PeripheryError.foundIssues(count: reportedResultCount)
        }

        if let failure = Self.staleBaselineFailure(configuration: configuration, staleEntryCount: staleEntryCount) {
            throw failure
        }
    }

    /// With `--quiet`, stdout stays empty when there is nothing to report, and the report goes to
    /// the `--write-results` file only. An explicit `--no-skip-stdout-results` on the command line (`stdoutRequested`)
    /// overrides `--quiet`: the report, empty or not, is printed to stdout, and also written to `--write-results`.
    static func shouldPrintToStdout(configuration: Configuration, resultCount: Int, stdoutRequested: Bool = false) -> Bool {
        if configuration.skipStdoutResults {
            return false
        }
        if stdoutRequested {
            return true
        }
        if configuration.quiet, configuration.writeResults != nil || resultCount == 0 {
            return false
        }
        return true
    }

    /// The error that ends the scan with a non-zero status when `--strict-baseline` finds stale entries; none when
    /// `--prune-baseline` has just removed them.
    static func staleBaselineFailure(configuration: Configuration, staleEntryCount: Int) -> PeripheryError? {
        guard configuration.strictBaseline, !configuration.pruneBaseline, staleEntryCount > 0 else { return nil }

        return .staleBaselineEntries(count: staleEntryCount)
    }

    static func writeBaseline(_ baseline: Baseline, to path: FilePath, configuredIn projectRoot: FilePath? = nil) throws {
        try baseline.write(to: path, configuredIn: projectRoot)
    }

    // MARK: - Private

    /// An output path with its origin: the command line, or the configuration file when the option was not passed.
    struct OutputPath {
        let path: FilePath
        let isFromConfigurationFile: Bool

        init?(_ path: FilePath?, option: FilePath?) {
            guard let path else { return nil }

            self.path = path
            isFromConfigurationFile = option == nil
        }

        /// The project root a path from the configuration file must stay in, nil for a command line path.
        func configuredIn(_ projectRoot: FilePath) -> FilePath? {
            isFromConfigurationFile ? projectRoot : nil
        }
    }

    /// The values of a list option, or nil when the option was not passed: ArgumentParser reports an option that is not passed as an empty list.
    private func given<T>(_ values: [T]) -> [T]? {
        values.isEmpty ? nil : values
    }
}

extension OutputFormat: ArgumentParser.ExpressibleByArgument {}
extension ColorOption: ArgumentParser.ExpressibleByArgument {}
extension ExitCodes: ArgumentParser.ExpressibleByArgument {}
extension BaselineFormat: ArgumentParser.ExpressibleByArgument {}

extension FilePath: ArgumentParser.ExpressibleByArgument {
    public init?(argument: String) {
        self.init(argument)
    }
}
