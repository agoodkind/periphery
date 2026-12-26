import Foundation
import Indexer
import IndexStore
import Logger
import Shared
import SystemPackage

public protocol ProjectDriver {
    func build() throws
    func plan(logger: ContextualLogger) throws -> IndexPlan
    /// What `build` would run, for `--print-commands`, without building.
    func buildPlan() throws -> BuildPlan
    /// The commands that compile the project again with the build commands and arguments of the scan, each variant
    /// with `every_variant`, without index store, and the tests only with `buildTests`, to check that fixes leave it
    /// building.
    func verificationBuildCommands(buildTests: Bool) throws -> [[String]]
    /// Runs `verificationBuildCommands`; a failure throws `verificationBuildFailed` with the end of the build log.
    func verifyBuild(buildTests: Bool) throws
    /// The Swift source files of each module of the project's own targets, not those of its dependencies; empty when
    /// unknown.
    func projectModuleSources() throws -> [String: [FilePath]]
}

/// The commands a scan would run to build the project, and the index stores it would then read.
public struct BuildPlan: Equatable {
    /// The commands, in order; empty when the build is skipped.
    public var commands: [[String]]
    /// Where the index stores would be read, or how they are found.
    public var indexStores: [String]

    public init(commands: [[String]] = [], indexStores: [String] = []) {
        self.commands = commands
        self.indexStores = indexStores
    }
}

public extension ProjectDriver {
    func build() throws {}

    func buildPlan() throws -> BuildPlan {
        BuildPlan()
    }

    func plan(logger _: ContextualLogger) throws -> IndexPlan {
        IndexPlan(sourceFiles: [:])
    }

    func verificationBuildCommands(buildTests _: Bool) throws -> [[String]] {
        throw PeripheryError.verificationBuildUnsupported(project: String(describing: type(of: self)))
    }

    func verifyBuild(buildTests _: Bool) throws {
        throw PeripheryError.verificationBuildUnsupported(project: String(describing: type(of: self)))
    }

    func projectModuleSources() throws -> [String: [FilePath]] {
        [:]
    }
}

/// The index stores a plan reads: the configured ones, otherwise the one the driver derives from its build.
func resolveIndexStorePaths(configured: [FilePath], derive: () throws -> FilePath) rethrows -> Set<FilePath> {
    if !configured.isEmpty {
        return Set(configured)
    }
    return try [derive()]
}

/// The names of `exclude_targets` that are neither the name nor the module name of a target of the project. Such a
/// name still leaves out the index units of a module of that name, such as a dependency.
func unmatchedExcludedTargets(_ names: [String], targets: some Sequence<String>) -> [String] {
    let known = Set(targets)
    return names.filter { !known.contains($0) }
}

/// Warns about each name of `exclude_targets` that matches no target of the project.
func warnUnmatchedExcludedTargets(_ names: [String], targets: some Sequence<String>, logger: ContextualLogger) {
    for name in unmatchedExcludedTargets(names, targets: targets) {
        logger.warn("'exclude_targets' names '\(name)', which is neither the name nor the module name of a target of the project: only the index units of a module of that name, if any, are left out.")
    }
}
