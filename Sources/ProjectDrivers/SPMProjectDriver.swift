import Configuration
import Extensions
import Foundation
import Indexer
import IndexStore
import Logger
import Shared
import SourceGraph
import SystemPackage

public final class SPMProjectDriver {
    private let pkg: SPM.Package
    private let configuration: Configuration
    private let logger: Logger
    private var resolvedBuilds: [PackageBuild]?

    /// A build of the package: one per variant with `every_variant`, else the single build of the package.
    struct PackageBuild: Equatable {
        let variant: BuildVariant?
        var arguments: [String]
        /// The scratch path of a variant build, where it keeps its products and its index store.
        let scratchPath: FilePath?
        /// The index store a variant build writes to itself, rather than where SwiftPM places it.
        var indexStorePath: FilePath?
    }

    public convenience init(configuration: Configuration, shell: Shell, logger: Logger) throws {
        if !configuration.schemes.isEmpty {
            throw PeripheryError.usageError("The --schemes option has no effect with Swift Package Manager projects.")
        }

        let pkg = SPM.Package(configuration: configuration, shell: shell, logger: logger)
        self.init(pkg: pkg, configuration: configuration, logger: logger)
    }

    init(pkg: SPM.Package, configuration: Configuration, logger: Logger) {
        self.pkg = pkg
        self.configuration = configuration
        self.logger = logger
    }
}

extension SPMProjectDriver: ProjectDriver {
    public func build() throws {
        guard !configuration.skipBuild else { return }

        if configuration.indexStorePath.isEmpty, !configuration.everyVariant {
            try pkg.refuseUnindexedConfiguration(additionalArguments: configuration.buildArguments)
        }

        for build in try builds() {
            try self.build(build)
        }
    }

    public func buildPlan() throws -> BuildPlan {
        var plan = BuildPlan()
        if !configuration.skipBuild {
            for build in try builds() {
                if configuration.cleanBuild {
                    plan.commands.append(SPM.Package.cleanCommand(additionalArguments: build.arguments))
                }
                plan.commands.append(SPM.Package.buildCommand(additionalArguments: build.arguments))
            }
        }

        if !configuration.indexStorePath.isEmpty {
            plan.indexStores = configuration.indexStorePath.map(\.string)
        } else if readsVariantIndexStores {
            plan.indexStores = try builds().map { build in
                try (build.indexStorePath ?? pkg.binPath(additionalArguments: build.arguments).appending("index/store").lexicallyNormalized()).string
            }
        } else {
            let binPath = try pkg.binPath(additionalArguments: configuration.buildArguments)
            let candidates = SPM.Package.indexStoreCandidates(
                binPath: binPath,
                configuration: SPM.Package.buildConfiguration(in: configuration.buildArguments)
            )
            let store = candidates.first { $0.appending("v5").exists } ?? candidates[0]
            plan.indexStores = [store.string]
        }
        return plan
    }

    /// One `swift build` per build of the scan, with its arguments less the index store path a release variant adds.
    public func verificationBuildCommands(buildTests: Bool) throws -> [[String]] {
        try builds().map { build in
            var arguments = build.arguments
            if let indexStorePath = build.indexStorePath {
                let indexStoreArguments = ["-Xswiftc", "-index-store-path", "-Xswiftc", indexStorePath.string]
                if arguments.suffix(indexStoreArguments.count) == indexStoreArguments[...] {
                    arguments.removeLast(indexStoreArguments.count)
                }
            }
            return pkg.verificationBuildCommand(additionalArguments: arguments, buildTests: buildTests)
        }
    }

    public func verifyBuild(buildTests: Bool) throws {
        try VerificationBuild.run(verificationBuildCommands(buildTests: buildTests), shell: pkg.shell)
    }

    public func projectModuleSources() throws -> [String: [FilePath]] {
        try pkg.load().targets.reduce(into: [:]) { sources, target in
            let targetPath = pkg.path.appending(target.path)
            sources[target.moduleName] = (target.sources ?? []).filter { $0.hasSuffix(".swift") }
                .map { targetPath.appending($0).lexicallyNormalized() }
        }
    }

