import Configuration
import Foundation
@preconcurrency import IndexStore
import Logger
import Shared
import SourceGraph
import SystemPackage

public struct SourceFileCollector {
    private struct StoreUnits {
        let path: FilePath
        let collected: [(FilePath, FilePath, IndexStore, UnitReader, String, Date?)]
        let unreadable: [String]
        let hasIgnoredUnit: Bool
        /// With `index_built_from`: the main files of the units whose source file no longer exists, and of all units.
        let missing: [FilePath]
        let mainFiles: [FilePath]
        /// The modules of the existing files an `index_exclude` pattern leaves out.
        let indexExcludedModules: Set<String>
    }

    /// The source files to index; the names of the index store units that cannot be read; the modules some files of
    /// which an `index_exclude` pattern leaves out, whose declarations are then partly unknown.
    public typealias Collection = (sourceFiles: [SourceFile: [IndexUnit]], unreadableUnits: [String], indexExcludedModules: Set<String>)

    /// The units `currentUnits` compares: those of a module and platform, and with `every_variant` of an index store.
    private struct UnitGroup: Hashable {
        let unit: IndexCoverage.IndexedUnit
        let store: FilePath?
    }

    private let indexStorePaths: Set<FilePath>
    private let excludedModules: Set<String>
    private let testModules: Set<String>
    private let buildDirectories: Set<FilePath>
    private let localPackages: LocalPackages
    private let storeModules: [FilePath: Set<String>]
    private let scanInputs: ScanInputs
    private let logger: ContextualLogger
    private let configuration: Configuration

    /// `excludedModules`: the modules of the targets the driver leaves out, which index units name; the names of
    /// `exclude_targets` are left out as module names too. `testModules`: the modules of the test targets, whose own
    /// source files are marked as test files. `buildDirectories`: the directories the build writes to, such as the
    /// scratch path of a Swift package, whose files are left out as `index_exclude` leaves files out. `localPackages`:
    /// the local packages of a Swift package, those outside it being left out the same way. `storeModules`: for an index
    /// store with an entry, only the units of these modules are read, such as the test targets of a local Swift package
    /// from its SwiftPM index store. `scanInputs`: with `index_built_from`, only the changes to these files can make the
    /// results out of date.
    public init(
        indexStorePaths: Set<FilePath>,
        excludedModules: Set<String>,
        testModules: Set<String> = [],
        buildDirectories: Set<FilePath> = [],
        localPackages: LocalPackages = LocalPackages(),
        storeModules: [FilePath: Set<String>] = [:],
        scanInputs: ScanInputs,
        logger: ContextualLogger,
        configuration: Configuration
    ) {
        self.indexStorePaths = indexStorePaths
        self.excludedModules = excludedModules
        self.testModules = testModules
        self.buildDirectories = buildDirectories
        self.localPackages = localPackages
        self.storeModules = storeModules
        self.scanInputs = scanInputs
        self.logger = logger
        self.configuration = configuration
    }

