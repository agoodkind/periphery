import Foundation
import SystemPackage

public enum PeripheryError: Error, LocalizedError, CustomStringConvertible {
    case shellCommandFailed(cmd: [String], status: Int32, output: String)
    case shellCommandKilled(cmd: [String], signal: Int32, output: String)
    case executableNotFound(name: String, searchPath: [String])
    case usageError(String)
    /// A configuration file of the format 2 with problems: each is `file:line:column: message`, all found before
    /// anything is built.
    case invalidConfigurationFile(problems: [String])
    case notInGitWorkTree(path: String)
    case unknownGitRef(ref: String)
    case underlyingError(Error)
    case invalidScheme(name: String, project: String)
    case sourceGraphIntegrityError(message: String)
    case guidedSetupError(message: String)
    case updateCheckError(message: String)
    case xcodebuildNotConfigured
    case pathDoesNotExist(path: String)
    case projectNotFound(path: String)
    case foundIssues(count: Int)
    case staleBaselineEntries(count: Int)
    case packageError(message: String)
    case swiftVersionParseError(fullVersion: String)
    case swiftVersionUnsupportedError(version: String, minimumVersion: String)
    case jsonDeserializationError(error: Error, json: String)
    case indexStoreNotFound(derivedDataPath: String)
    case indexStoreNotFoundAfterSkippedBuild(tried: [String])
    case spmIndexStoreNotFound(tried: [String])
    case spmConfigurationNotIndexed(configuration: String, tried: [String])
    case changeCurrentDirectoryFailed(FilePath)
    case noIndexedSourceFiles(fileCount: Int, indexStorePaths: [String])
    case outdatedIndexData(message: String)
    case unreadableIndexUnits(message: String)
    case incompleteIndexCoverage(message: String)
    case emptyIndexStore(indexStorePaths: [String])
    case derivedDataPathNotFound(derivedDataPath: String)
    case derivedDataPathNotADirectory(derivedDataPath: String)
    case derivedDataIndexStoreNotFound(derivedDataPath: String, tried: [String])
    case indexBuiltFromNotInGitWorkTree(path: String)
    case indexBuiltFromUnknownRevision(revision: String, repository: String, message: String)
    case variantBuildFailed(variant: String, scheme: String, underlying: Error)
    case variantIndexStoreNotFound(missing: [(variant: String, derivedDataPath: String)])
    case packageVariantBuildFailed(variant: String, underlying: Error)
    case unreadableBuildSettings(detail: String?)
    case variantConfigurationsAllWithoutProjectConfigurations
    case verificationBuildUnsupported(project: String)
    case verificationBuildFailed(cmd: [String], logTail: String)
    /// `fix --apply` left files holding their fixes; exits with `ExitCodes.fixLeftFilesModifiedStatus`.
    case fixLeftFilesModified(reason: String, paths: [String])