    /// Builds the package with the build arguments of `build`; the failure of a variant build names the variant, such
    /// as a triple whose Swift SDK is missing.
    private func build(_ build: PackageBuild) throws {
        if configuration.cleanBuild {
            try pkg.clean(additionalArguments: build.arguments)
        }

        let interval = build.variant.map { logger.beginInterval("driver:build:variant", detail: $0.description) }
        defer {
            if let interval {
                logger.endInterval(interval)
            }
        }

        if configuration.outputFormat.supportsAuxiliaryOutput {
            let asterisk = logger.colorize("*", .boldGreen)
            let variant = build.variant.map { " (\($0))" } ?? ""
            logger.info("\(asterisk) Building\(variant)...")
        }

        do {
            try pkg.build(additionalArguments: build.arguments)
        } catch let error as PeripheryError {
            guard let variant = build.variant, case .shellCommandFailed = error else { throw error }

            throw PeripheryError.packageVariantBuildFailed(variant: variant.description, underlying: error)
        }
    }

    /// The builds of the scan: with `every_variant`, one per variant, each with its own build arguments and its own
    /// scratch path; otherwise the single build with the configured build arguments.
    func builds() throws -> [PackageBuild] {
        if let resolvedBuilds {
            return resolvedBuilds
        }

        let builds: [PackageBuild]
        if configuration.everyVariant {
            let resolution = try BuildVariantResolver(configuration: configuration).swiftPackageVariants()
            for warning in resolution.warnings {
                logger.warn(warning)
            }
            builds = resolution.variants.map { Self.variantBuild($0, buildArguments: configuration.buildArguments, packagePath: pkg.path) }
        } else {
            builds = [PackageBuild(variant: nil, arguments: configuration.buildArguments, scratchPath: nil)]
        }
        resolvedBuilds = builds
        return builds
    }

    /// The build of a variant: the configured build arguments without their scratch path, those of the variant, then a
    /// scratch path of its own, `periphery-variants/<hash of the other arguments>` in the configured scratch path or
    /// else in `.build`. Variants never share build products, and a scan reuses the incremental build of each variant.
    /// SwiftPM indexes only debug builds, so a release variant has the compiler write its index store in its scratch path.
    static func variantBuild(_ variant: BuildVariant, buildArguments: [String], packagePath: FilePath) -> PackageBuild {
        let (configuredScratchPath, otherArguments) = splitScratchPath(buildArguments)
        let arguments = otherArguments + variant.swiftBuildArguments
        let base = scratchPath(configured: configuredScratchPath, packagePath: packagePath)
        let scratchPath = base.appending("periphery-variants").appending(arguments.joined(separator: "\n").stableHashHex).lexicallyNormalized()
        var build = PackageBuild(variant: variant, arguments: arguments + ["--scratch-path", scratchPath.string], scratchPath: scratchPath)

        if !variant.isDebug {
            let indexStorePath = scratchPath.appending("index-store")
            build.arguments += ["-Xswiftc", "-index-store-path", "-Xswiftc", indexStorePath.string]
            build.indexStorePath = indexStorePath
        }
        return build
    }

    /// The scratch path of a build: the one its arguments configure, relative to the package, else `.build`.
    static func scratchPath(configured: String?, packagePath: FilePath) -> FilePath {
        (configured.map { packagePath.pushing(FilePath($0)) } ?? packagePath.appending(".build")).lexicallyNormalized()
    }

    /// The scratch path holding an index store SwiftPM wrote: the closest directory above it holding the state of a
    /// SwiftPM workspace, which SwiftPM keeps at the root of the scratch path and Xcode in `SourcePackages`.
    static func scratchPath(containing indexStorePath: FilePath) -> FilePath? {
        var directory = indexStorePath.lexicallyNormalized()
        while true {
            for candidate in [directory, directory.appending("SourcePackages")] where candidate.appending(SPMWorkspaceState.fileName).exists {
                return candidate
            }
            let parent = directory.removingLastComponent()
            guard parent != directory, !parent.isEmpty else { return nil }

            directory = parent
        }
    }

