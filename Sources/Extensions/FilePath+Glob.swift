//  Created by Eric Firestone on 3/22/16.
//  Copyright © 2016 Square, Inc. All rights reserved.
//  Released under the Apache v2 License.
//
//  Adapted from https://gist.github.com/blakemerryman/76312e1cbf8aec248167
//  Adapted from https://gist.github.com/efirestone/ce01ae109e08772647eb061b3bb387c3

import Foundation
import SystemPackage

public extension FilePath {
    /// - Parameter onUnreadableDirectory: Called for each directory whose contents cannot be listed while expanding
    ///   a globstar; its files are missing from the result. Callers pass `Logger.warnUnreadableDirectory`.
    /// - Parameter excludingDirectoryPaths: Directories that a globstar does not search.
    static func glob(
        _ pattern: String,
        excludingDirectoryPaths: Set<FilePath> = [],
        onUnreadableDirectory: @escaping (FilePath, any Error) -> Void
    ) -> Set<FilePath> {
        let absolutePattern = FilePath(pattern).isRelative ? "\(FilePath.current.string)/\(pattern)" : pattern

        return Glob(
            pattern: absolutePattern,
            excludedDirectories: [".build", "node_modules", ".gems", "gems", ".swiftpm"],
            excludedDirectoryPaths: excludingDirectoryPaths.mapSet { $0.lexicallyNormalized().string },
            onUnreadableDirectory: onUnreadableDirectory
        ).paths.mapSet { FilePath($0).lexicallyNormalized() }
    }

    static func unreadableDirectoryMessage(_ path: FilePath, _ error: any Error) -> String {
        "Cannot list directory '\(path.string)', its files are skipped: \(error.localizedDescription)"
    }
}

/// Finds files on the file system using Bash v4 style pattern matching.
///    - A double globstar (`**`) causes recursive matching in subdirectories.
///    - Files from the root directory of the globstar are also included.
///      For example, with the pattern `dir/**/*.ext` the file `dir/file.ext` is also included.
///    - When the pattern ends with a trailing slash, only directories are matched.
private final class Glob {
    private let excludedDirectories: [String]
    private let excludedDirectoryPaths: Set<String>
    private let onUnreadableDirectory: (FilePath, any Error) -> Void
    private var isDirectoryCache: [String: Bool] = [:]

    var paths: Set<String> = []

    init(
        pattern: String,
        excludedDirectories: [String],
        excludedDirectoryPaths: Set<String>,
        onUnreadableDirectory: @escaping (FilePath, any Error) -> Void
    ) {
        self.excludedDirectories = excludedDirectories
        self.excludedDirectoryPaths = excludedDirectoryPaths
        self.onUnreadableDirectory = onUnreadableDirectory

        let hasTrailingGlobstarSlash = pattern.hasSuffix("**/")
        let includeFiles = !hasTrailingGlobstarSlash
        let patterns = expandGlobstar(pattern: pattern)

        for pattern in patterns {
            var gt = glob_t()

            if executeGlob(pattern: pattern, gt: &gt) {
                populateFiles(gt: gt, includeFiles: includeFiles)
            }

            globfree(&gt)
        }

        clearCaches()
    }

    // MARK: - Private

    private func executeGlob(pattern: UnsafePointer<CChar>, gt: UnsafeMutablePointer<glob_t>) -> Bool {
        glob(pattern, GLOB_TILDE | GLOB_BRACE | GLOB_MARK, nil, gt) == 0
    }

    private func expandGlobstar(pattern: String) -> [String] {
        expandGlobstar(base: nil, remainder: pattern)
    }