    public var errorDescription: String? {
        switch self {
        case let .shellCommandFailed(cmd, status, output):
            let joinedCmd = cmd.shellQuoted
            return "Shell command '\(joinedCmd)' returned exit status '\(status)':\n\(output)"
        case let .shellCommandKilled(cmd, signal, output):
            let joinedCmd = cmd.shellQuoted
            let name = Self.signalName(signal).map { " (\($0))" } ?? ""
            let hint = signal == SIGKILL ? ", possibly out of memory" : ""
            return "Shell command '\(joinedCmd)' was killed by signal \(signal)\(name)\(hint):\n\(output)"
        case let .executableNotFound(name, searchPath):
            if name.isEmpty {
                return "Cannot run an empty command."
            }
            return "Executable '\(name)' not found in PATH: \(searchPath.joined(separator: ":"))"
        case let .usageError(message):
            return message
        case let .invalidConfigurationFile(problems):
            return problems.joined(separator: "\n")
        case let .notInGitWorkTree(path):
            return "The '--changed-since' option needs a git work tree, but '\(path)' is not inside one."
        case let .unknownGitRef(ref):
            return "The '--changed-since' ref '\(ref)' does not name a commit in this repository. Fetch it first (CI checkouts are often shallow) or pass another ref."
        case let .underlyingError(error):
            return describe(error)
        case let .invalidScheme(name, project):
            return "Scheme '\(name)' does not exist in '\(project)'."
        case let .sourceGraphIntegrityError(message):
            return message
        case let .guidedSetupError(message):
            return "\(message). Please refer to the documentation for instructions on configuring periphery manually - https://github.com/agoodkind/periphery/blob/main/docs/configuration.md"
        case let .updateCheckError(message):
            return message
        case .xcodebuildNotConfigured:
            return "Xcode is not configured for command-line use. Please run 'sudo xcode-select -s /Applications/Xcode.app'."
        case let .pathDoesNotExist(path):
            return "No such file or directory: \(path)."
        case let .projectNotFound(path):
            return "No Xcode project or workspace found at \(path)."
        case let .foundIssues(count):
            return "Found \(count) \(count > 1 ? "issues" : "issue")."
        case let .staleBaselineEntries(count):
            return "Found \(count) stale baseline \(count > 1 ? "entries" : "entry"), run with '--prune-baseline' to remove \(count > 1 ? "them" : "it")."
        case let .packageError(message):
            return message
        case let .swiftVersionParseError(fullVersion):
            return "Failed to parse Swift version from: \(fullVersion)"
        case let .swiftVersionUnsupportedError(version, minimumVersion):
            return "This version of periphery only supports Swift >= \(minimumVersion), you're using \(version)."
        case let .jsonDeserializationError(error, json):
            return "JSON deserialization failed: \(describe(error))\nJSON:\n\(json)"
        case let .indexStoreNotFound(derivedDataPath):
            return "Failed to find index datastore at path: \(derivedDataPath)"
        case let .indexStoreNotFoundAfterSkippedBuild(tried):
            let paths = tried.map { "\n  - \($0)" }.joined()
            return "Failed to locate the index store while '--skip-build' is set. Looked in:\(paths)\nBuild the project first (in Xcode or with 'periphery scan' without '--skip-build'), or pass the location of the index store with '--index-store-path'."
        case let .spmIndexStoreNotFound(tried):
            let paths = tried.map { "\n  - \($0)" }.joined()
            return "Failed to locate the SwiftPM index store. Looked for a 'v5' directory in:\(paths)\nBuild the package first (e.g. 'swift build --build-tests'), or pass the location of the index store with '--index-store-path'."
        case let .spmConfigurationNotIndexed(configuration, tried):
            let paths = tried.map { "\n  - \($0)" }.joined()
            return "No index store of the '\(configuration)' configuration. Looked for a 'v5' directory in:\(paths)\n" +
                "SwiftPM indexes only debug builds: the 'swiftbuild' build system keeps one index store for every configuration, " +
                "written by debug builds only, so reading it would scan the debug build instead. To scan the '\(configuration)' configuration, " +
                "remove '-c \(configuration)' from the build arguments and pass '--every-variant --variant-configurations \(configuration)', " +
                "which builds it with an index store of its own, or pass the index store of a '\(configuration)' build with '--index-store-path'."
        case let .changeCurrentDirectoryFailed(path):
            return "Failed to change current directory to: \(path)"
        case let .noIndexedSourceFiles(fileCount, indexStorePaths):
            let paths = indexStorePaths.map { "\n  - \($0)" }.joined()
            return "None of the \(fileCount) source file(s) of the scanned targets have index data, so no results can be reported. Index store(s):\(paths)\nThe index store is probably stale or was produced by a different build; rebuild the project and make sure '--index-store-path' points to its index store."
        case let .outdatedIndexData(message):
            return message
        case let .unreadableIndexUnits(message):
            return message
        case let .incompleteIndexCoverage(message):
            return message
        case let .emptyIndexStore(indexStorePaths):
            let paths = indexStorePaths.map { "\n  - \($0)" }.joined()
            return "The index store(s) hold no unit for an existing source file, so no results can be reported. Index store(s):\(paths)\nBuild the project first, and make sure the index store paths point to the index store of that build."
        case let .derivedDataPathNotFound(derivedDataPath):
            return "The DerivedData directory given to '--derived-data-path' does not exist: \(derivedDataPath)"
        case let .derivedDataPathNotADirectory(derivedDataPath):
            return "The path given to '--derived-data-path' is not a directory: \(derivedDataPath)"
        case let .derivedDataIndexStoreNotFound(derivedDataPath, tried):
            let paths = tried.map { "\n  - \($0)" }.joined()
            return "The DerivedData directory given to '--derived-data-path' has no index store: \(derivedDataPath)\nExpected one of:\(paths)"
        case let .indexBuiltFromNotInGitWorkTree(path):
            return "'--index-built-from' needs a git working tree, but '\(path)' is not inside one."
        case let .indexBuiltFromUnknownRevision(revision, repository, message):
            return "'--index-built-from \(revision)' is not a git revision of \(repository): \(message)"
        case let .variantBuildFailed(variant, scheme, underlying):
            let advice = "If its platform or SDK is not installed, install it in Xcode " +
                "(Settings > Components) or leave the platform out with 'variant_platforms'."
            return variantFailure("Cannot build the variant '\(variant)' of scheme '\(scheme)'", underlying: underlying,
                                  missingToolchainMarkers: Self.missingSDKMarkers, advice: advice)
        case let .variantIndexStoreNotFound(missing):
            if missing.count == 1, let only = missing.first {
                return "No index store for the variant '\(only.variant)' in \(only.derivedDataPath): build it first by scanning without '--skip-build'."
            }
            let variants = missing.map { "'\($0.variant)' in \($0.derivedDataPath)" }.joined(separator: ", ")
            return "No index store for the variants \(variants): build them first by scanning without '--skip-build'."
        case let .packageVariantBuildFailed(variant, underlying):
            let advice = "If its triple or Swift SDK is not installed, install it " +
                "(e.g. 'swift sdk install') or leave the triple out with 'variant_triples'."
            return variantFailure("Cannot build the variant '\(variant)' of the package", underlying: underlying,
                                  missingToolchainMarkers: Self.missingSwiftSDKMarkers, advice: advice)
        case let .unreadableBuildSettings(detail):
            let message = "Cannot read the build settings printed by 'xcodebuild -showBuildSettings'"
            return detail.map { "\(message): \($0)" } ?? "\(message)."
        case .variantConfigurationsAllWithoutProjectConfigurations:
            return "'variant_configurations' is 'all', but the project lists no build configuration: list the configurations to build."
        case let .verificationBuildUnsupported(project):
            return "Cannot rebuild \(project) to verify the fixes: periphery does not build this kind of project."
        case let .verificationBuildFailed(cmd, logTail):
            return "The build verifying the fixes failed: '\(cmd.shellQuoted)':\n\(logTail)"
        case let .fixLeftFilesModified(reason, paths):
            return "\(reason)\nThese files keep their fixes, they could not be restored to their original bytes:\n"
                + paths.map { "  \($0)" }.joined(separator: "\n")
        }
    }