    /// The scratch paths of the builds whose index stores the scan reads. SwiftPM checks out the dependencies and
    /// generates sources there, wherever the scratch path is, while the default `index_exclude` only leaves out a
    /// directory named `.build` or ending in `.build`. A configured index store is looked up as written, then through
    /// its symbolic links. A scratch path holding the package is never left out. Each path
    /// is given as written and with its symbolic links resolved, as index units may name the files either way. The
    /// warnings name each index store whose scratch path is unknown, and each scratch path holding the package.
    /// `all`: every scratch path found, as written, those holding the package included. `mayHaveLocalPackages`: whether
    /// the warnings mention the local packages, which are not known without the scratch path.
    func scratchPaths(indexStorePaths: Set<FilePath>, mayHaveLocalPackages: Bool) throws -> (paths: Set<FilePath>, all: Set<FilePath>, warnings: [String]) {
        var warnings: [String] = []
        let localPackages = mayHaveLocalPackages ? "of the local packages outside the root package, and " : ""
        let scratchPaths: Set<FilePath> = if readsVariantIndexStores {
            try builds().compactMapSet(\.scratchPath)
        } else if configuration.indexStorePath.isEmpty {
            [Self.scratchPath(configured: Self.splitScratchPath(configuration.buildArguments).scratchPath, packagePath: pkg.path)]
        } else {
            indexStorePaths.sorted { $0.string < $1.string }.compactMapSet { indexStorePath in
                guard let scratchPath = Self.scratchPath(containing: indexStorePath) ?? indexStorePath.resolvingSymlinks().flatMap(Self.scratchPath(containing:)) else {
                    warnings.append("Cannot find the SwiftPM scratch path of the index store '\(indexStorePath)': no directory above it holds a '\(SPMWorkspaceState.fileName)'. The sources \(localPackages)of the dependencies checked out in a scratch path that is not named '.build' are scanned as the package's own; leave them out with 'index_exclude'.")
                    return nil
                }

                return scratchPath
            }
        }

        let packagePath = pkg.path.lexicallyNormalized()
        let paths: Set<FilePath> = scratchPaths.sorted { $0.string < $1.string }.reduce(into: []) { result, scratchPath in
            guard !packagePath.starts(with: scratchPath) else {
                warnings.append("The SwiftPM scratch path '\(scratchPath)' holds the package, so the sources of the dependencies checked out there are scanned as the package's own; leave them out with 'index_exclude'.")
                return
            }

            result.insert(scratchPath)
            if let resolved = scratchPath.resolvingSymlinks(), resolved != scratchPath {
                result.insert(resolved)
            }
        }
        return (paths, scratchPaths, warnings)
    }

    /// The local packages of the builds in `scratchPaths`, read from the state SwiftPM keeps there: it describes the
    /// build whose index the scan reads, without resolving the dependencies again. The warnings tell which of them are
    /// not known, unless the package has none (`mayHaveLocalPackages`).
    /// - Throws: When `include_local_packages` names a path that none of the states has.
    func localPackages(scratchPaths: Set<FilePath>, mayHaveLocalPackages: Bool) throws -> (packages: LocalPackages, warnings: [String]) {
        let states = scratchPaths.sorted { $0.string < $1.string }.map { SPMWorkspaceState(scratchPath: $0) }
        let packages = states.flatMapSet(\.localPackages)
        let problems = states.flatMap(\.problems)
        let included = try includedLocalPackages(among: packages, problems: scratchPaths.isEmpty ? ["the scratch path of the index store is unknown"] : problems)
        let localPackages = LocalPackages(root: pkg.path, packages: packages, included: included)
        guard mayHaveLocalPackages else { return (localPackages, []) }

        let warnings = problems.map {
            "Some local packages of the build are unknown: \($0). Those outside the root package are scanned as the package's own; leave them out with 'index_exclude'."
        }
        return (localPackages, warnings)
    }

    /// The paths of `include_local_packages`, absolute. A package under the root package is accepted, although it is
    /// scanned anyway. `problems`: why some local packages of the build are not known.
    private func includedLocalPackages(among packages: Set<FilePath>, problems: [String]) throws -> Set<FilePath> {
        let known = packages.flatMapSet { LocalPackages.spellings(of: $0) }
        let included = configuration.includeLocalPackages.map { (given: $0, path: FilePath.makeAbsolute($0, relativeTo: pkg.path)) }
        let unknown = included.filter { LocalPackages.spellings(of: $0.path).isDisjoint(with: known) }.map(\.given)
        guard !unknown.isEmpty else { return included.mapSet(\.path) }
        guard problems.isEmpty else {
            throw PeripheryError.usageError("'include_local_packages' names \(Self.quotedList(unknown)), which cannot be checked, as some local packages of the build are unknown: \(problems.joined(separator: "; ")). Build the package again, or remove the entry.")
        }

        let existing = packages.isEmpty ? "none" : Self.quotedList(packages.sorted { $0.string < $1.string })
        throw PeripheryError.usageError("'include_local_packages' names \(Self.quotedList(unknown)), not found among the local packages of the build. Existing local packages: \(existing).")
    }

