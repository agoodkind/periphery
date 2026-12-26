import Configuration
import Foundation
import Logger
import PeripheryKit
import Shared
import SystemPackage

/// Checks and adjustments applied to the configuration before the scan starts, so that a mistake costs
/// no build, indexing or analysis.
enum ScanPreflight {
    /// Forces `relativeResults` for the output formats that only work with paths relative to the project root.
    static func applyOutputFormatRequirements(to configuration: Configuration, logger: Logger) {
        guard configuration.outputFormat.requiresRelativePaths, !configuration.relativeResults else { return }

        configuration.relativeResults = true
        logger.contextualized(with: "configuration").debug("'\(configuration.outputFormat.rawValue)' output requires relative paths, enabling '--relative-results'")
    }

    /// Suggests `config migrate` when the configuration file read is of the format 1 (no `version`).
    static func format1Warning(of configuration: Configuration) -> String? {
        configuration.loadedFormat1File.map { "Configuration file '\($0.string)' uses format 1; 'periphery config migrate' writes format 2." }
    }

    /// Describes the options that were given but have no effect with the rest of the configuration.
    static func ignoredOptionWarnings(of configuration: Configuration) -> [String] {
        var warnings: [String] = []

        if configuration.relativeResultsBase != nil, !configuration.relativeResults {
            warnings.append("'--relative-to' only applies to relative result paths; it is ignored without '--relative-results' and with '--format \(configuration.outputFormat.rawValue)'.")
        } else if configuration.relativeResultsBase != nil, configuration.outputFormat.pathsRelativeToProjectRoot {
            warnings.append("'--relative-to' is ignored with '--format \(configuration.outputFormat.rawValue)', whose paths are always relative to the project root.")
        }

        if let project = configuration.project, configuration.genericProjectConfig != nil {
            warnings.append("Both '--project' and '--generic-project-config' are given; scanning the Xcode project '\(project.string)' and ignoring '--generic-project-config'.")
        }

        return warnings
    }

    /// Describes the deprecated options in use, each removed in 4.0; `noColor` is the hidden `--no-color` flag, which
    /// never reaches the configuration.
    static func deprecationWarnings(of configuration: Configuration, noColor: Bool) -> [String] {
        var warnings: [String] = []

        if noColor {
            warnings.append("'--no-color' is deprecated and will be removed in 4.0; use '--color never' instead.")
        }

        if !configuration.externalEncodableProtocols.isEmpty {
            warnings.append("'external_encodable_protocols' ('--external-encodable-protocols') is deprecated and will be removed in 4.0; use 'external_codable_protocols' ('--external-codable-protocols') instead.")
        }

        return warnings
    }

    /// Describes the options that 4.0 stops honouring for the kind of project scanned.
    static func deprecationWarnings(of configuration: Configuration, projectKind: ProjectKind) -> [String] {
        guard case .xcode = projectKind, configuration.$disablePlatformConditionalRetention.isGiven else { return [] }

        // The 4.0 preview's own warning replaces this one.
        guard PreviewDefaults.platformRetentionWarning(for: configuration, projectKind: projectKind) == nil else { return [] }

        return ["'disable_platform_conditional_retention' ('--disable-platform-conditional-retention') has no effect on Xcode projects from periphery 4.0, which scans each platform instead; it stays for Swift packages."]
    }

    /// Checks the baseline and the output destinations, and returns the decoded baseline for filtering.
    static func validatePaths(of configuration: Configuration) throws -> Baseline? {
        try validateBaselineOptions(of: configuration)

        let baseline = try configuration.baseline.map { try loadBaseline(at: $0) }

        if let path = configuration.writeBaseline {
            try validateOutput(path, option: "--write-baseline")
        }

        if let path = configuration.writeResults {
            try validateOutput(path, option: "--write-results")
        }

        return baseline
    }

    // MARK: - Private

    private static func validateBaselineOptions(of configuration: Configuration) throws {
        if configuration.strictBaseline, configuration.baseline == nil {
            throw PeripheryError.usageError("The '--strict-baseline' option requires '--baseline', the file to check.")
        }

        if configuration.pruneBaseline {
            guard configuration.baseline != nil else {
                throw PeripheryError.usageError("The '--prune-baseline' option requires '--baseline', the file to prune.")
            }
            guard configuration.writeBaseline == nil else {
                throw PeripheryError.usageError("The '--prune-baseline' option rewrites the file given to '--baseline', it cannot be combined with '--write-baseline'.")
            }
        }
    }

    private static func loadBaseline(at path: FilePath) throws -> Baseline {
        let normalized = path.lexicallyNormalized()
        var isDirectory: ObjCBool = false

        guard FileManager.default.fileExists(atPath: normalized.string, isDirectory: &isDirectory) else {
            throw unreadable(path, reason: "no such file")
        }
        guard !isDirectory.boolValue else {
            throw unreadable(path, reason: "is a directory")
        }
        guard FileManager.default.isReadableFile(atPath: normalized.string) else {
            throw unreadable(path, reason: "permission denied")
        }

        do {
            return try Baseline.load(from: path)
        } catch let error as PeripheryError {
            throw error
        } catch {
            throw unreadable(path, reason: error.localizedDescription)
        }
    }

    private static func unreadable(_ path: FilePath, reason: String) -> PeripheryError {
        .usageError("--baseline: '\(path.string)' cannot be read (\(reason))")
    }

    private static func validateOutput(_ path: FilePath, option: String) throws {
        let normalized = path.lexicallyNormalized()
        let parent = normalized.removingLastComponent()
        let directory = parent.isEmpty ? "." : parent.string
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: normalized.string, isDirectory: &isDirectory), isDirectory.boolValue {
            throw PeripheryError.usageError("\(option): '\(path.string)' is a directory")
        }

        guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) else {
            throw PeripheryError.usageError("\(option): directory '\(directory)' does not exist")
        }
        guard isDirectory.boolValue else {
            throw PeripheryError.usageError("\(option): directory '\(directory)' is not a directory")
        }
        guard FileManager.default.isWritableFile(atPath: directory) else {
            throw PeripheryError.usageError("\(option): directory '\(directory)' is not writable")
        }
    }
}
