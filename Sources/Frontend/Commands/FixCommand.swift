import ArgumentParser
import Configuration
import FilenameMatcher
import Fix
import Foundation
import Logger
import PeripheryKit
import Shared
import SourceGraph
import SystemPackage

struct FixCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fix",
        abstract: "Scan, then remove the unused String Catalog keys: print a unified diff, or write the catalogs with --apply",
        usage: "periphery fix [<options>] [-- <build-arguments> ...]",
        discussion: """
        Takes every option of the scan command and removes exactly the unused localized string keys that the scan reports, \
        after the baseline, report_exclude, report_include and the comment commands. Only the catalogs that git tracks without \
        uncommitted changes are written, unless '--allow-dirty' is given. A key used only by code that the scan leaves out \
        would be removed, so a partial scan and keys built at runtime are refused.
        """
    )

    @OptionGroup(title: "Fix")
    var fixOptions: FixOptions

    @OptionGroup
    var scan: ScanArguments

    func validate() throws {
        if scan.projectOptions.setup {
            throw ValidationError("'--setup' cannot be used with 'fix', run 'scan --setup' first")
        }
        if scan.baselineOptions.writeBaseline != nil || scan.baselineOptions.pruneBaseline == true {
            throw ValidationError("'fix' does not write baselines, run 'scan' for '--write-baseline' and '--prune-baseline'")
        }
        if scan.resultsOptions.writeResults != nil {
            throw ValidationError("'fix' does not write results, run 'scan' for '--write-results'")
        }
        let kinds = try fixOptions.kinds()
        if kinds.contains(.imports), fixOptions.allowDirty {
            throw ValidationError("'--allow-dirty' cannot be used with '--kind imports': an import is only removed from a file git tracks without uncommitted changes, so that git can restore it. Commit or stash the changes first.")
        }
    }

    func run() throws {
        let prepared = try ScanCommand(arguments: scan).prepareScan(messagesToStderr: true)
        let configuration = prepared.configuration
        let logger = prepared.logger
        let kinds = try fixOptions.kinds()
        try Self.validateScope(of: configuration, projectKind: prepared.project.kind, allowPartialScan: fixOptions.allowPartialScan, kinds: kinds)
        if kinds.contains(.imports) {
            logger.info(Self.importsPreviewNotice)
        }

        // Recorded before the scan reads any catalog: a catalog modified since may not match the results.
        let scanStartedAt = Date()
        let output = try Scan(configuration: configuration, logger: logger, swiftVersion: prepared.swiftVersion)
            .perform(project: prepared.project)
        let filtered = try OutputDeclarationFilter(configuration: configuration, logger: logger)
            .filter(output.results, with: prepared.baseline)
        let reported = try ChangedSinceFilter(configuration: configuration, logger: logger)
            .filter(filtered)

        let includeMatchers = configuration.buildFilenameMatchers(with: fixOptions.includes)
        guard kinds == [.keys] else {
            try fix(kinds, of: reported, output: output, includeMatchers: includeMatchers, configuration: configuration, logger: logger, scanStartedAt: scanStartedAt)
            return
        }

        let keysByCatalog = FixPlanner.unusedCatalogKeys(in: reported).filter { catalog, _ in
            includeMatchers.isEmpty || includeMatchers.anyMatch(filename: catalog.string)
        }
        let runtimeKeysRefusal = Self.runtimeKeysRefusal(output.unprefixedRuntimeLocalizedStringKeyLocations, configuration: configuration)
        if let runtimeKeysRefusal, !keysByCatalog.isEmpty, !fixOptions.allowRuntimeKeys {
            if fixOptions.apply {
                throw PeripheryError.usageError(runtimeKeysRefusal)
            }
            logger.warn(runtimeKeysRefusal)
        }

        let root = FilePath.current
        let workingTree: WorkingTreeState = try fixOptions.allowDirty ? .ignored : GitWorkingTree.state(at: root)
        let plan = FixPlanner(projectRoot: root, workingTree: workingTree, scanStartedAt: scanStartedAt).plan(keysByCatalog)

        if fixOptions.apply {
            try FixWriter.apply(plan)
        } else {
            let diff = plan.diff(relativeTo: root)
            if !diff.isEmpty {
                logger.output(String(diff.dropLast()))
            }
        }
        logger.info(plan.summary(relativeTo: root, applying: fixOptions.apply))
    }

    static let importsPreviewNotice = "fix --kind imports is a 4.0 preview: its rules and options may change"

    /// Fixes several kinds, or imports only, in one plan; imports are verified by building the project again.
    private func fix(
        _ kinds: Set<FixKind>,
        of reported: [ScanResult],
        output: Scan.Output,
        includeMatchers: [FilenameMatcher],
        configuration: Configuration,
        logger: Logger,
        scanStartedAt: Date
    ) throws {
        let results = includeMatchers.isEmpty ? reported : reported.filter { result in
            if let unused = result.unusedLocalizedStringKey {
                return includeMatchers.anyMatch(filename: unused.catalog.string)
            }
            if let unused = result.unusedImport {
                return includeMatchers.anyMatch(filename: unused.file.string)
            }
            return true
        }
        if kinds.contains(.keys), !FixPlanner.unusedCatalogKeys(in: results).isEmpty, !fixOptions.allowRuntimeKeys,
           let runtimeKeysRefusal = Self.runtimeKeysRefusal(output.unprefixedRuntimeLocalizedStringKeyLocations, configuration: configuration)
        {
            if fixOptions.apply {
                throw PeripheryError.usageError(runtimeKeysRefusal)
            }
            logger.warn(runtimeKeysRefusal)
        }

        let root = FilePath.current
        let gitState = try GitWorkingTree.state(at: root)
        let workingTree: WorkingTreeState = fixOptions.allowDirty ? .ignored : gitState
        let plan = FixPlanner(projectRoot: root, workingTree: workingTree, scanStartedAt: scanStartedAt, gitState: gitState).plan(
            results,
            kinds: kinds,
            projectModules: Set(output.projectModuleSources.keys),
            systemModules: output.systemModules,
            scratchPaths: output.scratchPaths,
            targetSources: output.projectModuleSources
        )

        if fixOptions.apply {
            if kinds.contains(.imports), !plan.changes.isEmpty {
                try FixWriter.apply(plan) {
                    try Self.explainingFailedRebuild(relativeTo: root, announce: { logger.info($0) }, build: { try output.driver.verifyBuild(buildTests: Self.verificationBuildsTests) })
                }
            } else {
                try FixWriter.apply(plan)
            }
        } else {
            let diff = plan.diff(relativeTo: root)
            if !diff.isEmpty {
                logger.output(String(diff.dropLast()))
            }
        }
        logger.info(plan.summary(relativeTo: root, applying: fixOptions.apply))
    }

    static let verificationBuildNotice = "Building the project again to verify the fix..."

    /// Announces and runs the verification build; a failure lists the files with errors and how to narrow the fix.
    static func explainingFailedRebuild(relativeTo root: FilePath, announce: (String) -> Void, build: () throws -> Void) throws {
        announce(verificationBuildNotice)
        do {
            try build()
        } catch let PeripheryError.verificationBuildFailed(cmd, logTail) {
            throw FailedRebuild(cmd: cmd, logTail: logTail, relativeTo: root)
        }
    }

    /// The verification build compiles the tests too, without running them: a removed import may be needed by a test
    /// through `@testable`.
    static let verificationBuildsTests = true

    /// Refuses a scan that cannot tell which results of the kinds are unused: a key is only unused if every code that
    /// may use it was scanned, and an import if every variant of the project was built, and built again after the fix.
    static func validateScope(of configuration: Configuration, projectKind: ProjectKind, allowPartialScan: Bool, kinds: Set<FixKind> = [.keys]) throws {
        if kinds.contains(.keys) {
            if configuration.disableUnusedLocalizedStringAnalysis {
                throw PeripheryError.usageError("'fix' removes the unused String Catalog keys, but the unused localized string analysis is disabled (disable_unused_localized_string_analysis). Enable it to fix the catalogs.")
            }
            if !allowPartialScan, let partialScan = PartialScan(of: projectKind, configuration: configuration) {
                throw PeripheryError.usageError(partialScan.refusal(for: .keys))
            }
        }
        if kinds.contains(.imports), let refusal = importsRefusal(of: configuration, projectKind: projectKind) {
            throw PeripheryError.usageError(refusal)
        }
    }

    /// Why imports cannot be fixed after this scan, whatever `--allow-partial-scan` says; nil when they can.
    static func importsRefusal(of configuration: Configuration, projectKind: ProjectKind) -> String? {
        switch projectKind {
        case .xcode:
            return PartialScan.xcodeProject.refusal(for: .imports)
        case .generic:
            return "'fix --kind imports' builds the project again to verify the fix, which a generic project cannot do: fix the imports of a Swift package."
        case .bazel:
            return "'fix --kind imports' does not support Bazel projects: fix the imports of a Swift package."
        case .spm:
            break
        }
        if configuration.disableUnusedImportAnalysis {
            return "'fix --kind imports' removes the unused imports, but the unused import analysis is disabled (disable_unused_import_analysis). Enable it to fix the imports."
        }
        if !configuration.everyVariant {
            return "'fix --kind imports' needs a scan of every variant, since an import needed by one platform or configuration only is unused for the others. Pass '--every-variant' (every_variant: true)."
        }
        if !configuration.indexStorePath.isEmpty || !configuration.derivedDataPath.isEmpty {
            let option = configuration.derivedDataPath.isEmpty ? "--index-store-path" : "--derived-data-path"
            return "'fix --kind imports' needs a scan of every variant, but '\(option)' scans the given index stores as they are, so every_variant is ignored, and nothing would build the project again to verify the fix. Remove '\(option)'."
        }
        if configuration.skipBuild {
            return "'fix --kind imports' needs the scan to build every variant, and builds them again to verify the fix, but '--skip-build' (skip_build) skips the build. Remove it."
        }
        return nil
    }

    /// Why `--apply` is refused when keys built at runtime without a literal prefix may look up any key, unless
    /// `localized_string_key_patterns` declares them or `retain_runtime_localized_keys` retains them all; nil otherwise.
    static func runtimeKeysRefusal(_ locations: Set<Location>, configuration: Configuration) -> String? {
        guard !locations.isEmpty, !configuration.retainRuntimeLocalizedKeys, configuration.localizedStringKeyPatterns.isEmpty else { return nil }

        let sites = locations.sorted().map { "  \($0)" }.joined(separator: "\n")
        return """
        Localized string keys are built at runtime without a literal prefix, so the keys they look up cannot be known, and '--apply' could remove keys in use:
        \(sites)
        Declare the keys they build with localized_string_key_patterns, set retain_runtime_localized_keys, or pass '--allow-runtime-keys' once you have checked the removed keys.
        """
    }
}