    private static func quotedList(_ paths: [FilePath]) -> String {
        paths.map { "'\($0)'" }.joined(separator: ", ")
    }

    /// The last scratch path of `arguments`, given by `--scratch-path` or its older name `--build-path`, and the other
    /// arguments; an argument forwarded to the compiler or the linker is never a scratch path.
    static func splitScratchPath(_ arguments: [String]) -> (scratchPath: String?, others: [String]) {
        let options: Set = ["--scratch-path", "--build-path"]
        var scratchPath: String?
        var others: [String] = []
        var index = arguments.startIndex

        while index < arguments.endIndex {
            let argument = arguments[index]
            index += 1

            if BuildVariantResolver.forwardingOptions.contains(argument), index < arguments.endIndex {
                others += [argument, arguments[index]]
                index += 1
            } else if let separator = argument.firstIndex(of: "="), options.contains(String(argument[..<separator])) {
                scratchPath = String(argument[argument.index(after: separator)...])
            } else if options.contains(argument), index < arguments.endIndex {
                scratchPath = arguments[index]
                index += 1
            } else {
                others.append(argument)
            }
        }
        return (scratchPath, others)
    }

    /// The index store of each variant build; a variant left unbuilt, e.g. by `skip_build`, fails naming it.
    func variantIndexStorePaths(_ builds: [PackageBuild]) throws -> Set<FilePath> {
        var paths = Set<FilePath>()
        var missing: [(variant: String, derivedDataPath: String)] = []
        for build in builds {
            let notFound = (variant: build.variant?.description ?? "", derivedDataPath: build.scratchPath?.string ?? "")
            if let indexStorePath = build.indexStorePath {
                if indexStorePath.appending("v5").exists {
                    paths.insert(indexStorePath)
                } else {
                    missing.append(notFound)
                }
                continue
            }

            do {
                try paths.insert(pkg.indexStorePath(additionalArguments: build.arguments))
            } catch PeripheryError.spmIndexStoreNotFound {
                missing.append(notFound)
            }
        }
        guard missing.isEmpty else { throw PeripheryError.variantIndexStoreNotFound(missing: missing) }

        return paths
    }

    /// Whether the plan reads the index stores of the variant builds rather than those of `index_store_path` or of the
    /// single build.
    private var readsVariantIndexStores: Bool {
        configuration.everyVariant && configuration.indexStorePath.isEmpty
    }

