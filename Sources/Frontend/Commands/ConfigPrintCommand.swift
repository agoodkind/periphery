import ArgumentParser
import Configuration
import Foundation
import Shared
import SystemPackage

struct ConfigPrintCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "print",
        abstract: "Print the configuration in effect as a format 2 ('version: 2') document, whatever the format of the file: extended files and overrides applied, relative paths from the project root; only the settings given or that differ from their default, every setting with '--all'"
    )

    @Option(help: "Path to the root directory of your project (default: the current directory)", completion: .directory)
    var projectRoot: FilePath?

    @Option(help: "Path to configuration file, relative paths being resolved from '--project-root'. By default periphery looks for .periphery.yml (or .outskirts.yml) in the project root", completion: .file(extensions: ["yml", "yaml"]))
    var config: FilePath?

    @Flag(help: "Print every setting, defaults included")
    var all: Bool = false

    @Option(help: "Output format: 'yaml', or 'json', the same document with its keys sorted (default: yaml)")
    var format: ConfigurationPrintFormat = .yaml

    func run() throws {
        let projectRoot = projectRoot ?? FilePath(FileManager.default.currentDirectoryPath)
        if !FileManager.default.changeCurrentDirectoryPath(projectRoot.string) {
            throw PeripheryError.changeCurrentDirectoryFailed(projectRoot)
        }

        let configuration = Configuration()
        var warnings: [String] = []
        try configuration.load(from: config) { warnings.append($0) }

        let printed = try configuration.printedV2(all: all, format: format)
        for warning in warnings + printed.notShown {
            FileHandle.standardError.write(Data("warning: \(warning)\n".utf8))
        }
        print(printed.output, terminator: "")
    }
}

extension ConfigurationPrintFormat: ArgumentParser.ExpressibleByArgument {}