struct FixOptions: ParsableArguments {
    @Flag(help: "Write the changes, to every catalog or to none, instead of printing a unified diff")
    var apply: Bool = false

    @Option(name: .customLong("kind"), help: ArgumentHelp("What to remove: `keys` (String Catalog keys, the default) or `imports` (unused imports, a 4.0 preview, requires `--every-variant`); repeat the option or separate the values with commas. `declarations` is reserved and refused.", valueName: "kind"))
    var kindValues: [String] = []

    @Option(name: .customLong("include"), help: ArgumentHelp("Only fix the files that match the glob, String Catalogs or Swift sources; repeat to give several", valueName: "glob"))
    var includes: [String] = []

    @Flag(help: "Also fix catalogs that have uncommitted changes, or that are not in a git repository")
    var allowDirty: Bool = false

    @Flag(help: "Fix after a scan that leaves code out: an Xcode project (only the listed schemes are built, in the Debug configuration), index_exclude, exclude_tests or exclude_targets. A key used only by the code left out is removed")
    var allowPartialScan: Bool = false

    @Flag(help: "Apply although localized string keys built at runtime without a literal prefix may look up the removed keys")
    var allowRuntimeKeys: Bool = false

    /// The kinds given by `--kind`, `keys` when none is.
    func kinds() throws -> Set<FixKind> {
        let values = kindValues.flatMap { $0.split(separator: ",", omittingEmptySubsequences: false) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard !values.isEmpty else { return [.keys] }

        return try Set(values.map { value in
            if value == "declarations" {
                throw ValidationError("'--kind declarations' is planned for 4.1: 'fix' removes 'keys' and, as a 4.0 preview, 'imports'.")
            }
            guard let kind = FixKind(rawValue: value) else {
                throw ValidationError("Unknown kind '\(value)' for '--kind': use 'keys' or 'imports'.")
            }

            return kind
        })
    }
}

extension FixCommand {
    /// Why a scan may leave out code that uses a String Catalog key.
    enum PartialScan: Equatable {
        case xcodeProject
        /// An option that leaves code out of the index.
        case narrowing(String)

