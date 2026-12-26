import ArgumentParser
import Configuration
import Foundation
import PeripheryKit
import Shared
import SystemPackage

struct BaselineCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "baseline",
        abstract: "Convert a baseline file",
        subcommands: [BaselineMigrateCommand.self]
    )
}

struct BaselineMigrateCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "migrate",
        abstract: "Scan, then convert the baseline given to --baseline to version 3: print the plan, or write it with --apply",
        usage: "periphery baseline migrate --baseline <file> [--apply] [<options>] [-- <build-arguments> ...]",
        discussion: """
        Takes every option of the scan command. A version 1 or 2 baseline holds the ids of declarations, which hide \
        a result of any rule; version 3 holds result ids, which include the rule. Each result that the baseline hides \
        under the current analysis gets an entry of its result id, so that the converted baseline hides the same \
        results. The entries that hide no result are stale: they are listed and dropped. A version 3 baseline is left \
        as it is.
        """
    )

    @OptionGroup(title: "Migrate")
    var migrateOptions: BaselineMigrateOptions

    @OptionGroup
    var scan: ScanArguments

    func validate() throws {
        if scan.projectOptions.setup {
            throw ValidationError("'--setup' cannot be used with 'baseline migrate', run 'scan --setup' first")
        }
        if scan.baselineOptions.writeBaseline != nil || scan.baselineOptions.pruneBaseline == true || scan.baselineOptions.strictBaseline == true {
            throw ValidationError("'baseline migrate' rewrites the file given to '--baseline', it cannot be combined with '--write-baseline', '--prune-baseline' or '--strict-baseline'")
        }
        if scan.resultsOptions.writeResults != nil {
            throw ValidationError("'baseline migrate' does not write results, run 'scan' for '--write-results'")
        }
    }

    func run() throws {
        let prepared = try ScanCommand(arguments: scan).prepareScan(messagesToStderr: true)
        let configuration = prepared.configuration
        let logger = prepared.logger

        guard let baseline = prepared.baseline,
              let path = ScanCommand.OutputPath(configuration.baseline, option: scan.baselineOptions.baseline)
        else {
            throw PeripheryError.usageError("'baseline migrate' requires '--baseline', the file to convert.")
        }

        if baseline.format == .v3 {
            logger.info("\(path.path.string) is already in version 3, nothing to migrate.")
            return
        }

        let output = try Scan(configuration: configuration, logger: logger, swiftVersion: prepared.swiftVersion)
            .perform(project: prepared.project)
        let migration = Baseline.migration(of: baseline, results: output.results, projectRoot: configuration.projectRoot)
        logger.output(Self.plan(of: migration, path: path.path))

        if migrateOptions.apply {
            try ScanCommand.writeBaseline(migration.migrated, to: path.path, configuredIn: path.configuredIn(configuration.projectRoot))
            logger.info("Wrote \(path.path.string) in version 3.")
        } else {
            logger.info("Nothing was written: pass '--apply' to write the version 3 baseline.")
        }
    }

    /// What the migration does to the file: the entries it keeps, and each stale entry it drops.
    static func plan(of migration: BaselineMigration, path: FilePath) -> String {
        let source = migration.source
        let entryCount = migration.migrated.entries.count
        var lines = [
            "\(path.string): version \(source.version), \(count(source.entries.count, "entry", "entries")) → version 3, \(count(entryCount, "entry", "entries")), one per result it hides.",
        ]

        if migration.staleEntries.isEmpty {
            lines.append("No stale entry.")
        } else {
            lines.append("\(count(migration.staleEntries.count, "stale entry matches", "stale entries match")) no result and \(migration.staleEntries.count == 1 ? "is" : "are") dropped:")
            lines += migration.staleEntries.map { entry in
                let detail = [entry.kind, entry.name, entry.file].compactMap(\.self).joined(separator: " ")
                return "  \(entry.id)" + (detail.isEmpty ? "" : " (\(detail))")
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func count(_ count: Int, _ singular: String, _ plural: String) -> String {
        "\(count) \(count == 1 ? singular : plural)"
    }
}

struct BaselineMigrateOptions: ParsableArguments {
    @Flag(help: "Write the version 3 baseline over the file given to '--baseline', instead of printing the plan only")
    var apply: Bool = false
}
