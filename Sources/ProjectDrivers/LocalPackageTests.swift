import Configuration
import Foundation
import Logger
import Shared
import SystemPackage

/// With `report_test_only`, a local Swift package of an Xcode project. The Xcode build compiles the targets of the
/// package that the project uses, but not its test targets, which `swift test` builds and indexes in the scratch path of
/// the package: the scan reads their units from there, with those of the other targets that no scheme builds, so that
/// the modules of the package have no consumer outside the scan.
struct LocalPackageTests: Equatable {
    /// The directory of the package.
    let path: FilePath
    /// The index store of the SwiftPM build of the package, `nil` when the package has not been built.
    let indexStorePath: FilePath?
    /// The modules of the test targets of the package, and those SwiftPM generates to run them.
    let testModules: Set<String>
    /// The modules of the other targets of the package.
    let libraryModules: Set<String>

    /// The modules the scan reads from the SwiftPM index store of the package, those the Xcode index lacks: the test
    /// targets, and the other targets no scheme builds, such as a command-line tool, whose uses of the package count.
    func supplementaryModules(indexedModules: Set<String>) -> Set<String> {
        testModules.union(libraryModules).subtracting(indexedModules)
    }

    /// The modules of the targets other than tests that no scheme builds: the scan reads them for their uses of the
    /// package, but reports nothing located in them.
    func unreportedModules(indexedModules: Set<String>) -> Set<String> {
        libraryModules.subtracting(indexedModules)
    }

    /// The commands `build` runs, one per package that has a `Package.swift`, which `--print-commands` prints.
    static func buildCommands(packagePaths: Set<FilePath>) -> [[String]] {
        packagePaths.sorted(by: { $0.string < $1.string })
            .filter { $0.appending("Package.swift").exists }
            .map { SPM.Package.buildCommand(packagePathArguments: ["--package-path", $0.string], additionalArguments: []) }
    }

    /// Builds the tests of each package with `swift build --build-tests`, which writes the index store `swift test`
    /// writes. A package that fails to build is warned about: the scan reads the index data it has, if any.
    static func build(packagePaths: Set<FilePath>, configuration: Configuration, shell: Shell, logger: Logger) {
        for path in packagePaths.sorted(by: { $0.string < $1.string }) where path.appending("Package.swift").exists {
            if configuration.outputFormat.supportsAuxiliaryOutput {
                let asterisk = logger.colorize("*", .boldGreen)
                logger.info("\(asterisk) Building the tests of the local package \(path.lastComponent?.string ?? path.string)...")
            }

            do {
                try SPM.Package(path: path, configuration: configuration, shell: shell, logger: logger).build(additionalArguments: [])
            } catch {
                logger.warn("Cannot build the tests of the local package '\(path)', the uses in its test targets may be missing or out of date: \(error)")
            }
        }
    }

    /// The local packages among `packagePaths`, each with the index store of its SwiftPM build. A directory without a
    /// `Package.swift`, a package whose description cannot be read, and a package without an index store are warned
    /// about: the uses in their test targets are not scanned.
    static func resolve(packagePaths: Set<FilePath>, configuration: Configuration, shell: Shell, logger: Logger) -> [Self] {
        packagePaths.sorted(by: { $0.string < $1.string }).compactMap { path in
            guard path.appending("Package.swift").exists else {
                logger.warn("The local package '\(path)' of the project has no Package.swift, the uses in its test targets are not scanned.")
                return nil
            }

            let package = SPM.Package(path: path, configuration: configuration, shell: shell, logger: logger)
            let description: PackageDescription
            do {
                description = try package.load()
            } catch {
                logger.warn("Cannot read the local package '\(path)', the uses in its test targets are not scanned: \(error)")
                return nil
            }

            let testModules = SPMProjectDriver.testModules(of: description)
            let libraryModules = description.targets.filter { !$0.isTestTarget }.mapSet(\.moduleName)
            var indexStorePath: FilePath?
            if !testModules.isEmpty {
                do {
                    indexStorePath = try package.indexStorePath(additionalArguments: [])
                } catch {
                    logger.warn("The local package '\(path)' has no SwiftPM index store, the uses in its test targets are not scanned; run 'swift build --build-tests' or 'swift test' in the package, or scan without skipping the build: \(error)")
                }
            }

            return Self(path: path, indexStorePath: indexStorePath, testModules: testModules, libraryModules: libraryModules)
        }
    }
}