    public func collect() throws -> Collection {
        let excludedTargets = excludedModules.union(configuration.excludeTargets)
        let currentFilePath = FilePath.current
        let logger = logger
        // `Configuration` is not `Sendable`: the jobs only read it, and nothing mutates it while they run.
        nonisolated(unsafe) let configuration = configuration
        let projectRoot = FilePath.makeAbsolute(configuration.projectRoot, relativeTo: currentFilePath)
        let freshness = try configuration.indexBuiltFrom.map { try GitIndexFreshness.read(revision: $0, in: projectRoot) }
        let judgesByGit = freshness != nil
        let buildDirectories = buildDirectories
        let localPackages = localPackages
        let storeModules = storeModules

        let storeResults = try JobPool(jobs: Array(indexStorePaths))
            .flatMap { indexStorePath -> [StoreUnits] in
                logger.debug("Reading \(indexStorePath)")
                let indexStore = try IndexStore(path: indexStorePath.string)
                let (units, unreadable) = indexStore.readUnits()

                let unitsDirectory = indexStorePath.appending("v5/units")
                let readModules = storeModules[indexStorePath]
                var hasIgnoredUnit = false
                var missing: [FilePath] = []
                var mainFiles: [FilePath] = []
                var indexExcludedModules: Set<String> = []

                let collected = units.filter { !$0.isSystem }.compactMap { unit -> (FilePath, FilePath, IndexStore, UnitReader, String, Date?)? in
                    let filePath = unit.mainFile

                    guard !filePath.isEmpty, readModules?.contains(unit.moduleName) ?? true else {
                        return nil
                    }

                    let file = FilePath.makeAbsolute(filePath, relativeTo: currentFilePath)
                    if judgesByGit {
                        mainFiles.append(file)
                    }

                    if !configuration.isIndexExcluded(file, buildDirectories: buildDirectories, localPackages: localPackages) {
                        guard file.exists else {
                            logger.debug("Source file does not exist: \(file.string)")
                            if judgesByGit, !excludedTargets.contains(unit.moduleName) {
                                missing.append(file)
                            }
                            return nil
                        }

                        if excludedTargets.contains(unit.moduleName) {
                            hasIgnoredUnit = true
                            return nil
                        }

                        return (file, indexStorePath, indexStore, unit, unit.moduleName, Self.modificationDate(of: unitsDirectory.appending(unit.name)))
                    }

                    if file.exists {
                        hasIgnoredUnit = true
                        if configuration.isIndexExcludedByPattern(file, buildDirectories: buildDirectories, localPackages: localPackages) {
                            indexExcludedModules.insert(unit.moduleName)
                        }
                    }

                    return nil
                }

                return [StoreUnits(path: indexStorePath, collected: collected, unreadable: unreadable, hasIgnoredUnit: hasIgnoredUnit, missing: missing, mainFiles: mainFiles, indexExcludedModules: indexExcludedModules)]
            }
        let unreadableUnits = storeResults.reduce(into: [FilePath: Set<String>]()) { $0[$1.path] = Set($1.unreadable) }
        if let warning = try Self.unreadableUnitsWarning(unreadableUnits, relativeTo: currentFilePath, buildSkipped: configuration.skipBuild, strict: configuration.strictIndex) {
            logger.warn(warning)
        }

        let collectedUnits = storeResults.flatMap(\.collected)

        // Without expected files (a generic project config), nothing else notices a store with no usable unit, and
        // the scan would report "no unused code". Leaving every unit out with `exclude_targets` or `index_exclude` is
        // the user's choice.
        if collectedUnits.isEmpty, !storeResults.contains(where: \.hasIgnoredUnit) {
            throw PeripheryError.emptyIndexStore(indexStorePaths: indexStorePaths.map(\.string).sorted())
        }

        let collected = Self.unitsByFile(collectedUnits)

        var sourceFiles: [SourceFile: [IndexUnit]] = [:]
        var outdatedFiles: [FilePath: Set<FilePath>] = [:]
        var changedFiles: [FilePath: Set<FilePath>] = [:]
        var filesJudgedByDate = 0

        for (file, allTuples) in collected {
            let sourceModificationDate = Self.modificationDate(of: file)
            let tuples = Self.currentUnits(
                allTuples,
                sourceModificationDate: sourceModificationDate,
                module: \.3,
                platform: { IndexPlatform(triple: $0.2.target) },
                store: configuration.everyVariant ? { $0.0 } : nil,
                modificationDate: \.4
            )
            let modules = tuples.compactMapSet { $0.3 }
            let sourceFile = SourceFile(path: file, modules: modules, isTestFile: Self.isTestFile(modules: modules, testModules: testModules))
            sourceFiles[sourceFile] = tuples.map { IndexUnit(store: $0.1, unit: $0.2) }

            let changedSinceRevision = freshness?.hasChanged(file)
            if changedSinceRevision == nil {
                filesJudgedByDate += 1
            }

            let outdatedTuples = Self.outdatedUnits(tuples, sourceModificationDate: sourceModificationDate, changedSinceRevision: changedSinceRevision, modificationDate: \.4)
            sourceFile.hasOutdatedIndex = Self.mayBeOutdated(
                tuples,
                sourceModificationDate: sourceModificationDate,
                changedSinceRevision: changedSinceRevision,
                modificationDate: \.4
            )

            for tuple in outdatedTuples {
                if changedSinceRevision == nil {
                    outdatedFiles[tuple.0, default: []].insert(file)
                } else {
                    changedFiles[tuple.0, default: []].insert(file)
                }
            }
        }

        if let warning = try Self.outdatedIndexWarning(outdatedFiles, relativeTo: currentFilePath, buildSkipped: configuration.skipBuild, strict: configuration.strictIndex) {
            logger.warn(warning)
        }

        if let freshness {
            try warnAboutChanges(since: freshness, in: storeResults, changedFiles: changedFiles, filesJudgedByDate: filesJudgedByDate, projectRoot: projectRoot)
        }

        return (sourceFiles, unreadableUnits.values.flatMap(\.self).sorted(), storeResults.flatMapSet(\.indexExcludedModules))
    }

