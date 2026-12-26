import Foundation
import PeripheryKit
import Shared
import SystemPackage

/// Turns the unused String Catalog keys and imports of a scan into whole-file changes, applying the safety rules.
public struct FixPlanner {
    /// The real path of the project root: without a git working tree to confine the changes, no file outside it is
    /// written.
    let projectRoot: String
    let workingTree: WorkingTreeState
    /// When the scan started, before it read any catalog: a catalog modified since may not match the results. Nil
    /// skips the check.
    let scanStartedAt: Date?
    /// The git working tree, read even when `workingTree` is `.ignored`: an import is only removed from a file git
    /// tracks, whatever `--allow-dirty` says. Nil uses `workingTree`.
    let gitState: WorkingTreeState?

    public init(projectRoot: FilePath, workingTree: WorkingTreeState, scanStartedAt: Date?, gitState: WorkingTreeState? = nil) {
        self.projectRoot = RealPath.resolve(projectRoot.string)
        self.workingTree = workingTree
        self.scanStartedAt = scanStartedAt
        self.gitState = gitState
    }

    /// Directory names whose files are build products or dependency checkouts, never the project's own sources.
    static let excludedDirectoryNames: Set<String> = [".build", "DerivedData", "periphery-variants"]

    /// The unused imports of the results, by file, without variant twins (one result per file, line and column), the
    /// imports of system modules and the imports of files under a build directory or a scratch path.
    public static func unusedImports(
        in results: [ScanResult],
        systemModules: Set<String>,
        scratchPaths: [FilePath] = []
    ) -> [FilePath: (fileModules: Set<String>, imports: [FixPlan.Import])] {
        var byFile: [FilePath: (fileModules: Set<String>, imports: [FixPlan.Import])] = [:]
        for result in results {
            guard let unused = result.unusedImport,
                  !systemModules.contains(unused.module),
                  !isExcluded(unused.file, scratchPaths: scratchPaths)
            else { continue }

            let entry = FixPlan.Import(module: unused.module, line: unused.line, column: unused.column)
            var file = byFile[unused.file] ?? (unused.fileModules, [])
            file.fileModules.formUnion(unused.fileModules)
            if !file.imports.contains(where: { $0.line == entry.line && $0.column == entry.column }) {
                file.imports.append(entry)
            }
            byFile[unused.file] = file
        }
        return byFile.mapValues { ($0.fileModules, $0.imports.sorted { ($0.line, $0.column) < ($1.line, $1.column) }) }
    }

    /// One plan for the given kinds of the results. An import is planned only when every module its file is compiled
    /// into is one of `projectModules`, and never when it would leave no file of one of these modules importing the
    /// module: `targetSources` gives the Swift files of each project module, a module without them keeps its imports.
    public func plan(
        _ results: [ScanResult],
        kinds: Set<FixKind>,
        projectModules: Set<String>,
        systemModules: Set<String>,
        scratchPaths: [FilePath] = [],
        targetSources: [String: [FilePath]] = [:]
    ) -> FixPlan {
        var plan = kinds.contains(.keys) ? plan(Self.unusedCatalogKeys(in: results)) : FixPlan()
        plan.kinds = kinds
        guard kinds.contains(.imports) else { return plan }

        var candidates: [FilePath: (fileModules: Set<String>, imports: [FixPlan.Import])] = [:]
        let importsByFile = Self.unusedImports(in: results, systemModules: systemModules, scratchPaths: scratchPaths)
        for (file, entry) in importsByFile.sorted(by: { $0.key.string < $1.key.string }) where !entry.imports.isEmpty {
            do {
                guard !entry.fileModules.isEmpty, entry.fileModules.isSubset(of: projectModules) else { throw SkipReason.notProjectSource }

                let original = try readImportSource(file)
                var kept = entry.imports
                for risk in SwiftImportRemover.risks(entry.imports.map { ($0.module, $0.line, $0.column) }, in: original) {
                    guard let reason = Self.skipReason(risk.error) else { continue }

                    kept.removeAll { $0.line == risk.location.line && $0.column == risk.location.column }
                    plan.skipped.append(.init(path: file, keys: [], imports: [.init(module: risk.location.module, line: risk.location.line, column: risk.location.column)], reason: reason))
                }
                if !kept.isEmpty {
                    candidates[file] = (entry.fileModules, kept)
                }
            } catch let reason as SkipReason {
                plan.skipped.append(.init(path: file, keys: [], imports: entry.imports, reason: reason))
            } catch {
                plan.skipped.append(.init(path: file, keys: [], imports: entry.imports, reason: .unreadableFile))
            }
        }

        let lastImports = Self.lastImports(candidates, targetSources: targetSources)
        for (file, entry) in candidates.sorted(by: { $0.key.string < $1.key.string }) {
            var kept = entry.imports
            for (module, target) in lastImports[file] ?? [:] {
                let skipped = kept.filter { $0.module == module }
                kept.removeAll { $0.module == module }
                plan.skipped.append(.init(path: file, keys: [], imports: skipped, reason: .lastImportOfModuleInTarget(module: module, target: target)))
            }
            guard !kept.isEmpty else { continue }

            do {
                try plan.changes.append(change(of: file, removing: kept))
            } catch let reason as SkipReason {
                plan.skipped.append(.init(path: file, keys: [], imports: kept, reason: reason))
            } catch let error as SwiftImportRemovalError {
                plan.skipped.append(.init(path: file, keys: [], imports: kept, reason: Self.skipReason(error) ?? .importRefused(error)))
            } catch {
                plan.skipped.append(.init(path: file, keys: [], imports: kept, reason: .unreadableFile))
            }
        }
        plan.changes.sort { $0.path.string < $1.path.string }
        return plan
    }

