import Configuration
import Extensions
import Foundation
import Logger
import Shared
import SystemPackage

public enum SPM {
    public static var isSupported: Bool {
        FilePath.current.appending("Package.swift").exists
    }

    public struct Package {
        public let path: FilePath

        private let configuration: Configuration
        let shell: Shell
        private let logger: Logger
        /// `--package-path` for a package outside the current directory, such as a local package of an Xcode project.
        private let packagePathArguments: [String]

        public init(configuration: Configuration, shell: Shell, logger: Logger) {
            path = .current
            self.configuration = configuration
            self.shell = shell
            self.logger = logger
            packagePathArguments = []
        }

        /// A package in another directory than the current one, whose commands name it with `--package-path`.
        init(path: FilePath, configuration: Configuration, shell: Shell, logger: Logger) {
            self.path = path
            self.configuration = configuration
            self.shell = shell
            self.logger = logger
            packagePathArguments = ["--package-path", path.string]
        }

        /// Cleans the build products in the scratch path of the build described by `additionalArguments`.
        public func clean(additionalArguments: [String]) throws {
            try shell.exec(Self.cleanCommand(additionalArguments: additionalArguments))
        }

        public func build(additionalArguments: [String]) throws {
            try shell.exec(Self.buildCommand(packagePathArguments: packagePathArguments, additionalArguments: additionalArguments))
        }

        /// The command that `clean` runs, which `--print-commands` prints.
        static func cleanCommand(additionalArguments: [String]) -> [String] {
            ["swift", "package", "clean"] + arguments(from: additionalArguments, options: scratchOptions)
        }

        /// The command that `build` runs, which `--print-commands` prints.
        static func buildCommand(packagePathArguments: [String] = [], additionalArguments: [String]) -> [String] {
            ["swift", "build", "--build-tests"] + packagePathArguments + additionalArguments
        }

        /// The command of `build` for a verification build: without index store, and without tests unless `buildTests`.
        func verificationBuildCommand(additionalArguments: [String], buildTests: Bool) -> [String] {
            let command = Self.buildCommand(packagePathArguments: packagePathArguments, additionalArguments: additionalArguments)
            return command.enumerated().filter { buildTests || $0.offset != 2 }.map(\.element) + ["--disable-index-store"]
        }

        /// Build arguments that influence where SwiftPM places its products, and therefore the index store.
        /// Everything else (e.g. `--build-tests`, `-v`, `--skip-build`) has no effect on the location and is dropped.
        /// All of these options take a value, either as `--flag=value` or as a separate argument.
        static let locationOptions: Set<String> = [
            "-c", "--configuration",
            "--scratch-path", "--build-path", "--package-path",
            "--build-system",
            "--triple", "--arch", "--sdk", "--toolchain",
            "--swift-sdk", "--swift-sdks-path",
            "--sanitize",
            "-Xswiftc",
        ]

        /// Build arguments that locate the scratch path, for `swift package clean`.
        static let scratchOptions: Set<String> = ["--scratch-path", "--build-path", "--package-path"]

        static func locationArguments(from buildArguments: [String]) -> [String] {
            arguments(from: buildArguments, options: locationOptions)
        }

        static func arguments(from buildArguments: [String], options locationOptions: Set<String>) -> [String] {
            var result: [String] = []
            var index = buildArguments.startIndex

            while index < buildArguments.endIndex {
                let argument = buildArguments[index]
                index = buildArguments.index(after: index)

                if let separator = argument.firstIndex(of: "="), locationOptions.contains(String(argument[..<separator])) {
                    result.append(argument)
                } else if locationOptions.contains(argument), index < buildArguments.endIndex {
                    result.append(argument)
                    result.append(buildArguments[index])
                    index = buildArguments.index(after: index)
                }
            }

            return result
        }

        /// The directory SwiftPM places build products in, as reported by `swift build --show-bin-path`.
        public func binPath(additionalArguments: [String]) throws -> FilePath {
            let arguments = ["swift", "build", "--show-bin-path"] + packagePathArguments + Self.locationArguments(from: additionalArguments)
            let output = try shell.exec(arguments)

            guard let line = output.split(whereSeparator: \.isNewline).last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
                throw PeripheryError.packageError(message: "Failed to determine the SwiftPM bin path: '\(arguments.joined(separator: " "))' produced no output.")
            }

            return FilePath(line.trimmingCharacters(in: .whitespaces))
        }

