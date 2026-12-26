import Extensions
import Shared
import SystemPackage

/// The files a fix run would write, each with its bytes before and after, and the files it leaves as they are.
public struct FixPlan: Sendable {
    /// An import statement, located by the 1-based line and UTF-8 column where its declaration starts.
    public struct Import: Hashable, Sendable {
        public let module: String
        public let line: Int
        public let column: Int
    }

    public struct Change: Sendable {
        public let path: FilePath
        /// The real path of the file when the change was planned: the file is written there only.
        let realPath: String
        public let original: [UInt8]
        public let fixed: [UInt8]
        /// The ranges of `original` that `fixed` leaves out.
        let removedRanges: [Range<Int>]
        public let removedKeys: Set<String>
        public let removedImports: [Import]
    }

    public struct Skip: Sendable {
        public let path: FilePath
        public let keys: Set<String>
        public let imports: [Import]
        public let reason: SkipReason
    }

    /// The kinds of results the plan removes: the summary counts these only.
    public internal(set) var kinds: Set<FixKind> = [.keys]
    public internal(set) var changes: [Change] = []
    public internal(set) var skipped: [Skip] = []

    /// The unified diff of every change, with paths relative to the given directory.
    public func diff(relativeTo root: FilePath) -> String {
        changes.map { change in
            let path = RealPath.relative(change.path, to: root).string
            guard let old = String(validating: change.original, as: UTF8.self),
                  let new = String(validating: change.fixed, as: UTF8.self)
            else { return "Binary files a/\(path) and b/\(path) differ\n" }

            return UnifiedDiff.diff(
                old: old,
                new: new,
                removing: change.removedRanges,
                oldPath: "a/\(path)",
                newPath: "b/\(path)"
            )
        }.joined()
    }

    /// One line with the counts, then one line per skipped file with its reason.
    public func summary(relativeTo root: FilePath, applying: Bool) -> String {
        let verb = applying ? "Removed" : "Would remove"
        let removed = counts(changes.map { ($0.removedKeys.count, $0.removedImports.count) })
        let skippedCounts = counts(skipped.map { ($0.keys.count, $0.imports.count) })
        let removedText = joined(zip(removedNouns, removed).map { plural($1, $0) })
        let skippedText = joined(zip(skippedNouns, skippedCounts).map { plural($1, $0) })
        var lines = ["\(verb) \(removedText) in \(plural(changes.count, "file")), skipped \(skippedText)."]
        lines += skipped.sorted { $0.path.string < $1.path.string }.map { skip in
            let parts = [(skip.keys.count, "key"), (skip.imports.count, "import")].filter { $0.0 > 0 }.map { plural($0.0, $0.1) }
            let items = parts.isEmpty ? plural(0, skippedNouns.first ?? "key") : joined(parts)
            return "  skipped \(items) in \(RealPath.relative(skip.path, to: root).string): \(skip.reason)"
        }
        return lines.joined(separator: "\n")
    }

    private var orderedKinds: [FixKind] {
        FixKind.allCases.filter(kinds.contains)
    }

    private var removedNouns: [String] {
        orderedKinds.map { $0 == .keys ? "unused String Catalog key" : "unused import" }
    }

    private var skippedNouns: [String] {
        orderedKinds.map { $0 == .keys ? "key" : "import" }
    }

    private func counts(_ items: [(keys: Int, imports: Int)]) -> [Int] {
        let keys = items.reduce(0) { $0 + $1.keys }
        let imports = items.reduce(0) { $0 + $1.imports }
        return orderedKinds.map { $0 == .keys ? keys : imports }
    }

    private func joined(_ parts: [String]) -> String {
        parts.joined(separator: " and ")
    }

    private func plural(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }
}

/// The kinds of unused results `periphery fix` removes.
public enum FixKind: String, CaseIterable, Sendable {
    case keys
    case imports
}

/// Why a file was not fixed.
public enum SkipReason: Error, Equatable, Sendable, CustomStringConvertible {
    case changedSinceScan
    case uncommittedChanges
    /// An uncommitted Swift file: imports are only removed from files git can restore, `--allow-dirty` refused.
    case importUncommittedChanges
    case notInGitRepository
    case outsideRepository
    case notTrackedByGit
    case outsideProject
    case symbolicLink
    case unreadableFile
    case catalogRefused(XCStringsKeyRemovalError)
    case importRefused(SwiftImportRemovalError)
    case attributedImport(module: String, line: Int)
    case containsIfConfig
    case notProjectSource
    case importNotInGitRepository
    case commentAbove(module: String, line: Int)
    case submoduleImport(module: String, line: Int)
    case lastImportOfModuleInTarget(module: String, target: String)
    case generatedFile

    public var description: String {
        switch self {
        case .changedSinceScan: "file changed since the scan"
        case .uncommittedChanges: "uncommitted changes, use --allow-dirty"
        case .importUncommittedChanges: "uncommitted changes: imports are only removed from committed files"
        case .notInGitRepository: "not in a git repository, use --allow-dirty"
        case .outsideRepository: "outside the git repository of the project"
        case .notTrackedByGit: "not tracked by git (ignored, or in a submodule or a nested repository)"
        case .outsideProject: "outside the project root"
        case .symbolicLink: "symbolic link"
        case .unreadableFile: "unreadable file"
        case let .catalogRefused(error): "\(error)"
        case let .importRefused(error): "\(error)"
        case let .attributedImport(module, line): "the import of '\(module)' at line \(line) has an attribute (@preconcurrency, @_spi, @_implementationOnly, @_weakLinked)"
        case .containsIfConfig: "contains #if, not supported by the preview"
        case .notProjectSource: "not a source of the project's own modules"
        case .importNotInGitRepository: "not in a git repository: imports are only removed from files tracked by git"
        case let .commentAbove(module, line): "the import of '\(module)' at line \(line) has a comment directly above it"
        case let .submoduleImport(module, line): "the import of '\(module)' at line \(line) imports a submodule"
        case let .lastImportOfModuleInTarget(module, target): "the last import of '\(module)' in '\(target)', kept by the preview"
        case .generatedFile: "generated file"
        }
    }
}
