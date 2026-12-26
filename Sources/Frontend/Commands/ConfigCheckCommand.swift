import ArgumentParser
import Configuration
import CStdio
import Foundation
import Logger
import PeripheryKit
import Shared
import SourceGraph
import SystemPackage

struct ConfigCheckCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "check",
        abstract: "Check the configuration file without scanning: unknown keys, values of the wrong type (errors with their line and column in a 'version: 2' file), invalid 'report_exclude' and 'retain_attributes' entries, baseline and output paths; with '--check-project', also the project the configuration names (it exists, and so do its schemes, excluded targets and variant configurations), without building. Exits with status 1 on any problem; with '--exit-codes v2', 2 on an error, 0 on warnings only, 1 on warnings with '--strict'"
    )

    @Option(help: "Path to the root directory of your project (default: the current directory)", completion: .directory)
    var projectRoot: FilePath?

    @Option(help: "Path to configuration file, relative paths being resolved from '--project-root'. By default periphery looks for .periphery.yml (or .outskirts.yml) in the project root", completion: .file(extensions: ["yml", "yaml"]))
    var config: FilePath?

    @Option(help: "Exit status contract: 'v1' exits with status 1 on any problem; 'v2' exits with 2 on an error (a file that cannot be read, a setting a scan rejects), 0 on warnings only (an unknown key, a value of the wrong type), 1 on warnings with '--strict' (default: v1)")
    var exitCodes: ExitCodes?

    @Flag(help: "With '--exit-codes v2', exit with status 1 on warnings")
    var strict: Bool = false

    @Flag(help: "Also check the project the configuration names, without building: the project or package exists, and so do the schemes, the 'exclude_targets' targets and the 'variant_configurations' build configurations it names. Each mismatch is an error")
    var checkProject: Bool = false

    func run() throws {
        if let exitCodes {
            ExitCodes.selected = exitCodes
        }
        let projectRoot = projectRoot ?? FilePath(FileManager.default.currentDirectoryPath)
        if !FileManager.default.changeCurrentDirectoryPath(projectRoot.string) {
            throw PeripheryError.changeCurrentDirectoryFailed(projectRoot)
        }

        let configuration = Configuration()

        guard let path = try configuration.configurationPath(withUserProvided: config) else {
            let names = Configuration.configurationFileNames.joined(separator: ", ")
            throw PeripheryError.usageError("No configuration file in '\(projectRoot.string)' (looked for \(names)), pass one with '--config'.")
        }

        let logger = Logger(quiet: false, verbose: false, colorMode: .auto, messagesToStderr: true)
        var warnings: [String] = []
        var errors: [String]
        var exitCodes = exitCodes
        // The problems of a `version: 2` file are the scan's own errors; the options are checked once the file is valid.
        do {
            try configuration.load(from: path) { warnings.append($0) }
            // The preview applies as in a scan: its defaults fill the settings left out, its refusals are errors.
            let previewDefaults = PreviewDefaults.apply(to: configuration, projectKind: PreviewDefaults.projectKind(of: configuration))
            if let notice = PreviewDefaults.notice(for: configuration, applied: previewDefaults) {
                fputs(notice + "\n", periphery_stderr())
            }
            if exitCodes == nil, previewDefaults.contains(.exitCodes(.v2)) {
                exitCodes = .v2
                ExitCodes.selected = .v2
            }
            errors = Self.errors(in: configuration)
            let removedOptions = PreviewDefaults.removedOptionsInUse(configuration, noColor: false)
            if !removedOptions.isEmpty {
                errors.append(PreviewDefaults.removedOptionsMessage(removedOptions))
            }
            if checkProject {
                errors += ConfigProjectCheck.errors(in: configuration, shell: ShellImpl(logger: logger), logger: logger)
            }
        } catch let PeripheryError.invalidConfigurationFile(problems) {
            errors = problems
            if exitCodes == nil, !configuration.$exitCodes.isGiven, configuration.preview == .v4 {
                exitCodes = .v2
                ExitCodes.selected = .v2
            }
        }

        warnings.forEach { logger.warn($0) }
        errors.forEach { logger.error($0) }

        let count = warnings.count + errors.count

        guard count > 0 else {
            print("\(path.string): ok")
            return
        }

        let summary = "\(path.string): \(count) \(count > 1 ? "problems" : "problem") found"
        guard exitCodes == .v2 else {
            logger.error(summary)
            throw ExitCode.failure
        }

        if !errors.isEmpty {
            logger.error(summary)
            throw ExitCode(FailureClass.configuration.exitStatus(for: .v2))
        }
        if strict {
            logger.error(summary)
            throw ExitCode(FailureClass.findings.exitStatus(for: .v2))
        }
        logger.warn(summary)
    }

    // MARK: - Private

    /// The checks a scan makes on the loaded configuration before building, each stopping the scan with its error.
    private static func errors(in configuration: Configuration) -> [String] {
        let checks: [() throws -> Void] = [
            { try ScanCommand.validateOptionCombinations(of: configuration) },
            { _ = try ReportExcludeRule.resolve(configuration) },
            { _ = try AttributeRetentionRule.resolve(configuration) },
            { _ = try ScanPreflight.validatePaths(of: configuration) },
        ]

        return checks.compactMap { check in
            do {
                try check()
                return nil
            } catch {
                return "\(error)"
            }
        }
    }
}