        /// Locates the index store of the package build described by `additionalArguments`.
        ///
        /// - Native backend: `<scratch>/<triple>/<configuration>/index/store`, i.e. `<binPath>/index/store`.
        /// - `swiftbuild` backend (default since Swift 6.4): `<scratch>/out/v5`, where `<binPath>` is
        ///   `<scratch>/out/Products/<Configuration>`, i.e. `<binPath>/../..`.
        ///
        /// The `swiftbuild` store is shared by every configuration and only debug builds write to it, even with
        /// `--enable-index-store`, so it is only read for a debug build: for another configuration it describes the
        /// debug build. The native store of a configuration holds only that configuration, e.g. a release build
        /// made with `--enable-index-store`.
        public func indexStorePath(additionalArguments: [String]) throws -> FilePath {
            let binPath = try binPath(additionalArguments: additionalArguments)
            let configuration = Self.buildConfiguration(in: additionalArguments)
            let candidates = Self.indexStoreCandidates(binPath: binPath, configuration: configuration)

            if let store = candidates.first(where: { $0.appending("v5").exists }) {
                logger.contextualized(with: "spm:package").debug("Using index store at \(store)")
                return store
            }

            guard configuration == "debug" else {
                throw PeripheryError.spmConfigurationNotIndexed(configuration: configuration, tried: candidates.map(\.string))
            }

            throw PeripheryError.spmIndexStoreNotFound(tried: candidates.map(\.string))
        }

        /// The index stores a build of `configuration` with products in `binPath` may write, in the order they are read.
        static func indexStoreCandidates(binPath: FilePath, configuration: String) -> [FilePath] {
            let configurationStore = binPath.appending("index/store").lexicallyNormalized()
            guard configuration == "debug" else { return [configurationStore] }

            return [configurationStore, binPath.appending("../..").lexicallyNormalized()]
        }

        /// Fails before building when the build described by `additionalArguments` cannot write an index store the
        /// scan reads: a configuration other than debug, built without `--enable-index-store` nor `-index-store-path`,
        /// writes none, so `indexStorePath(additionalArguments:)` would refuse it after the build anyway.
        public func refuseUnindexedConfiguration(additionalArguments: [String]) throws {
            let configuration = Self.buildConfiguration(in: additionalArguments)
            guard configuration != "debug",
                  !additionalArguments.contains(where: { $0 == "--enable-index-store" || $0 == "-index-store-path" || $0.hasPrefix("-index-store-path=") })
            else { return }

            let binPath = try binPath(additionalArguments: additionalArguments)
            throw PeripheryError.spmConfigurationNotIndexed(configuration: configuration, tried: Self.indexStoreCandidates(binPath: binPath, configuration: configuration).map(\.string))
        }

        /// The configuration `swift build` builds with `arguments`: the last `-c` or `--configuration`, else debug.
        /// An argument forwarded to the compiler or the linker never selects it.
        static func buildConfiguration(in arguments: [String]) -> String {
            let options: Set = ["-c", "--configuration"]
            var configuration = "debug"
            var index = arguments.startIndex

            while index < arguments.endIndex {
                let argument = arguments[index]
                index += 1

                if BuildVariantResolver.forwardingOptions.contains(argument) {
                    index += 1
                } else if let separator = argument.firstIndex(of: "="), options.contains(String(argument[..<separator])) {
                    configuration = String(argument[argument.index(after: separator)...])
                } else if options.contains(argument), index < arguments.endIndex {
                    configuration = arguments[index]
                    index += 1
                }
            }
            return configuration.lowercased()
        }

        public func load() throws -> PackageDescription {
            logger.contextualized(with: "spm:package").debug("Loading \(path)")

            let jsonData: Data
            let source: String

            if packagePathArguments.isEmpty, let path = configuration.jsonPackageManifestPath {
                jsonData = try Data(contentsOf: path.url)
                source = "package manifest \(path.string)"
            } else {
                let jsonString = try shell.exec(["swift", "package"] + packagePathArguments + ["describe", "--type", "json"])

                guard let data = jsonString.data(using: .utf8) else {
                    throw PeripheryError.packageError(message: "Failed to read swift package description.")
                }

                jsonData = data
                source = "output of 'swift package describe'"
            }

            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase

            do {
                return try decoder.decode(PackageDescription.self, from: jsonData)
            } catch let error as DecodingError {
                throw PeripheryError.packageError(message: "Invalid \(source): \(error.readableReason())")
            }
        }
    }
}

public struct PackageDescription: Decodable {
    public let name: String?
    public let targets: [Target]
    let dependencies: [PackageDependency]?

    /// Whether the graph of the package may have local packages, given by `.package(path:)`: only a package that has
    /// one itself reaches others, as a fetched package cannot depend on a path. A description without dependencies,
    /// such as one written by hand for `json_package_manifest_path`, does not tell.
    var mayHaveLocalPackages: Bool {
        dependencies?.contains { $0.type == "fileSystem" } ?? true
    }
}

struct PackageDependency: Decodable {
    let type: String?
}

public struct Target: Decodable {
    public let name: String
    public let c99name: String?
    public let type: String
    public let path: String
    public let resources: [Resource]?
    public let sources: [String]?

    public var isTestTarget: Bool {
        type == "test"
    }

    /// The module the target compiles, which index units name: the target name made a C identifier (`My-Lib`
    /// compiles `My_Lib`).
    public var moduleName: String {
        c99name ?? name
    }
}

public struct Resource: Decodable {
    public let path: String
}
