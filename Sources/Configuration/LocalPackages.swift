import Extensions
import SystemPackage

/// The Swift package a scan starts from and the local packages it depends on, directly or not, given by
/// `.package(path:)`. The packages outside the directory of the root package are dependencies, whose files are left
/// out like those of a dependency checked out in the scratch path, unless `include_local_packages` names them; the
/// packages under it belong to the project.
public struct LocalPackages: Sendable {
    /// The directories of the packages that are left out, as written and with their symbolic links resolved.
    public private(set) var outside: Set<FilePath> = []
    private var scanned: Set<FilePath> = []

    /// No local package: every file belongs to the project.
    public init() {}

    /// A package is under `root` when either its path as written or its resolved path is. `included`: the packages
    /// outside `root` that are scanned all the same, each one alone.
    public init(root: FilePath, packages: Set<FilePath>, included: Set<FilePath> = []) {
        let roots = Self.spellings(of: root)
        let includedSpellings = included.flatMapSet { Self.spellings(of: $0) }
        scanned = roots
        for package in packages {
            let spellings = Self.spellings(of: package)
            if !spellings.isDisjoint(with: includedSpellings) || spellings.contains(where: { path in roots.contains { path.starts(with: $0) } }) {
                scanned.formUnion(spellings)
            } else {
                outside.formUnion(spellings)
            }
        }
    }

    /// Whether the file belongs to a package outside the root package. The deepest package holding the file decides,
    /// as a package outside may hold the root package, e.g. with `.package(path: "../..")`. Index units may name the
    /// file through symbolic links the package paths do not have, so its resolved path is looked up as well, unless
    /// its path as written is already in a scanned package.
    func leavesOut(_ file: FilePath) -> Bool {
        guard !outside.isEmpty else { return false }

        let isOutsideAsWritten = isOutside(file.lexicallyNormalized())
        guard isOutsideAsWritten != false, let resolved = file.resolvingSymlinks() else { return isOutsideAsWritten ?? false }

        return isOutside(resolved) ?? isOutsideAsWritten ?? false
    }

    /// Whether the deepest package holding the path is outside the root package; `nil` when no package holds it.
    private func isOutside(_ path: FilePath) -> Bool? {
        func depth(in packages: Set<FilePath>) -> Int? {
            packages.filter { path.starts(with: $0) }.map(\.components.count).max()
        }

        guard let outsideDepth = depth(in: outside) else { return depth(in: scanned).map { _ in false } }

        return outsideDepth > depth(in: scanned) ?? -1
    }

    /// The path as written, normalized, and with its symbolic links resolved.
    public static func spellings(of path: FilePath) -> Set<FilePath> {
        let written = path.lexicallyNormalized()
        return [written, path.resolvingSymlinks() ?? written]
    }
}
