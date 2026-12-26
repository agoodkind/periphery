import Configuration
import Foundation
import Logger
import Shared
import SystemPackage

public final class XcodeProjectSetupGuide: SetupGuideHelpers, SetupGuide {
    private let workspacePaths: Set<FilePath>
    private let projectPaths: Set<FilePath>
    private let configuration: Configuration
    private let shell: Shell
    private let xcodebuild: Xcodebuild

    public convenience init?(configuration: Configuration, shell: Shell, logger: Logger) {
        let excludedDirectories = Self.bazelConvenienceSymlinks()
        let workspacePaths = FilePath
            .glob("**/*.xcworkspace", excludingDirectoryPaths: excludedDirectories, onUnreadableDirectory: logger.warnUnreadableDirectory)
            .filter {
                // Swift Package Manager generates a xcworkspace inside the xcodeproj that isn't useful.
                !$0.string.contains(".xcodeproj/")
            }
        let projectPaths = FilePath.glob("**/*.xcodeproj", excludingDirectoryPaths: excludedDirectories, onUnreadableDirectory: logger.warnUnreadableDirectory)

        if workspacePaths.isEmpty, projectPaths.isEmpty {
            return nil
        }

        self.init(
            workspacePaths: workspacePaths,
            projectPaths: projectPaths,
            configuration: configuration,
            shell: shell,
            logger: logger
        )
    }

    public required init(
        workspacePaths: Set<FilePath>,
        projectPaths: Set<FilePath>,
        configuration: Configuration,
        shell: Shell,
        logger: Logger
    ) {
        self.workspacePaths = workspacePaths
        self.projectPaths = projectPaths
        self.configuration = configuration
        self.shell = shell
        xcodebuild = Xcodebuild(shell: shell, logger: logger)
        super.init(logger: logger)
    }

    public var projectKindName: String {
        "Xcode"
    }

    public func perform() throws -> ProjectKind {
        try xcodebuild.ensureConfigured()

        var project: XcodeProjectlike?

        if let workspacePath = try identifyWorkspace() {
            project = try XcodeWorkspace(
                path: workspacePath,
                xcodebuild: xcodebuild,
                configuration: configuration,
                logger: logger,
                shell: shell
            )
        } else if let projectPath = try identifyProject() {
            var loadedProjectPaths: Set<FilePath> = []
            project = try XcodeProject(
                path: projectPath,
                loadedProjectPaths: &loadedProjectPaths,
                xcodebuild: xcodebuild,
                shell: shell,
                logger: logger
            )
        }

        guard let project else {
            throw PeripheryError.guidedSetupError(message: "Failed to find .xcworkspace or .xcodeproj in current directory")
        }

        let schemes = try filter(
            project.schemes(additionalArguments: configuration.xcodeListArguments),
            project
        ).map(\.self).sorted()

        guard !schemes.isEmpty else {
            throw PeripheryError.guidedSetupError(message: "Found no schemes in '\(project.path.relativeTo(.current))', share or create a scheme in Xcode, then run the guided setup again")
        }

        print(logger.colorize("\nSelect the schemes to build:", .bold))
        print("periphery will scan all files built by your chosen schemes.")
        configuration.schemes = try select(multiple: schemes).selectedValues

        print(logger.colorize("\nDoes this project contain Objective-C code?", .bold))
        let containsObjC = try selectBoolean()

        if containsObjC {
            print(logger.colorize("\nperiphery cannot scan Objective-C code and, as a result, cannot detect Swift types referenced by Objective-C code.", .bold))
            print("To avoid false positives, you have a few options:")
            let retainObjcAccessibleOption = logger.colorize("Assume all types accessible from Objective-C are in use:", .bold) + " This includes public NSObject instances (and their subclasses), as well as any types explicitly annotated with @objc. This approach will eliminate false positives but may also result in a lot of missed unused code."
            let retainObjcAnnotationOption = logger.colorize("Assume only types annotated with @objc are in use:", .bold) + " This option may lead to false positives, but they can be easily corrected by adding the necessary @objc annotations."
            let objcChoice = try select(single: [
                retainObjcAccessibleOption,
                retainObjcAnnotationOption,
                logger.colorize("Do nothing:", .bold) + " Do not assume any Swift types are used in Objective-C code.",
            ])

            if objcChoice == retainObjcAccessibleOption {
                configuration.retainObjcAccessible = true
            } else if objcChoice == retainObjcAnnotationOption {
                configuration.retainObjcAnnotated = true
            }
        }

        return .xcode(projectPath: project.path)
    }

