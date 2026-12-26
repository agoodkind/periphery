import Configuration
import Extensions
import Foundation
import Logger
import ProjectDrivers
import Shared
import SystemPackage
#if canImport(XcodeSupport)
    import XcodeSupport
#endif

/// The checks `config check --check-project` makes on the project the configuration names, read-only and without
/// building: the project exists, the schemes, excluded targets and variant configurations it names are in it.
enum ConfigProjectCheck {
    static func errors(in configuration: Configuration, shell: Shell, logger: Logger) -> [String] {
        do {
            if let path = configuration.project {
                return try xcodeErrors(projectPath: path, configuration: configuration, shell: shell, logger: logger)
            }
            if let path = configuration.genericProjectConfig {
                let absolute: FilePath = .makeAbsolute(path)
                return absolute.exists ? [] : ["The generic project configuration '\(path.string)' does not exist."]
            }
            if configuration.bazel {
                return BazelProjectDriver.isSupported ? [] : ["'bazel' is set, but the project root has no MODULE.bazel or WORKSPACE file."]
            }
            return try packageErrors(configuration: configuration, shell: shell, logger: logger)
        } catch {
            return ["\(error)"]
        }
    }

    /// An error for each name of `names` that is not in `existing`, listing the existing names.
    static func unknownNames(_ names: [String], in existing: Set<String>, kind: String, setting: String) -> [String] {
        let known = existing.sorted()
        return unique(names).filter { !existing.contains($0) }.map { name in
            var message = "'\(setting)' names the \(kind) '\(name)', which the project does not have"
            if let suggestion = closest(to: name, in: known) {
                message += " (did you mean '\(suggestion)'?)"
            }
            let list = known.isEmpty ? "none" : known.map { "'\($0)'" }.joined(separator: ", ")
            return message + ". Existing \(kind)s: \(list)."
        }
    }

    // MARK: - Private

    private static func packageErrors(configuration: Configuration, shell: Shell, logger: Logger) throws -> [String] {
        guard SPM.isSupported else {
            return ["No project to check: the configuration names no 'project' and '\(FilePath.current.string)' has no Package.swift."]
        }

        var errors: [String] = []
        if !configuration.schemes.isEmpty {
            errors.append("'schemes' has no effect with Swift Package Manager projects.")
        }

        let unsupported = configurationEntries(configuration).filter { !["debug", "release", "all"].contains($0.lowercased()) }
        errors += unsupported.map {
            "'variant_configurations' contains '\($0)', but a Swift package builds only the 'debug' and 'release' configurations."
        }

        if !configuration.excludeTargets.isEmpty {
            let description = try SPM.Package(configuration: configuration, shell: shell, logger: logger).load()
            let names = Set(description.targets.flatMap { [$0.name, $0.c99name].compactMap(\.self) })
            errors += unknownNames(configuration.excludeTargets, in: names, kind: "target", setting: "exclude_targets")
        }
        return errors
    }

    private static func xcodeErrors(projectPath: FilePath, configuration: Configuration, shell: Shell, logger: Logger) throws -> [String] {
        let path: FilePath = .makeAbsolute(projectPath)
        guard path.exists else {
            return ["The project '\(projectPath.string)' does not exist."]
        }
        guard ["xcodeproj", "xcworkspace"].contains(path.extension) else {
            return ["The project '\(projectPath.string)' is neither an .xcodeproj nor an .xcworkspace."]
        }

        #if canImport(XcodeSupport)
            let xcodebuild = Xcodebuild(shell: shell, logger: logger)
            let project: XcodeProjectlike
            if path.extension == "xcworkspace" {
                project = try XcodeWorkspace(path: path, xcodebuild: xcodebuild, configuration: configuration, logger: logger, shell: shell)
            } else {
                var loadedProjectPaths: Set<FilePath> = []
                project = try XcodeProject(path: path, loadedProjectPaths: &loadedProjectPaths, xcodebuild: xcodebuild, shell: shell, logger: logger)
            }

            var errors: [String] = []
            if configuration.schemes.isEmpty {
                errors.append("The configuration names no scheme: 'schemes' is required with an Xcode project.")
            } else if !configuration.skipSchemesValidation {
                try xcodebuild.ensureConfigured()
                let schemes = try project.schemes(additionalArguments: configuration.xcodeListArguments)
                errors += unknownNames(configuration.schemes, in: schemes, kind: "scheme", setting: "schemes")
            }

            let targetNames = project.targets.reduce(into: Set<String>()) { result, target in
                result.insert(target.name)
                if let moduleName = target.moduleName {
                    result.insert(moduleName)
                }
            }
            errors += unknownNames(configuration.excludeTargets, in: targetNames, kind: "target", setting: "exclude_targets")

            let requested = configurationEntries(configuration).filter { $0.lowercased() != "all" }
            if !requested.isEmpty {
                let own = project as? XcodeProject
                let projects = Set(project.targets.map(\.project)).union([own].compactMap(\.self))
                let names = Set(projects.flatMap(\.buildConfigurationNames))
                errors += unknownNames(requested, in: names, kind: "build configuration", setting: "variant_configurations")
            }
            return errors
        #else
            return ["Xcode projects require macOS: the project '\(projectPath.string)' cannot be checked on this platform."]
        #endif
    }

    private static func configurationEntries(_ configuration: Configuration) -> [String] {
        unique(configuration.variantConfigurations.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    private static func closest(to name: String, in candidates: [String]) -> String? {
        let maxDistance = min(3, max(1, name.count / 4))
        return candidates
            .map { (name: $0, distance: name.lowercased().editDistance(to: $0.lowercased())) }
            .filter { $0.distance <= maxDistance }
            .min { $0.distance < $1.distance }?.name
    }

    private static func unique(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }
    }
}