    private static func unitsByFile(
        _ units: [(FilePath, FilePath, IndexStore, UnitReader, String, Date?)]
    ) -> [FilePath: [(FilePath, IndexStore, UnitReader, String, Date?)]] {
        units.reduce(into: [:]) { result, tuple in
            let (file, indexStorePath, indexStore, unit, module, date) = tuple
            result[file, default: []].append((indexStorePath, indexStore, unit, module, date))
        }
    }

    /// Whether a file compiled into `modules` belongs to test targets only: a file also compiled into a module that is
    /// not a test target's is not a test file.
    static func isTestFile(modules: Set<String>, testModules: Set<String>) -> Bool {
        !modules.isEmpty && modules.isSubset(of: testModules)
    }

    /// A unit written before its source file was last modified describes an older version of the file, e.g. a unit
    /// left in the store by a build whose output paths have since changed (a renamed package, a restored CI cache).
    /// Such units are dropped when the same module has a unit written since for the same platform, which describes the
    /// current file; otherwise they are kept, as they are the only index data available for the file on their platform
    /// (units of a platform unknown to `IndexPlatform` share a platform of their own). With `index_built_from` too, as
    /// git cannot tell which of the units was written from the revision: only whether the file is outdated changes.
    /// With `every_variant`, `store` gives the index store of each unit: every build variant has a store of its own,
    /// and two variants of a platform (configurations, sets of conditions) compile the file differently, so a unit is
    /// only dropped for a current unit of its module and platform in its own store.
    static func currentUnits<Unit>(
        _ units: [Unit],
        sourceModificationDate: Date?,
        module: (Unit) -> String,
        platform: (Unit) -> IndexPlatform?,
        store: ((Unit) -> FilePath)? = nil,
        modificationDate: (Unit) -> Date?
    ) -> [Unit] {
        guard let sourceModificationDate else { return units }

        func isCurrent(_ unit: Unit) -> Bool {
            guard let date = modificationDate(unit) else { return false }

            return date >= sourceModificationDate
        }

        func group(_ unit: Unit) -> UnitGroup {
            UnitGroup(unit: IndexCoverage.IndexedUnit(module: module(unit), platform: platform(unit)), store: store?(unit))
        }

        let groupsWithCurrentUnit = Set(units.filter(isCurrent).map(group))

        return units.filter { unit in
            guard groupsWithCurrentUnit.contains(group(unit)), modificationDate(unit) != nil else { return true }

            return isCurrent(unit)
        }
    }

    /// The units kept by `currentUnits` that were written before the source file was last modified: they are the
    /// only index data of their module and platform for the file, yet describe an older version of it. With `index_built_from`,
    /// git judges the files it knows instead (`changedSinceRevision` is non-nil): every unit of a file changed since
    /// the revision is outdated, and none of an unchanged file, whatever the dates.
    static func outdatedUnits<Unit>(
        _ units: [Unit],
        sourceModificationDate: Date?,
        changedSinceRevision: Bool? = nil,
        modificationDate: (Unit) -> Date?
    ) -> [Unit] {
        if let changedSinceRevision {
            return changedSinceRevision ? units : []
        }

        guard let sourceModificationDate else { return [] }

        return units.filter { unit in
            guard let date = modificationDate(unit) else { return false }

            return date < sourceModificationDate
        }
    }

    /// Whether the units kept by `currentUnits` may describe an older version of the file: one of them is outdated, or
    /// its date or the file's cannot be read. With `index_built_from`, git judges the files it knows.
    static func mayBeOutdated<Unit>(
        _ units: [Unit],
        sourceModificationDate: Date?,
        changedSinceRevision: Bool? = nil,
        modificationDate: (Unit) -> Date?
    ) -> Bool {
        if let changedSinceRevision {
            return changedSinceRevision
        }

        guard let sourceModificationDate else { return true }

        return units.contains { unit in
            guard let date = modificationDate(unit) else { return true }

            return date < sourceModificationDate
        }
    }

