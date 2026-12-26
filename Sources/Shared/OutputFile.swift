import Foundation
import SystemPackage

/// Writes the files periphery produces besides the fixes. Each file is written atomically: the contents go to a
/// temporary file that replaces the destination, so that an interrupted run never leaves a truncated file.
public enum OutputFile {
    /// Writes a file the user named (`--write-baseline`, `--write-results`). A symbolic link at the
    /// destination is kept and the file it leads to is written, atomically next to it: the user chose the path, link
    /// included. Returns the path written.
    @discardableResult
    public static func write(_ data: Data, to path: FilePath) throws -> FilePath {
        let destination = try isSymbolicLink(path.string) ? linkTarget(of: path) : path
        try data.write(to: URL(fileURLWithPath: destination.string), options: .atomic)
        return destination
    }

    /// Writes a file whose path comes from the configuration file (`baseline`, `write_baseline`, `write_results`), which
    /// is project content: a cloned project could point it anywhere. The path must resolve inside `projectRoot`, once
    /// normalized and its symbolic links resolved (a link inside the root is kept and its target written), and a
    /// dangling link is refused rather than creating its target. Returns the path written.
    @discardableResult
    public static func writeConfigured(_ data: Data, to path: FilePath, projectRoot: FilePath) throws -> FilePath {
        let hint = "periphery does not write there from the configuration file; pass the path on the command line to write it anyway."
        if isSymbolicLink(path.string), resolve(path) == nil {
            throw PeripheryError.usageError("\(path.string), from the configuration file, is a dangling symbolic link: \(hint)")
        }

        let destination = try confinedRealPath(of: path, within: projectRoot, from: "the configuration file", hint: hint)
        try data.write(to: URL(fileURLWithPath: destination.string), options: .atomic)
        return destination
    }

    /// Writes a file that must stay inside `root` once normalized and its symbolic links resolved (a link inside the
    /// root is kept and its target written), with `hint` closing the error that refuses it. Returns the path written.
    @discardableResult
    public static func writeConfined(_ data: Data, to path: FilePath, within root: FilePath, hint: String) throws -> FilePath {
        let destination = try confinedRealPath(of: path, within: root, from: nil, hint: hint)
        try data.write(to: URL(fileURLWithPath: destination.string), options: .atomic)
        return destination
    }

    /// Whether the last component of `path` is a symbolic link.
    public static func isSymbolicLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }

    // MARK: - Private

    @discardableResult
    private static func confinedRealPath(of path: FilePath, within root: FilePath, from source: String?, hint: String) throws -> FilePath {
        let realRoot = try realPath(root)
        let resolved = try realPathAllowingMissingLeaf(path)
        let prefix = realRoot.hasSuffix("/") ? realRoot : realRoot + "/"
        guard resolved == realRoot || resolved.hasPrefix(prefix) else {
            let origin = source.map { ", from \($0)," } ?? ""
            throw PeripheryError.usageError("\(path.string)\(origin) leads to \(resolved), outside \(realRoot), \(hint)")
        }

        return FilePath(resolved)
    }

    /// The file a link leads to, every link resolved; a dangling link leads to the file its last link names, which
    /// the write then creates.
    private static func linkTarget(of path: FilePath) throws -> FilePath {
        if let resolved = resolve(path) {
            return FilePath(resolved)
        }

        var current = path
        for _ in 0 ..< 32 where isSymbolicLink(current.string) {
            let destination = try FilePath(FileManager.default.destinationOfSymbolicLink(atPath: current.string))
            current = destination.isAbsolute ? destination : current.removingLastComponent().pushing(destination)
        }
        return current.lexicallyNormalized()
    }

    private static func realPath(_ path: FilePath) throws -> String {
        guard let resolved = resolve(path) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path.string])
        }

        return resolved
    }

    private static func resolve(_ path: FilePath) -> String? {
        guard let resolved = realpath(path.isEmpty ? "." : path.string, nil) else { return nil }

        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// A missing file, or a dangling link, resolves through its directory: the write replaces it there.
    private static func realPathAllowingMissingLeaf(_ path: FilePath) throws -> String {
        if let resolved = resolve(path) {
            return resolved
        }
        guard let leaf = path.lastComponent else { return try realPath(path) }

        let parent = try realPath(path.removingLastComponent())
        return parent.hasSuffix("/") ? parent + leaf.string : parent + "/" + leaf.string
    }
}