    /// For each file, the modules whose planned imports would remove the last import of the module in one of the
    /// file's targets, with that target. A target without sources, or with a source that cannot be read, keeps them.
    static func lastImports(
        _ candidates: [FilePath: (fileModules: Set<String>, imports: [FixPlan.Import])],
        targetSources: [String: [FilePath]]
    ) -> [FilePath: [String: String]] {
        var removedCounts: [FilePath: [String: Int]] = [:]
        for (file, entry) in candidates {
            for planned in entry.imports {
                removedCounts[file, default: [:]][planned.module, default: 0] += 1
            }
        }
        let targets = Set(candidates.values.flatMap(\.fileModules))
        var remaining: [String: [String: Int]?] = [:]
        for target in targets.sorted() {
            remaining[target] = Self.remainingImportCounts(of: targetSources[target] ?? [], removed: removedCounts)
        }

        var result: [FilePath: [String: String]] = [:]
        for (file, entry) in candidates {
            for module in Set(entry.imports.map(\.module)).sorted() {
                for target in entry.fileModules.sorted() {
                    let counts = remaining[target] ?? nil
                    guard (counts?[module] ?? 0) == 0 else { continue }

                    result[file, default: [:]][module] = target
                    break
                }
            }
        }
        return result
    }

    /// The imports of each module left in the files once the planned ones are removed, or nil when there is no file
    /// or one cannot be read.
    private static func remainingImportCounts(of files: [FilePath], removed: [FilePath: [String: Int]]) -> [String: Int]? {
        guard !files.isEmpty else { return nil }

        var counts: [String: Int] = [:]
        for file in Set(files) {
            guard let data = FileManager.default.contents(atPath: file.string) else { return nil }

            for (module, count) in SwiftImportRemover.importCounts([UInt8](data)) {
                counts[module, default: 0] += count - (removed[file]?[module] ?? 0)
            }
        }
        return counts
    }

    private static func skipReason(_ error: SwiftImportRemovalError) -> SkipReason? {
        switch error {
        case let .unsupportedAttribute(module, line): .attributedImport(module: module, line: line)
        case let .commentAbove(module, line): .commentAbove(module: module, line: line)
        case let .submoduleImport(module, line): .submoduleImport(module: module, line: line)
        default: nil
        }
    }

    /// The unused keys of the results, by catalog: the only results the fix removes.
    public static func unusedCatalogKeys(in results: [ScanResult]) -> [FilePath: Set<String>] {
        results.reduce(into: [:]) { keys, result in
            guard let unused = result.unusedLocalizedStringKey else { return }

            keys[unused.catalog, default: []].insert(unused.key)
        }
    }

    public func plan(_ keysByCatalog: [FilePath: Set<String>]) -> FixPlan {
        var plan = FixPlan()
        for (file, keys) in keysByCatalog.sorted(by: { $0.key.string < $1.key.string }) where !keys.isEmpty {
            do {
                try plan.changes.append(change(of: file, removing: keys))
            } catch let reason as SkipReason {
                plan.skipped.append(.init(path: file, keys: keys, imports: [], reason: reason))
            } catch let error as XCStringsKeyRemovalError {
                plan.skipped.append(.init(path: file, keys: keys, imports: [], reason: .catalogRefused(error)))
            } catch {
                plan.skipped.append(.init(path: file, keys: keys, imports: [], reason: .unreadableFile))
            }
        }
        return plan
    }

