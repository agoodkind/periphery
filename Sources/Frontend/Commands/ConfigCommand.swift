import ArgumentParser
import Configuration

struct ConfigCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "config",
        abstract: "Check the configuration file, migrate it to the format 2, print the configuration in effect, or print its JSON Schema",
        subcommands: [ConfigCheckCommand.self, ConfigMigrateCommand.self, ConfigPrintCommand.self, ConfigSchemaCommand.self]
    )
}

struct ConfigSchemaCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "schema",
        abstract: "Print the JSON Schema (draft-07) of the configuration file"
    )

    @Option(name: .customLong("version"), help: "Format of the configuration file: 1, the format of periphery.schema.json, or 2, the format of 'version: 2' files (4.0 preview) (default: 1)")
    var format: Int = 1

    func validate() throws {
        guard Configuration.supportedVersions.contains(format) else {
            throw ValidationError("'--version' must be 1 or 2, got \(format)")
        }
    }

    func run() throws {
        let configuration = Configuration()
        print(format == 2 ? configuration.jsonSchemaV2() : configuration.jsonSchema(), terminator: "")
    }
}