    /// A single warning for the scan, naming each index store with its number of outdated files and a few of them.
    static func outdatedIndexWarning(_ outdatedFiles: [FilePath: Set<FilePath>], relativeTo base: FilePath, buildSkipped: Bool = false, examples: Int = 3) -> String? {
        let stores = outdatedFiles
            .filter { !$0.value.isEmpty }
            .sorted { ($1.value.count, $0.key.string) < ($0.value.count, $1.key.string) }
        let count = stores.reduce(0) { $0 + $1.value.count }

        guard count > 0 else { return nil }

        func display(_ path: FilePath) -> String {
            Self.display(path, relativeTo: base)
        }

        func list(_ files: Set<FilePath>) -> String {
            Self.list(files.map(display), examples: examples)
        }

        let subject = count == 1 ? "1 source file is newer than its index data" : "\(count) source files are newer than their index data"
        let location = if stores.count == 1, let (store, files) = stores.first {
            " in \(display(store)): \(list(files))"
        } else {
            ": " + stores.map { "\($0.value.count) in \(display($0.key)) (\(list($0.value)))" }.joined(separator: ", ")
        }
        let pronoun = count == 1 ? "it" : "them"

        return "\(subject)\(location). Results in \(pronoun) may be at the wrong lines or missing: \(remedy(buildSkipped: buildSkipped))"
    }

    /// The warning to print for the outdated files, if any; with `strict_index`, the scan fails instead.
    static func outdatedIndexWarning(_ outdatedFiles: [FilePath: Set<FilePath>], relativeTo base: FilePath, buildSkipped: Bool = false, strict: Bool) throws -> String? {
        guard let warning = outdatedIndexWarning(outdatedFiles, relativeTo: base, buildSkipped: buildSkipped) else { return nil }

        if strict {
            throw PeripheryError.outdatedIndexData(message: warning + " Failing as '--strict-index' is set.")
        }

        return warning
    }

    /// With `index_built_from`, a single warning for the files changed since the revision: those described by units of
    /// each index store, and those no unit accounts for (added sources, and the other files the scan reads).
    static func changedSinceRevisionWarning(
        _ changedFiles: [FilePath: Set<FilePath>],
        unindexed: Set<FilePath>,
        revision: String,
        relativeTo base: FilePath,
        buildSkipped: Bool = false,
        examples: Int = 3
    ) -> String? {
        var groups = changedFiles
            .filter { !$0.value.isEmpty }
            .sorted { ($1.value.count, $0.key.string) < ($0.value.count, $1.key.string) }
            .map { (label: "in \(display($0.key, relativeTo: base))", files: $0.value) }
        if !unindexed.isEmpty {
            groups.append((label: "not in the index", files: unindexed))
        }
        let count = groups.reduce(0) { $0 + $1.files.count }

        guard count > 0 else { return nil }

        func list(_ files: Set<FilePath>) -> String {
            Self.list(files.map { display($0, relativeTo: base) }, examples: examples)
        }

        let subject = count == 1 ? "1 file changed" : "\(count) files changed"
        let location = if groups.count == 1, let (label, files) = groups.first {
            ", \(label): \(list(files))"
        } else {
            ": " + groups.map { "\($0.files.count) \($0.label) (\(list($0.files)))" }.joined(separator: ", ")
        }

        return "\(subject) since \(revision), the revision the index was built from\(location). Results may be at the wrong lines or missing: \(remedy(buildSkipped: buildSkipped))"
    }

    /// The warning to print for the files changed since the revision, if any; with `strict_index`, the scan fails instead.
    static func changedSinceRevisionWarning(
        _ changedFiles: [FilePath: Set<FilePath>],
        unindexed: Set<FilePath>,
        revision: String,
        relativeTo base: FilePath,
        buildSkipped: Bool = false,
        strict: Bool
    ) throws -> String? {
        guard let warning = changedSinceRevisionWarning(changedFiles, unindexed: unindexed, revision: revision, relativeTo: base, buildSkipped: buildSkipped) else { return nil }

        if strict {
            throw PeripheryError.outdatedIndexData(message: warning + " Failing as '--strict-index' is set.")
        }

        return warning
    }