    public func plan(logger: ContextualLogger) throws -> IndexPlan {
        let indexStorePaths = if readsVariantIndexStores {
            try variantIndexStorePaths(builds())
        } else {
            try resolveIndexStorePaths(configured: configuration.indexStorePath) {
                try pkg.indexStorePath(additionalArguments: configuration.buildArguments)
            }
        }

        // Load package description once and reuse it
        let description = try pkg.load()

        let excludedTargets = excludedTargets(of: description)
        let (scratchPaths, allScratchPaths, scratchPathWarnings) = try scratchPaths(indexStorePaths: indexStorePaths, mayHaveLocalPackages: description.mayHaveLocalPackages)
        let (localPackages, localPackageWarnings) = try localPackages(scratchPaths: allScratchPaths, mayHaveLocalPackages: description.mayHaveLocalPackages)
        for warning in scratchPathWarnings + localPackageWarnings {
            logger.warn(warning)
        }
        logger.debug("Leaving out the scratch paths \(scratchPaths.map(\.string).sorted())")
        if !localPackages.outside.isEmpty {
            logger.debug("Leaving out the local packages outside the root package \(localPackages.outside.map(\.string).sorted())")
        }
        warnUnmatchedExcludedTargets(configuration.excludeTargets, targets: description.targets.flatMap { [$0.name, $0.c99name].compactMap(\.self) }, logger: logger)
        let xibPaths = projectFiles(of: .interfaceBuilder, from: description)
        let xcDataModelPaths = projectFiles(of: .xcDataModel, from: description)
        let xcStringsPaths = projectFiles(of: .xcStrings, from: description)
        let xcStringsModules = projectFileModules(of: .xcStrings, from: description)
        let expectedSourceFiles = expectedSourceFiles(from: description, excluding: excludedTargets.mapSet(\.name))
        let collector = SourceFileCollector(
            indexStorePaths: indexStorePaths,
            excludedModules: excludedTargets.mapSet(\.moduleName),
            testModules: Self.testModules(of: description),
            buildDirectories: scratchPaths,
            localPackages: localPackages,
            scanInputs: ScanInputs(
                sourceFiles: Set(expectedSourceFiles.values.joined()),
                resources: xibPaths.union(xcDataModelPaths).union(xcStringsPaths),
                readsMetalSources: configuration.detectUnusedMetalFunctions,
                readsAssetCatalogs: configuration.detectsUnusedAssetCatalogSymbols
            ),
            logger: logger,
            configuration: configuration
        )
        let (sourceFiles, unreadableUnits, indexExcludedModules) = try collector.collect()

        return IndexPlan(
            sourceFiles: sourceFiles,
            xibPaths: xibPaths,
            xcDataModelPaths: xcDataModelPaths,
            xcStringsPaths: xcStringsPaths,
            xcStringsModules: xcStringsModules,
            nonMainBundleCatalogs: nonMainBundleCatalogs(from: description, catalogs: xcStringsModules),
            expectedSourceFiles: expectedSourceFiles,
            coverageTargets: configuration.strictIndexCoverage ? try coverageTargets(of: description.targets.filter { expectedSourceFiles.keys.contains($0.name) }) : [:],
            unreadableUnits: unreadableUnits,
            indexExcludedModules: indexExcludedModules,
            indexStorePaths: indexStorePaths,
            buildDirectories: scratchPaths
        )
    }

    // MARK: - Private

    /// The catalogues that every target holding them declares in its `resources`: SwiftPM copies them to the bundle of
    /// the target, not to the main bundle.
    private func nonMainBundleCatalogs(from description: PackageDescription, catalogs: [FilePath: Set<String>]) -> Set<FilePath> {
        var separateCatalogs = Set(catalogs.keys)
        for target in description.targets {
            let targetPath = pkg.path.appending(target.path).lexicallyNormalized()
            let resources = Set((target.resources ?? []).map { resource in
                let path = FilePath(resource.path)
                return (path.isAbsolute ? path : targetPath.appending(resource.path)).lexicallyNormalized()
            })
            for (path, modules) in catalogs where modules.contains(target.moduleName) && !resources.contains(path.lexicallyNormalized()) {
                separateCatalogs.remove(path)
            }
        }
        return separateCatalogs.mapSet { $0.lexicallyNormalized() }
    }

    /// Every target is expected on the platform the package is built for: the platform of a `--triple` build argument,
    /// else the host; any platform with `--swift-sdk` or a triple of an unknown system, whose platform is not known
    /// here, and with an index store given by `--index-store-path` without `--triple`, which may come from any build.
    /// With `every_variant`, the platforms of all the variants.
    func coverageTargets(of targets: [Target]) throws -> [String: CoverageTarget] {
        let platforms = if readsVariantIndexStores {
            try Self.variantPlatforms(builds())
        } else {
            Self.buildPlatforms(arguments: configuration.buildArguments, externalIndexStore: !configuration.indexStorePath.isEmpty)
        }

        return Dictionary(uniqueKeysWithValues: targets.map { ($0.name, CoverageTarget(moduleName: $0.moduleName, platforms: platforms)) })
    }

    /// The platforms the variant builds compile for; any platform as soon as one of them is not known here.
    static func variantPlatforms(_ builds: [PackageBuild]) -> Set<IndexPlatform> {
        var platforms: Set<IndexPlatform> = []
        for build in builds {
            let buildPlatforms = buildPlatforms(arguments: build.arguments, externalIndexStore: false)
            guard !buildPlatforms.isEmpty else { return [] }

            platforms.formUnion(buildPlatforms)
        }
        return platforms
    }

