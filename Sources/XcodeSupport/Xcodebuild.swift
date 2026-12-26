import Foundation
import Logger
import Shared
import Synchronization
import SystemPackage

public final class Xcodebuild {
    public let shell: Shell
    let logger: Logger
    /// The directory holding the DerivedData folders; `nil` uses the periphery cache directory.
    public let cacheDirectory: FilePath?

    public required init(shell: Shell, logger: Logger, cacheDirectory: FilePath? = nil) {
        self.shell = shell
        self.logger = logger
        self.cacheDirectory = cacheDirectory
    }

    func resolvedCacheDirectory() throws -> FilePath {
        if let cacheDirectory {
            return cacheDirectory
        }
        return try Constants.cachePath()
    }

    private static let cachedVersion = Mutex<String?>(nil)

    public func version() throws -> String {
        if let version = Self.cachedVersion.withLock({ $0 }) {
            return version
        }

        let version = try shell.exec(["xcodebuild", "-version"]).trimmed
        Self.cachedVersion.withLock { $0 = version }
        return version
    }

    public func ensureConfigured() throws {
        // Runs the command even when the version is cached: this is the check that xcodebuild works.
        let version: String
        do {
            version = try shell.exec(["xcodebuild", "-version"]).trimmed
        } catch PeripheryError.executableNotFound {
            throw PeripheryError.xcodebuildNotConfigured
        } catch let PeripheryError.shellCommandFailed(_, _, output) where output.contains("requires Xcode") {
            throw PeripheryError.xcodebuildNotConfigured
        }
        Self.cachedVersion.withLock { $0 = version }
        logger.debug(version)
    }

    @discardableResult
    public func build(project: XcodeProjectlike, scheme: String, allSchemes: [String], additionalArguments: [String] = []) throws -> String {
        try shell.exec(buildCommand(project: project, scheme: scheme, allSchemes: allSchemes, additionalArguments: additionalArguments))
    }

    /// The `xcodebuild` command that `build` runs, which `--print-commands` prints.
    public func buildCommand(project: XcodeProjectlike, scheme: String, allSchemes: [String], additionalArguments: [String] = []) throws -> [String] {
        try Self.validateUserArguments(additionalArguments, setting: "build_arguments")

        return try [
            "xcodebuild",
            "-\(project.type)", project.path.lexicallyNormalized().string,
            "-scheme", scheme,
            "-parallelizeTargets",
            "-derivedDataPath", derivedDataPath(for: project, schemes: allSchemes, buildArguments: additionalArguments).string,
        ] + Self.codeCoverageArguments(userArguments: additionalArguments) + [
            "-quiet",
            "build-for-testing",
            "CODE_SIGNING_ALLOWED=NO",
            "ENABLE_BITCODE=NO",
            "DEBUG_INFORMATION_FORMAT=dwarf",
            "COMPILER_INDEX_STORE_ENABLE=YES",
            "INDEX_ENABLE_DATA_STORE=YES",
        ] + additionalArguments
    }

    /// The `xcodebuild` command of `buildCommand` without index store, building without tests unless `buildTests`, to
    /// verify that fixes leave the project building. xcodebuild refuses `-enableCodeCoverage` in a build without tests,
    /// where a build setting takes its place.
    public func verificationBuildCommand(project: XcodeProjectlike, scheme: String, allSchemes: [String], additionalArguments: [String] = [], buildTests: Bool) throws -> [String] {
        let replacements = [
            "build-for-testing": buildTests ? "build-for-testing" : "build",
            "COMPILER_INDEX_STORE_ENABLE=YES": "COMPILER_INDEX_STORE_ENABLE=NO",
            "INDEX_ENABLE_DATA_STORE=YES": "INDEX_ENABLE_DATA_STORE=NO",
        ]
        let command = try buildCommand(project: project, scheme: scheme, allSchemes: allSchemes, additionalArguments: additionalArguments)
        let ownArguments = command.dropLast(additionalArguments.count).map { replacements[$0] ?? $0 }
        guard !buildTests else { return ownArguments + additionalArguments }

        let coverageSettings = additionalArguments.contains(Self.codeCoverageOption) ? [] : ["CLANG_COVERAGE_MAPPING=NO"]
        return Self.removingCodeCoverageOption(from: ownArguments) + coverageSettings + Self.removingCodeCoverageOption(from: additionalArguments)
    }

    /// The SDK names each target the scheme builds supports, by target name, as xcodebuild resolves them with the
    /// build arguments, `.xcconfig` files included: `SUPPORTED_PLATFORMS`, else the SDK of `SDKROOT`.
    public func supportedSDKs(project: XcodeProjectlike, scheme: String, additionalArguments: [String] = []) throws -> [String: Set<String>] {
        try Self.validateUserArguments(additionalArguments, setting: "build_arguments")

        let output = try shell.exec([
            "xcodebuild",
            "-\(project.type)", project.path.lexicallyNormalized().string,
            "-scheme", scheme,
            "-showBuildSettings",
            "-json",
        ] + Self.removingCodeCoverageOption(from: additionalArguments))
        return try Self.supportedSDKs(showBuildSettingsOutput: output)
    }