    /// A single warning for the scan, naming each index store with its number of unreadable units and a few of them.
    /// The source files these units describe are missing from the scan, so their declarations are not indexed and
    /// whatever only they reference is reported as unused.
    static func unreadableUnitsWarning(_ unreadableUnits: [FilePath: Set<String>], relativeTo base: FilePath, buildSkipped: Bool = false, examples: Int = 3) -> String? {
        let stores = unreadableUnits
            .filter { !$0.value.isEmpty }
            .sorted { ($1.value.count, $0.key.string) < ($0.value.count, $1.key.string) }
        let count = stores.reduce(0) { $0 + $1.value.count }

        guard count > 0 else { return nil }

        let subject = count == 1 ? "1 index store unit cannot be read" : "\(count) index store units cannot be read"
        let location = if stores.count == 1, let (store, names) = stores.first {
            " in \(display(store, relativeTo: base)): \(list(Array(names), examples: examples))"
        } else {
            ": " + stores.map { "\($0.value.count) in \(display($0.key, relativeTo: base)) (\(list(Array($0.value), examples: examples)))" }.joined(separator: ", ")
        }
        let files = count == 1 ? "The source file it describes is" : "The source files they describe are"

        return "\(subject)\(location). \(files) left out of the scan, so declarations used only there may be reported as unused: \(remedy(buildSkipped: buildSkipped))"
    }

    /// The warning to print for the unreadable units, if any; with `strict_index`, the scan fails instead.
    static func unreadableUnitsWarning(_ unreadableUnits: [FilePath: Set<String>], relativeTo base: FilePath, buildSkipped: Bool = false, strict: Bool) throws -> String? {
        guard let warning = unreadableUnitsWarning(unreadableUnits, relativeTo: base, buildSkipped: buildSkipped) else { return nil }

        if strict {
            throw PeripheryError.unreadableIndexUnits(message: warning + " Failing as '--strict-index' is set.")
        }

        return warning
    }

    // MARK: - Private

    /// With `index_built_from`: warns about the files changed since the revision, or fails with `strict_index`.
    private func warnAboutChanges(
        since freshness: GitIndexFreshness,
        in storeResults: [StoreUnits],
        changedFiles: [FilePath: Set<FilePath>],
        filesJudgedByDate: Int,
        projectRoot: FilePath
    ) throws {
        var changedFiles = changedFiles
        for store in storeResults {
            for file in store.missing where freshness.hasChanged(file) == true {
                changedFiles[store.path, default: []].insert(file)
            }
        }

        let unindexed = freshness.unindexedChanges(
            indexed: Set(storeResults.flatMap(\.mainFiles)),
            in: projectRoot,
            inputs: scanInputs,
            isExcluded: { configuration.isIndexExcluded($0, buildDirectories: buildDirectories, localPackages: localPackages) }
        )
        logger.debug("index freshness: git \(freshness.revision), \(freshness.changed.count) files changed, \(filesJudgedByDate) files outside the repository checked by date")

        if let warning = try Self.changedSinceRevisionWarning(
            changedFiles,
            unindexed: unindexed,
            revision: freshness.revision,
            relativeTo: FilePath.current,
            buildSkipped: configuration.skipBuild,
            strict: configuration.strictIndex
        ) {
            logger.warn(warning)
        }
    }

    /// How to bring the index up to date. `--clean-build` has no effect when the build is skipped, e.g. with
    /// `--index-store-path` or `--derived-data-path`: the index store comes from a build periphery does not run.
    static func remedy(buildSkipped: Bool) -> String {
        buildSkipped
            ? "rebuild the index store before scanning, e.g. by building the project again."
            : "rebuild the project before scanning, or pass '--clean-build' to start from an empty index store."
    }

    private static func display(_ path: FilePath, relativeTo base: FilePath) -> String {
        path.starts(with: base) ? path.relativeTo(base).string : path.string
    }

    private static func list(_ names: [String], examples: Int) -> String {
        let names = names.sorted()
        let shown = names.prefix(examples).joined(separator: ", ")

        return names.count > examples ? "\(shown) and \(names.count - examples) more" : shown
    }

    private static func modificationDate(of path: FilePath) -> Date? {
        do {
            return try FileManager.default.attributesOfItem(atPath: path.string)[.modificationDate] as? Date
        } catch {
            return nil
        }
    }
}
