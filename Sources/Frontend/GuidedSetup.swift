import Configuration
import Extensions
import Foundation
import Logger
import Shared
import SystemPackage

#if canImport(XcodeSupport)
    import XcodeSupport
#endif

final class GuidedSetup: SetupGuideHelpers {
    private let configuration: Configuration
    private let shell: Shell

    required init(configuration: Configuration, shell: Shell, logger: Logger) {
        self.configuration = configuration
        self.shell = shell
        super.init(logger: logger)
    }

    func perform() throws -> Project {
        print(logger.colorize("Welcome to Periphery!", .boldGreen))
        print("This guided setup will help you select the appropriate configuration for your project.\n")

        var projectGuides: [SetupGuide] = []

        if let guide = SPMProjectSetupGuide.detect(logger: logger) {
            projectGuides.append(guide)
        }

        #if canImport(XcodeSupport)
            if let guide = XcodeProjectSetupGuide(configuration: configuration, shell: shell, logger: logger) {
                projectGuides.append(guide)
            }
        #endif

        if let guide = BazelProjectSetupGuide.detect(logger: logger) {
            projectGuides.append(guide)
        }

        var projectGuide_: SetupGuide?

        if projectGuides.count > 1 {
            print(logger.colorize("Select which project to use:", .bold))
            let kindName = try select(single: projectGuides.map(\.projectKindName))
            projectGuide_ = projectGuides.first { $0.projectKindName == kindName }
            print("")
        } else if let singleGuide = projectGuides.first {
            print(logger.colorize("*", .boldGreen) + " Detected \(singleGuide.projectKindName) project")
            projectGuide_ = singleGuide
        }

        guard let projectGuide = projectGuide_ else {
            throw PeripheryError.usageError("No Swift package or Xcode project found in '\(FileManager.default.currentDirectoryPath)'. For Xcode projects use the '--project' option, for SPM projects change to the directory containing the Package.swift, and for other build systems use '--generic-project-config'.")
        }

        print(logger.colorize("*", .boldGreen) + " Inspecting project...")

        let kind = try projectGuide.perform()
        let project = Project(kind: kind, configuration: configuration, shell: shell, logger: logger)

        let commonGuide = CommonSetupGuide(configuration: configuration, logger: logger)
        try commonGuide.perform()

        let options = projectGuide.commandLineOptions + commonGuide.commandLineOptions
        var shouldSave = false

        if configuration.hasNonDefaultValues {
            shouldSave = try confirmSave(to: Configuration.defaultConfigurationFile)

            if shouldSave {
                try configuration.save()
            }
        }

        print(logger.colorize("\n*", .boldGreen) + " Executing command:")
        print(logger.colorize(formatScanCommand(options: options, didSave: shouldSave) + "\n", .bold))

        return project
    }

    func confirmSave(to path: FilePath) throws -> Bool {
        print(logger.colorize("\nSave configuration to \(path)?", .bold))
        guard try selectBoolean() else { return false }
        guard path.exists else { return true }

        print(logger.colorize("\n\(path) already exists, overwrite it?", .bold) + " Answering no keeps it unchanged.")
        return try selectBoolean(default: false)
    }

    // MARK: - Private

    private func formatScanCommand(options: [String], didSave: Bool) -> String {
        let bareCommand = "periphery scan"

        if didSave {
            return bareCommand
        }

        let parts = [bareCommand] + options

        if options.count > 1 {
            return parts.joined(separator: " \\\n  ")
        }

        return parts.joined(separator: " ")
    }
}