    public var commandLineOptions: [String] {
        var options: [String] = []

        if let project = configuration.project {
            options.append("--project \(project.string.shellQuotedArgument)")
        }

        options.append("--schemes " + configuration.schemes.map(\.shellQuotedArgument).joined(separator: ","))

        if configuration.retainObjcAccessible {
            options.append("--retain-objc-accessible")
        }

        if configuration.retainObjcAnnotated {
            options.append("--retain-objc-annotated")
        }

        return options
    }

    // MARK: - Private

    /// The links that Bazel creates in the workspace. They contain build outputs, not projects of the user.
    private static func bazelConvenienceSymlinks() -> Set<FilePath> {
        let root = FilePath.current.lexicallyNormalized()
        guard root.appending("MODULE.bazel").exists || root.appending("WORKSPACE").exists else { return [] }

        var names = ["bazel-bin", "bazel-out", "bazel-testlogs"]
        if let workspaceName = root.lastComponent?.string {
            names.append("bazel-\(workspaceName)")
        }

        return names.compactMapSet { name in
            let path = root.appending(name)
            guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path.string) else { return nil }

            let target = FilePath.makeAbsolute(destination, relativeTo: root).lexicallyNormalized()
            guard target.components.contains(where: { $0.string == "execroot" }) else { return nil }

            return path
        }
    }

    private func getPodSchemes(in project: XcodeProjectlike) throws -> Set<String> {
        let path = project.sourceRoot.appending("Pods/Pods.xcodeproj")
        guard path.exists else { return [] }

        return try xcodebuild.schemes(
            type: "project",
            path: path.lexicallyNormalized().string,
            additionalArguments: configuration.xcodeListArguments
        )
    }

    private func filter(_ schemes: Set<String>, _ project: XcodeProjectlike) throws -> [String] {
        let podSchemes = try getPodSchemes(in: project)
        return schemes
            .filter { !$0.hasPrefix("Pods-") }
            .filter { !podSchemes.contains($0) }
    }

    /// The menu of workspace or project paths, relative to the current directory and sorted to be stable.
    static func menuOptions(_ paths: Set<FilePath>) -> [String] {
        paths.map { $0.relativeTo(.current).string }.sorted()
    }

    private func identifyWorkspace() throws -> FilePath? {
        var workspacePath: FilePath?

        if workspacePaths.count > 1 {
            print(logger.colorize("Found multiple workspaces, please select the one that defines the schemes for building your project:", .bold))
            let workspace = try select(single: Self.menuOptions(workspacePaths))
            workspacePath = FilePath.makeAbsolute(workspace)
            print("")
        } else {
            workspacePath = workspacePaths.first
        }

        if let workspacePath {
            configuration.project = workspacePath.relativeTo(.current)
            return workspacePath
        }

        return nil
    }

    private func identifyProject() throws -> FilePath? {
        var projectPath: FilePath?

        if projectPaths.count > 1 {
            print(logger.colorize("Found multiple projects, please select the one that defines the schemes for building your project:", .bold))
            let project = try select(single: Self.menuOptions(projectPaths))
            projectPath = FilePath.makeAbsolute(project)
            print("")
        } else {
            projectPath = projectPaths.first
        }

        if let projectPath {
            configuration.project = projectPath.relativeTo(.current)
            return projectPath
        }

        return nil
    }
}