    /// The class of the failure, which gives its exit status with `--exit-codes v2`. No `default`: a new case must be
    /// classified here.
    public var failureClass: FailureClass {
        switch self {
        case .foundIssues, .staleBaselineEntries:
            .findings
        case .usageError, .invalidConfigurationFile, .pathDoesNotExist, .changeCurrentDirectoryFailed,
             .derivedDataPathNotFound, .derivedDataPathNotADirectory:
            .configuration
        case .shellCommandFailed, .shellCommandKilled, .executableNotFound, .notInGitWorkTree, .unknownGitRef,
             .underlyingError, .invalidScheme, .sourceGraphIntegrityError, .guidedSetupError, .updateCheckError,
             .xcodebuildNotConfigured, .projectNotFound, .packageError, .swiftVersionParseError,
             .swiftVersionUnsupportedError, .jsonDeserializationError, .indexStoreNotFound,
             .indexStoreNotFoundAfterSkippedBuild, .spmIndexStoreNotFound, .spmConfigurationNotIndexed,
             .noIndexedSourceFiles, .outdatedIndexData, .unreadableIndexUnits, .incompleteIndexCoverage,
             .emptyIndexStore, .derivedDataIndexStoreNotFound, .indexBuiltFromNotInGitWorkTree,
             .indexBuiltFromUnknownRevision, .variantBuildFailed, .variantIndexStoreNotFound,
             .packageVariantBuildFailed, .unreadableBuildSettings, .variantConfigurationsAllWithoutProjectConfigurations,
             .verificationBuildUnsupported, .verificationBuildFailed, .fixLeftFilesModified:
            .project
        }
    }

    private static func signalName(_ signal: Int32) -> String? {
        switch signal {
        case SIGINT: "SIGINT"
        case SIGTERM: "SIGTERM"
        case SIGKILL: "SIGKILL"
        case SIGABRT: "SIGABRT"
        case SIGSEGV: "SIGSEGV"
        case SIGBUS: "SIGBUS"
        case SIGILL: "SIGILL"
        case SIGTRAP: "SIGTRAP"
        default: nil
        }
    }

    public var description: String {
        errorDescription!
    }

    // MARK: - Private

    private static let missingSDKMarkers = [
        "cannot be located",
        "is not installed",
        "no such sdk",
        "could not find sdk",
    ]

    private static let missingSwiftSDKMarkers = [
        "no swift sdk found",
        "no available swift sdk",
        "unknown target triple",
        "unknown triple",
        "no such sdk",
        "could not find sdk",
    ]

    private static let maxRelayedErrors = 5
    private static let maxRelayedOutputLines = 30

    /// Gives the missing platform advice only when the build output points at a missing toolchain;
    /// otherwise relays the first compiler errors, which belong to the project.
    private func variantFailure(_ title: String, underlying: Error, missingToolchainMarkers: [String], advice: String) -> String {
        let details = describe(underlying)
        let lowercased = details.lowercased()
        // A destination outside the supported platforms of the scheme is a project matter, not a missing SDK.
        let unsupportedPlatform = lowercased.contains("supported platforms")
        if !unsupportedPlatform, missingToolchainMarkers.contains(where: lowercased.contains) {
            return "\(title). \(advice)\n\(details)"
        }

        var errors: [String] = []
        for line in details.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.contains("error:"), !trimmed.hasPrefix("|"), !errors.contains(trimmed) else { continue }

            errors.append(trimmed)
            if errors.count == Self.maxRelayedErrors {
                break
            }
        }
        let hint = "A failure specific to one configuration (e.g. code under '#if DEBUG' used in Release) comes from the project."
        var message = "\(title):"
        if !errors.isEmpty {
            message += "\n" + errors.map { "  \($0)" }.joined(separator: "\n")
        }
        message += "\n\(hint)"
        if details.split(whereSeparator: \.isNewline).count <= Self.maxRelayedOutputLines {
            message += "\n\(details)"
        }
        return message
    }

    /// Shows the error's own message, never its Swift type name.
    private func describe(_ error: Error) -> String {
        if let message = (error as? LocalizedError)?.errorDescription {
            return message
        }

        return String(describing: error)
    }
}