    static func supportedSDKs(showBuildSettingsOutput output: String) throws -> [String: Set<String>] {
        struct Entry: Decodable {
            let target: String
            let buildSettings: [String: String]
        }

        // xcodebuild may print notes before the JSON array.
        guard let start = output.firstIndex(of: "["), let data = output[start...].data(using: .utf8) else {
            throw PeripheryError.unreadableBuildSettings(detail: nil)
        }

        let entries: [Entry]
        do {
            entries = try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            throw PeripheryError.unreadableBuildSettings(detail: error.localizedDescription)
        }
        return entries.reduce(into: [:]) { result, entry in
            result[entry.target, default: []].formUnion(sdks(of: entry.buildSettings))
        }
    }

    private static func sdks(of settings: [String: String]) -> Set<String> {
        let supported = settings["SUPPORTED_PLATFORMS"].map { $0.split(whereSeparator: \.isWhitespace).map(String.init) } ?? []
        if !supported.isEmpty {
            return Set(supported)
        }
        guard let root = settings["SDKROOT"], !root.isEmpty else { return [] }

        // A resolved SDKROOT is the path of the SDK, e.g. `.../iPhoneOS18.0.sdk`.
        let name = FilePath(root).lastComponent?.stem ?? root
        return [String(name.lowercased().prefix { !$0.isNumber && $0 != "." })]
    }

    /// removes the DerivedData folder used to build the specified schemes
    public func removeDerivedData(for project: XcodeProjectlike, allSchemes: [String], buildArguments: [String] = []) throws {
        let path = try derivedDataPath(for: project, schemes: allSchemes, buildArguments: buildArguments)
        guard path.exists else { return }

        try FileManager.default.removeItem(atPath: path.string)
    }

    public func indexStorePath(
        project: XcodeProjectlike,
        schemes: [String],
        buildArguments: [String] = [],
        skipBuild: Bool = false,
        xcodeDerivedDataRoot: FilePath = Xcodebuild.defaultXcodeDerivedDataRoot
    ) throws -> FilePath {
        let derivedDataPath = try derivedDataPath(for: project, schemes: schemes, buildArguments: buildArguments)
        let relativePaths = DerivedDataIndexStore.relativeStorePaths
        let pathsToTry = relativePaths.map { derivedDataPath.appending($0) }
        if let path = DerivedDataIndexStore.preferredStore(in: derivedDataPath) {
            return path
        }

        guard skipBuild else {
            throw PeripheryError.indexStoreNotFound(derivedDataPath: derivedDataPath.string)
        }

        // With --skip-build, periphery' own DerivedData is never populated, so fall back to the one Xcode uses.
        let projectName = project.path.lexicallyNormalized().lastComponent?.stem ?? ""
        let xcodeCandidates = xcodeDerivedDataFolders(named: projectName, in: xcodeDerivedDataRoot)
            .filter { belongs($0, to: project) }
            .flatMap { folder in relativePaths.map { folder.appending($0) } }
            .filter(\.exists)
            .sorted { modificationDate($0) > modificationDate($1) }

        guard let path = xcodeCandidates.first else {
            let tried = pathsToTry.map(\.string) + [xcodeDerivedDataRoot.appending("\(projectName)-*/Index.noindex/DataStore").string]
            throw PeripheryError.indexStoreNotFoundAfterSkippedBuild(tried: tried)
        }

        logger.info("Build skipped, using the index store from Xcode's DerivedData: \(path.string)")
        return path
    }

    public static var defaultXcodeDerivedDataRoot: FilePath {
        FilePath(NSHomeDirectory()).appending("Library/Developer/Xcode/DerivedData")
    }