    /// Expands `**` globstar components in `remainder`, relative to the already-resolved `base`
    /// directory. `base` is a concrete path and is never re-examined for globstars, so a directory
    /// literally named `**`or starting with `**` is treated as a literal rather than triggering
    /// unbounded recursion.
    private func expandGlobstar(base: URL?, remainder: String) -> [String] {
        let components = remainder.components(separatedBy: "/")

        guard let globstarIndex = components.firstIndex(of: "**") else {
            return [resolve(base: base, remainder: remainder)]
        }

        let beforeGlobstar = components[..<globstarIndex].joined(separator: "/")
        let afterGlobstar = components[(globstarIndex + 1)...].joined(separator: "/")
        let searchRoot = resolve(base: base, remainder: beforeGlobstar)

        let directories: [URL] = if FileManager.default.fileExists(atPath: searchRoot) {
            exploreDirectories(url: URL(fileURLWithPath: searchRoot), visited: [])
        } else {
            []
        }

        var results = [String]()

        // Include the globstar root directory ("dir/") in a pattern like "dir/**" or "dir/**/"
        if afterGlobstar.isEmpty {
            results.append(searchRoot)
        }

        let tail = afterGlobstar.isEmpty ? "*" : afterGlobstar

        for directory in directories {
            // Recursion!
            results.append(contentsOf: expandGlobstar(base: directory, remainder: tail))
        }

        return results
    }

    private func resolve(base: URL?, remainder: String) -> String {
        guard let base else { return remainder }

        let literalBase = Self.escapingGlobMetacharacters(in: FilePath(base.path).lexicallyNormalized().string)
        guard !remainder.isEmpty else { return literalBase }

        return literalBase.hasSuffix("/") ? "\(literalBase)\(remainder)" : "\(literalBase)/\(remainder)"
    }

    /// `base` is a concrete directory, so its glob(3) metacharacters (including braces, see `GLOB_BRACE`) are
    /// escaped and a directory such as `App [beta]` matches itself.
    private static func escapingGlobMetacharacters(in path: String) -> String {
        path.reduce(into: "") { result, character in
            if "\\*?[]{}".contains(character) {
                result.append("\\")
            }
            result.append(character)
        }
    }

    /// Lists `url` and its subdirectories. Symbolic links are followed, but a directory already on the current
    /// path (by device and inode) is not entered again, so a link to an ancestor cannot recurse forever.
    private func exploreDirectories(url: URL, visited: Set<DirectoryIdentity>) -> [URL] {
        guard let identity = DirectoryIdentity(path: url.path), !visited.contains(identity) else {
            return []
        }

        let visited = visited.union([identity])

        let subPaths: [String]
        do {
            subPaths = try FileManager.default.contentsOfDirectory(atPath: url.path)
        } catch {
            onUnreadableDirectory(FilePath(url.path), error)
            subPaths = []
        }

        let subURLs = subPaths.flatMap { subPath -> [URL] in
            if excludedDirectories.contains(subPath) {
                return []
            }

            let subPathURL = url.appendingPathComponent(subPath, isDirectory: true)

            if excludedDirectoryPaths.contains(FilePath(subPathURL.path).lexicallyNormalized().string) {
                return []
            }

            guard isDirectory(path: subPathURL.path) else {
                return []
            }

            return exploreDirectories(url: subPathURL, visited: visited)
        }

        return [url] + subURLs
    }

    private struct DirectoryIdentity: Hashable {
        let device: UInt64
        let inode: UInt64

        init?(path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }

            device = UInt64(info.st_dev)
            inode = UInt64(info.st_ino)
        }
    }

    private func isDirectory(path: String) -> Bool {
        if let isDirectory = isDirectoryCache[path] {
            return isDirectory
        }

        var isDirectoryBool = ObjCBool(false)
        let isDirectory = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectoryBool) && isDirectoryBool.boolValue
        isDirectoryCache[path] = isDirectory

        return isDirectory
    }

    private func clearCaches() {
        isDirectoryCache.removeAll()
    }

    private func populateFiles(gt: glob_t, includeFiles: Bool) {
        #if os(macOS)
            let matches = Int(gt.gl_matchc)
        #else
            let matches = Int(gt.gl_pathc)
        #endif
        for i in 0 ..< matches {
            if let path = String(validatingCString: gt.gl_pathv[i]!) {
                if !includeFiles, !isDirectory(path: path) {
                    continue
                }

                paths.insert(path)
            }
        }
    }
}