    static func buildPlatforms(arguments: [String], externalIndexStore: Bool) -> Set<IndexPlatform> {
        for (index, argument) in arguments.enumerated() {
            if argument == "--swift-sdk" || argument.hasPrefix("--swift-sdk=") {
                return []
            }
            if argument.hasPrefix("--triple=") {
                return IndexPlatform(triple: String(argument.dropFirst("--triple=".count))).map { [$0] } ?? []
            }
            if argument == "--triple" {
                return arguments.indices.contains(index + 1) ? IndexPlatform(triple: arguments[index + 1]).map { [$0] } ?? [] : []
            }
        }

        return externalIndexStore ? [] : [.host]
    }

    func expectedSourceFiles(from description: PackageDescription, excluding excluded: Set<String>) -> [String: Set<FilePath>] {
        var result: [String: Set<FilePath>] = [:]

        for target in description.targets where !excluded.contains(target.name) {
            let targetPath = pkg.path.appending(target.path)
            let files = (target.sources ?? [])
                .filter { $0.hasSuffix(".swift") }
                .mapSet { targetPath.appending($0).lexicallyNormalized() }

            if !files.isEmpty {
                result[target.name] = files
            }
        }

        return result
    }

    /// The modules of the test targets, and the modules SwiftPM generates to discover and run their tests where the
    /// Objective-C runtime is missing: `<Package>PackageDiscoveredTests` and `<Package>PackageTests`, or one
    /// `<TestTarget>_test_runner` per test target, depending on the SwiftPM version, on Linux.
    static func testModules(of description: PackageDescription) -> Set<String> {
        let modules = description.targets.filter(\.isTestTarget).mapSet(\.moduleName)
        guard !modules.isEmpty else { return modules }

        let runners = modules.map { $0 + "_test_runner" }
        guard let name = description.name else { return modules.union(runners) }

        let generated = ["PackageDiscoveredTests", "PackageTests"].map { c99Identifier(name + $0) }
        return modules.union(runners).union(generated)
    }

    /// The name made a C identifier, as SwiftPM names a module: each character that is not a letter, a digit or `_`
    /// becomes `_`, and a leading digit is prefixed with `_`.
    private static func c99Identifier(_ name: String) -> String {
        let identifier = String(name.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "_" })
        return identifier.first?.isNumber == true ? "_" + identifier : identifier
    }

    /// The test targets with `exclude_tests`, and the targets `exclude_targets` names by target or module name.
    func excludedTargets(of description: PackageDescription) -> [Target] {
        description.targets.filter { target in
            (configuration.excludeTests && target.isTestTarget)
                || configuration.excludeTargets.contains(target.name)
                || configuration.excludeTargets.contains(target.moduleName)
        }
    }

    private func projectFiles(of kind: ProjectFileKind, from description: PackageDescription) -> Set<FilePath> {
        Set(projectFileModules(of: kind, from: description).keys)
    }

    /// The project files of a kind, each with the modules of the targets containing it.
    private func projectFileModules(of kind: ProjectFileKind, from description: PackageDescription) -> [FilePath: Set<String>] {
        var files: [FilePath: Set<String>] = [:]
        let extensions = kind.extensions

        for target in description.targets {
            let targetPath = pkg.path.appending(target.path)
            let module = target.moduleName
            var targetFiles: Set<FilePath> = []

            // SwiftPM processes Interface Builder files and Core Data models implicitly, without a `resources:` declaration,
            // and `swift package describe` only lists the declared resources.
            for ext in extensions {
                for file in FilePath.glob("\(targetPath.string)/**/*.\(ext)", onUnreadableDirectory: logger.warnUnreadableDirectory) {
                    // SwiftPM ignores hidden files and directories, such as `.build` and `.scratch`.
                    let relativeComponents = file.components.dropFirst(targetPath.components.count)
                    guard !relativeComponents.contains(where: { $0.string.hasPrefix(".") }) else { continue }

                    targetFiles.insert(file)
                }
            }

            for resource in target.resources ?? [] {
                // Resource.path is always a single file path
                let resourceFilePath = FilePath(resource.path)
                let resourcePath: FilePath = resourceFilePath.isAbsolute
                    ? resourceFilePath
                    : targetPath.appending(resource.path)

                // Check if the resource path exists and has an extension of this kind
                guard resourcePath.exists else { continue }
                guard let ext = resourcePath.extension?.lowercased(), extensions.contains(ext) else { continue }

                targetFiles.insert(resourcePath.lexicallyNormalized())
            }

            for file in targetFiles {
                files[file, default: []].insert(module)
            }
        }

        return files
    }
}
