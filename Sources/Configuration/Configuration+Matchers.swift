import Extensions
import FilenameMatcher
import Foundation
import SystemPackage

public extension Configuration {
    /// - Parameter debug: Receives the reason file patterns fall back to the platform's case sensitivity.
    func buildFilenameMatchers(debug: (String) -> Void = { _ in }) {
        indexExcludeMatchers = buildFilenameMatchers(with: indexExclude, debug: debug)
        retainFilesMatchers = buildFilenameMatchers(with: retainFiles, debug: debug)
        reportIncludeMatchers = buildFilenameMatchers(with: reportInclude, debug: debug)
        localizedStringCatalogExcludeMatchers = buildFilenameMatchers(with: localizedStringCatalogExclude, debug: debug)
    }

    /// Whether the file is excluded from indexing by `index_exclude`. Generated asset and String Catalog symbols files
    /// are an exception when their analysis is enabled, as they live in excluded build directories.
    func isIndexExcluded(_ path: FilePath) -> Bool {
        isIndexExcluded(path, buildDirectories: [])
    }

    /// Whether the file is excluded from indexing by `index_exclude` or lies in one of `buildDirectories`, which a build
    /// writes to wherever they are, such as the scratch path of a Swift package: neither the dependencies checked out
    /// there nor the sources generated there belong to the project. The files of the `localPackages` outside the root
    /// package are left out as well. Generated symbols files are the same exception.
    func isIndexExcluded(_ path: FilePath, buildDirectories: Set<FilePath>, localPackages: LocalPackages = LocalPackages()) -> Bool {
        guard !isAnalyzedGeneratedAssetSymbolsFile(path), !isAnalyzedGeneratedStringSymbolsFile(path) else { return false }

        let normalizedPath = path.lexicallyNormalized()
        return buildDirectories.contains { normalizedPath.starts(with: $0) }
            || indexExcludeMatchers.anyMatch(filename: path.string)
            || localPackages.leavesOut(path)
    }

    /// Whether an `index_exclude` pattern leaves the file out, outside `buildDirectories` and the `localPackages` left
    /// out: the project's own file, unlike the dependencies and the sources generated there.
    func isIndexExcludedByPattern(_ path: FilePath, buildDirectories: Set<FilePath>, localPackages: LocalPackages = LocalPackages()) -> Bool {
        let normalizedPath = path.lexicallyNormalized()
        return !buildDirectories.contains { normalizedPath.starts(with: $0) }
            && isIndexExcluded(path, buildDirectories: [])
            && !localPackages.leavesOut(path)
    }

    func buildFilenameMatchers(with patterns: [String], debug: (String) -> Void = { _ in }) -> [FilenameMatcher] {
        let pwd = FilePath.current.string
        let caseSensitive: Bool
        do {
            caseSensitive = try Self.volumeIsCaseSensitive(at: pwd)
        } catch {
            caseSensitive = Self.platformDefaultCaseSensitivity
            debug("Cannot read the case sensitivity of the volume at \(pwd) (\(error)); file patterns match \(caseSensitive ? "case-sensitively" : "case-insensitively").")
        }
        return patterns.map { FilenameMatcher(relativePattern: $0, to: pwd, caseSensitive: caseSensitive) }
    }

    /// Whether the volume holding `path` distinguishes names by case.
    /// - Throws: When the volume does not report its case sensitivity.
    static func volumeIsCaseSensitive(at path: String) throws -> Bool {
        #if canImport(Darwin)
            let values = try URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            guard let value = values.volumeSupportsCaseSensitiveNames else {
                throw VolumeCaseSensitivityUnavailable(path: path)
            }

            return value
        #else
            // Foundation on Linux does not report this resource value; Linux file systems are case-sensitive.
            return true
        #endif
    }

    struct VolumeCaseSensitivityUnavailable: Error, CustomStringConvertible {
        public let path: String
        public var description: String {
            "the volume at \(path) does not report whether names are case-sensitive"
        }
    }

    /// Used when the volume cannot be queried: case-insensitive on Apple platforms, case-sensitive elsewhere.
    static var platformDefaultCaseSensitivity: Bool {
        #if canImport(Darwin)
            false
        #else
            true
        #endif
    }
}
