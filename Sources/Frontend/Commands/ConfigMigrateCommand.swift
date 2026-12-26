import ArgumentParser
import Configuration
import Foundation
import Shared
import SystemPackage

struct ConfigMigrateCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "migrate",
        abstract: "Print the configuration file rewritten in the format 2 ('version: 2'), which loads into the same settings, comments kept; with '--apply', write it over the file, which must be inside the project root"
    )

    @Option(help: "Path to the root directory of your project (default: the current directory)", completion: .directory)
    var projectRoot: FilePath?

    @Option(help: "Path to configuration file, relative paths being resolved from '--project-root'. By default periphery looks for .periphery.yml (or .outskirts.yml) in the project root", completion: .file(extensions: ["yml", "yaml"]))
    var config: FilePath?

    @Flag(help: "Write the migrated configuration over the file, atomically, instead of printing it; the file must be inside the project root")
    var apply: Bool = false

    func run() throws {
        let projectRoot = projectRoot ?? FilePath(FileManager.default.currentDirectoryPath)
        if !FileManager.default.changeCurrentDirectoryPath(projectRoot.string) {
            throw PeripheryError.changeCurrentDirectoryFailed(projectRoot)
        }

        guard let path = try Configuration().configurationPath(withUserProvided: config) else {
            let names = Configuration.configurationFileNames.joined(separator: ", ")
            throw PeripheryError.usageError("No configuration file in '\(projectRoot.string)' (looked for \(names)), pass one with '--config'.")
        }

        switch try Configuration.migratedToV2(file: path) {
        case .alreadyVersion2:
            FileHandle.standardError.write(Data("\(path.string) already declares 'version: 2', nothing to migrate\n".utf8))
        case let .migrated(yaml) where apply:
            let hint = "'config migrate --apply' only rewrites a file inside the project root; run it without '--apply' and write the output yourself."
            try OutputFile.writeConfined(Data(yaml.utf8), to: path, within: FilePath.current, hint: hint)
            FileHandle.standardError.write(Data("\(path.string): migrated to version 2\n".utf8))
        case let .migrated(yaml):
            print(yaml, terminator: "")
        }
    }
}