    private func xcodeDerivedDataFolders(named projectName: String, in root: FilePath) -> [FilePath] {
        guard !projectName.isEmpty, root.exists else { return [] }

        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: root.string)
        } catch {
            logger.warn("Cannot read Xcode's DerivedData folder \(root.string): \(error.localizedDescription)")
            return []
        }

        // Xcode names folders `<ProjectName>-<hash>`; require the dash so `Foo` does not match `FooBar-<hash>`.
        return names.filter { $0.hasPrefix(projectName + "-") }.map { root.appending($0) }
    }

    /// Xcode records the opened project or workspace under `WorkspacePath` in the `info.plist` of each DerivedData
    /// folder; worktrees, clones and other projects with the same name share the folder name prefix.
    private func belongs(_ folder: FilePath, to project: XcodeProjectlike) -> Bool {
        let plistPath = folder.appending("info.plist")
        guard let data = FileManager.default.contents(atPath: plistPath.string) else {
            logger.debug("Ignoring Xcode DerivedData without info.plist: \(folder.string)")
            return false
        }

        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        } catch {
            logger.debug("Ignoring Xcode DerivedData with an unreadable info.plist: \(folder.string)")
            return false
        }

        guard let workspacePath = (plist as? [String: Any])?["WorkspacePath"] as? String else { return false }

        let matches = resolvedPath(workspacePath) == resolvedPath(project.path.lexicallyNormalized().string)
        if !matches {
            logger.debug("Ignoring Xcode DerivedData of another workspace (\(workspacePath)): \(folder.string)")
        }
        return matches
    }

    private func resolvedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func modificationDate(_ path: FilePath) -> Date {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path.string)
            return attributes[.modificationDate] as? Date ?? .distantPast
        } catch {
            logger.debug("Cannot read the modification date of \(path.string): \(error.localizedDescription)")
            return .distantPast
        }
    }

    func schemes(project: XcodeProjectlike, additionalArguments: [String]) throws -> Set<String> {
        try schemes(
            type: project.type,
            path: project.path.lexicallyNormalized().string,
            additionalArguments: additionalArguments
        )
    }

    func schemes(type: String, path: String, additionalArguments: [String]) throws -> Set<String> {
        try Self.validateUserArguments(additionalArguments, setting: "xcode_list_arguments")

        let xcodebuild = try [
            "xcodebuild",
            "-\(type)", path,
            "-list",
            "-json",
            // since `xcodebuild -list` performs package resolution (meaning that it needs a DerivedData folder),
            // but doesn't support `-derivedDataPath`, we instead use `-IDECustomDerivedDataLocation=<path>`.
            // the difference between the two is that the former points to the specific folder xcodebuild will use
            // for its build output, whereas the latter points to the parent folder.
            // i.e., `-IDECustomDerivedDataLocation=<path>` is effectively identical to
            // `-derivedDataPath <path>/<xcode-default-hashed-folder-name>`.
            // this is not a problem, since we still can scope the folders on a per-project
            // and per-xcode-version level; the actual contents just happen to be one level deeper.
            "-IDECustomDerivedDataLocation=\(derivedDataPath(projectIdentifier: path, schemes: []).string)",
        ] + additionalArguments

        let lines = try shell.exec(xcodebuild).split(separator: "\n").map { String($0).trimmed }

        // xcodebuild may output unrelated warnings, we need to strip them out otherwise
        // JSON parsing will fail.
        let startIndex = lines.firstIndex { $0 == "{" } ?? 0
        var jsonLines = lines.suffix(from: startIndex)

        if let lastIndex = jsonLines.lastIndex(where: { $0 == "}" }) {
            jsonLines = jsonLines.prefix(upTo: lastIndex + 1)
        }

        let jsonString = jsonLines.joined(separator: "\n")

        guard let json = try deserialize(jsonString),
              let details = json[type] as? [String: Any],
              let schemes = details["schemes"] as? [String] else { return [] }

        return Set(schemes)
    }

    // MARK: - Private

    private func deserialize(_ jsonString: String) throws -> [String: Any]? {
        do {
            guard let jsonData = jsonString.data(using: .utf8) else { return nil }

            return try JSONSerialization.jsonObject(with: jsonData, options: []) as? [String: Any]
        } catch {
            throw PeripheryError.jsonDeserializationError(error: error, json: jsonString)
        }
    }

    public func derivedDataPath(for project: XcodeProjectlike, schemes: [String], buildArguments: [String] = []) throws -> FilePath {
        try derivedDataPath(
            projectIdentifier: project.path.lexicallyNormalized().string,
            schemes: schemes,
            buildArguments: buildArguments
        )
    }

    private func derivedDataPath(projectIdentifier: String, schemes: [String], buildArguments: [String] = []) throws -> FilePath {
        // Given a project with two schemes: A and B, a scenario can arise where the index store contains conflicting
        // data. If scheme A is built, then the source file modified and then scheme B built, the index store will
        // contain two records for that source file. One reflects the state of the file when scheme A was built, and the
        // other when B was built. We must therefore key the DerivedData path with the full list of schemes being built.
        // The build arguments (destination, configuration, flags…) change what is compiled and indexed, so they are part
        // of the key too, in the order given. Output and report options are deliberately not inputs: scans that differ
        // only by those share the same incremental build. Nor is the `-enableCodeCoverage NO` periphery adds: it leaves
        // the index unchanged, so `--skip-build` still finds an index built before it was added.
        var name = "DerivedData"
        name += "-\(try version().stableHashHex)"
        name += "-\(projectIdentifier.stableHashHex)"
        if !schemes.isEmpty {
            name += "-\(schemes.sorted().joined(separator: "\n").stableHashHex)"
        }
        if !buildArguments.isEmpty {
            name += "-\(buildArguments.joined(separator: "\n").stableHashHex)"
        }
        return try resolvedCacheDirectory().appending(name)
    }
}