        init?(of projectKind: ProjectKind, configuration: Configuration) {
            if case .xcode = projectKind {
                self = .xcodeProject
            } else if let narrowing = Self.narrowingOption(of: configuration) {
                self = .narrowing(narrowing)
            } else {
                return nil
            }
        }

        /// Why the scan cannot fix the results of `kind`. Only keys accept a partial scan with `--allow-partial-scan`.
        func refusal(for kind: FixKind) -> String {
            if kind == .imports {
                return switch self {
                case .xcodeProject:
                    "'fix --kind imports' does not fix Xcode projects during the 4.0 preview: an Xcode project is only built for the listed schemes, so an import needed by a target or configuration outside them would be removed. Fix the imports of a Swift package."
                case let .narrowing(option):
                    "'fix --kind imports' cannot fix the imports of the code that '\(option)' leaves out of the scan."
                }
            }
            let message = switch self {
            case .xcodeProject:
                "'fix' removes the String Catalog keys that no scanned code uses, but an Xcode project is only built for the listed schemes, in the Debug configuration: a key used only by a target outside these schemes, or by code that another configuration compiles, would be removed. List every scheme that builds code using the catalogs in '--schemes'."
            case let .narrowing(option):
                "'fix' removes the String Catalog keys that no scanned code uses, but '\(option)' leaves code out of the scan: a key used only there would be removed. Remove '\(option)'."
            }
            return message + " Pass '--allow-partial-scan' to accept this."
        }

        /// The first option that leaves code out of the index. `report_exclude` and `report_include` only narrow the
        /// results, so the uses stay.
        private static func narrowingOption(of configuration: Configuration) -> String? {
            if !Set(configuration.indexExclude).subtracting(configuration.$indexExclude.defaultValue).isEmpty {
                return "index_exclude"
            }
            if configuration.excludeTests {
                return "exclude_tests"
            }
            if !configuration.excludeTargets.isEmpty {
                return "exclude_targets"
            }
            return nil
        }
    }
}