    // MARK: - Private

    private func change(of file: FilePath, removing keys: Set<String>) throws -> FixPlan.Change {
        var status = stat()
        guard lstat(file.string, &status) == 0 else { throw SkipReason.unreadableFile }

        if (status.st_mode & S_IFMT) == S_IFLNK {
            throw SkipReason.symbolicLink
        }
        let realPath = RealPath.resolve(file.string)
        try checkWorkingTree(realPath)
        if let scanStartedAt, modificationDate(of: status) > scanStartedAt {
            throw SkipReason.changedSinceScan
        }

        let original = try [UInt8](Data(contentsOf: URL(fileURLWithPath: file.string)))
        let removal = try XCStringsKeyRemover.removing(keys, from: original)
        return FixPlan.Change(path: file, realPath: realPath, original: original, fixed: removal.bytes, removedRanges: removal.removedRanges, removedKeys: keys, removedImports: [])
    }

    private func change(of file: FilePath, removing imports: [FixPlan.Import]) throws -> FixPlan.Change {
        var status = stat()
        guard lstat(file.string, &status) == 0 else { throw SkipReason.unreadableFile }

        if (status.st_mode & S_IFMT) == S_IFLNK {
            throw SkipReason.symbolicLink
        }
        let realPath = RealPath.resolve(file.string)
        try checkImportWorkingTree(realPath)
        if let scanStartedAt, modificationDate(of: status) > scanStartedAt {
            throw SkipReason.changedSinceScan
        }

        let original = try readImportSource(file)
        let removal = try SwiftImportRemover.removing(imports.map { ($0.module, $0.line, $0.column) }, from: original)
        return FixPlan.Change(path: file, realPath: realPath, original: original, fixed: removal.bytes, removedRanges: removal.removedRanges, removedKeys: [], removedImports: imports)
    }

    /// The bytes of a Swift file whose imports may be removed, or the reason it keeps them all.
    private func readImportSource(_ file: FilePath) throws -> [UInt8] {
        let original = try [UInt8](Data(contentsOf: URL(fileURLWithPath: file.string)))
        guard !SwiftImportRemover.looksGenerated(original) else { throw SkipReason.generatedFile }
        guard !SwiftImportRemover.containsIfConfig(original) else { throw SkipReason.containsIfConfig }

        return original
    }

    private static func isExcluded(_ file: FilePath, scratchPaths: [FilePath]) -> Bool {
        file.components.contains { excludedDirectoryNames.contains($0.string) }
            || scratchPaths.contains { file.lexicallyNormalized().starts(with: $0.lexicallyNormalized()) }
    }

    private func modificationDate(of status: stat) -> Date {
        #if os(Linux)
            let time = status.st_mtim
        #else
            let time = status.st_mtimespec
        #endif
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000)
    }

    /// Only the files git can restore are written: tracked by the working tree itself and without uncommitted
    /// changes. Without a working tree, the real path, which follows every linked directory, must be in the project
    /// root.
    private func checkWorkingTree(_ realPath: String) throws {
        switch workingTree {
        case .ignored:
            guard realPath.hasPrefix(projectRoot + "/") else { throw SkipReason.outsideProject }

        case .notARepository:
            throw realPath.hasPrefix(projectRoot + "/") ? SkipReason.notInGitRepository : SkipReason.outsideProject

        case let .repository(topLevel, uncommitted, tracked):
            guard realPath.hasPrefix(topLevel + "/") else { throw SkipReason.outsideRepository }
            guard !uncommitted.contains(realPath) else { throw SkipReason.uncommittedChanges }
            guard tracked.contains(realPath) else { throw SkipReason.notTrackedByGit }
        }
    }

    /// An import is only removed from a file git tracks, even with `--allow-dirty`, which only lifts the check of
    /// uncommitted changes.
    private func checkImportWorkingTree(_ realPath: String) throws {
        let allowsDirty = if case .ignored = workingTree {
            true
        } else {
            false
        }
        let state = allowsDirty ? gitState ?? .notARepository : workingTree
        switch state {
        case .ignored, .notARepository:
            throw realPath.hasPrefix(projectRoot + "/") ? SkipReason.importNotInGitRepository : SkipReason.outsideProject

        case let .repository(topLevel, uncommitted, tracked):
            guard realPath.hasPrefix(topLevel + "/") else { throw SkipReason.outsideRepository }
            guard tracked.contains(realPath) else { throw SkipReason.notTrackedByGit }
            guard allowsDirty || !uncommitted.contains(realPath) else { throw SkipReason.importUncommittedChanges }
        }
    }
}
