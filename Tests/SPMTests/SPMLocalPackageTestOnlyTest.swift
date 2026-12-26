import Configuration
import Indexer
@testable import PeripheryKit
@testable import ProjectDrivers
import SourceGraph
import SystemPackage
@testable import TestShared
import XCTest

/// `report_test_only` on a package used as the local package of an Xcode app: the app `App` uses part of the public API
/// of `Kit`, and the test target `KitTests`, which `swift test` builds outside the Xcode build, another part. The
/// command-line tool `Tool`, which no Xcode scheme builds, uses `toolHelper()`, which `KitTests` uses too.
final class SPMLocalPackageTestOnlyTest: SPMSourceGraphTestCase {
    private static let projectPath = FixturesProjectPath.appending("LocalPackageTestOnly")

    override static func setUp() {
        super.setUp()
        build(projectPath: projectPath)
    }

    /// - Parameter indexedConsumers: The modules whose consumers are all scanned, as the Xcode driver gives the modules
    ///   of its local packages.
    /// - Parameter unreported: The modules read only for their uses, as the Xcode driver gives the targets of its local
    ///   packages that no scheme builds.
    private func scan(reportTestOnly: Bool, retainPublic: Bool = true, indexedConsumers: Set<String>, unreported: Set<String> = []) {
        let configuration = Configuration()
        configuration.apply(\.$reportTestOnly, reportTestOnly)
        configuration.apply(\.$retainPublic, retainPublic)
        Self.plan!.modulesWithIndexedConsumers = indexedConsumers
        Self.plan!.unreportedModules = unreported
        index(configuration: configuration)
    }

    private var testOnlyNames: [String] {
        Self.results.compactMap { result in
            if case .testOnly = result.annotation {
                return result.declaration.name
            }
            return nil
        }.sorted()
    }

    /// The results other than `testOnly`, as kind, name and location.
    private var otherResults: [String] {
        Self.results.compactMap { result in
            if case .testOnly = result.annotation {
                return nil
            }
            return "\(result.annotation.name) \(result.declaration.name) \(result.declaration.location)"
        }.sorted()
    }

    func testPublicDeclarationsUsedOnlyByTests_areTestOnly_whenAllConsumersAreScanned() {
        scan(reportTestOnly: true, indexedConsumers: ["Kit"])

        XCTAssertEqual(testOnlyNames, ["debugFormat(_:)", "makeSampleValue()"])
    }

    func testPublicDeclarationUsedByAToolOfThePackage_isNotTestOnly_andTheToolIsNotReported() {
        scan(reportTestOnly: true, indexedConsumers: ["Kit"], unreported: [])
        XCTAssertTrue(otherResults.contains { $0.hasPrefix("unused toolUnused()") })

        scan(reportTestOnly: true, indexedConsumers: ["Kit"], unreported: ["Tool"])

        XCTAssertEqual(testOnlyNames, ["debugFormat(_:)", "makeSampleValue()"])
        XCTAssertFalse(Self.results.contains { $0.declaration.location.file.path.string.contains("/Sources/Tool/") })
    }

    func testToolsOfThePackage_thatTheXcodeIndexLacks_areReadButNotReported() throws {
        let package = try XCTUnwrap(LocalPackageTests.resolve(packagePaths: [Self.projectPath], configuration: Configuration(), shell: Self.shell, logger: Self.logger).first)

        XCTAssertEqual(package.supplementaryModules(indexedModules: ["App", "Kit"]).intersection(["App", "Kit", "Tool", "KitTests"]), ["KitTests", "Tool"])
        XCTAssertEqual(package.unreportedModules(indexedModules: ["App", "Kit"]), ["Tool"])
        XCTAssertEqual(package.unreportedModules(indexedModules: ["App", "Kit", "Tool"]), [])
    }

    func testIgnoreCommandOnADeclarationOnlyTestsUse_isNotSuperfluous_withReportTestOnly() {
        scan(reportTestOnly: false, indexedConsumers: ["Kit"])
        XCTAssertEqual(superfluousIgnoreNames, ["ignoredButTested()"])

        scan(reportTestOnly: true, indexedConsumers: ["Kit"])
        XCTAssertEqual(superfluousIgnoreNames, [])
        XCTAssertFalse(testOnlyNames.contains("ignoredButTested()"))
    }

    private var superfluousIgnoreNames: [String] {
        Self.results.compactMap { result in
            if case .superfluousIgnoreCommand = result.annotation {
                return result.declaration.name
            }
            return nil
        }.sorted()
    }

    func testRetainPublic_stillHidesTestOnly_inModulesWithUnscannedConsumers() {
        scan(reportTestOnly: true, indexedConsumers: [])

        XCTAssertEqual(testOnlyNames, [])
    }

    func testPublicDeclarationsOfModulesWithIndexedConsumers_keepTheOtherResults() {
        scan(reportTestOnly: true, indexedConsumers: [])
        let resultsWithout = otherResults

        scan(reportTestOnly: true, indexedConsumers: ["Kit"])

        XCTAssertEqual(otherResults, resultsWithout)
        XCTAssertFalse(otherResults.contains { $0.contains("neverCalled") })
    }

    func testDefaultScan_isUnchangedByModulesWithIndexedConsumers() {
        for retainPublic in [true, false] {
            scan(reportTestOnly: false, retainPublic: retainPublic, indexedConsumers: [])
            let resultsWithout = otherResults

            scan(reportTestOnly: false, retainPublic: retainPublic, indexedConsumers: ["Kit"], unreported: ["Tool"])

            XCTAssertEqual(otherResults, resultsWithout)
            XCTAssertEqual(testOnlyNames, [])
        }
    }

    func testLocalPackage_resolvesItsSwiftPMIndexStoreAndModules_fromAnotherDirectory() throws {
        var packages: [LocalPackageTests] = []
        ProjectRootPath.chdir {
            packages = LocalPackageTests.resolve(packagePaths: [Self.projectPath], configuration: Configuration(), shell: Self.shell, logger: Self.logger)
        }

        let package = try XCTUnwrap(packages.first)
        XCTAssertEqual(packages.count, 1)
        XCTAssertEqual(package.indexStorePath.map { Set([$0]) }, Self.plan.indexStorePaths)
        XCTAssertTrue(package.testModules.contains("KitTests"))
        XCTAssertEqual(package.libraryModules, ["App", "Kit", "Tool"])
    }

    func testBuildCommands_nameEachLocalPackageWithAManifest_forPrintCommands() {
        let commands = LocalPackageTests.buildCommands(packagePaths: [Self.projectPath, Self.projectPath.appending("Sources")])

        XCTAssertEqual(commands, [["swift", "build", "--build-tests", "--package-path", Self.projectPath.string]])
    }

    func testLocalPackageWithoutManifest_isLeftOut() {
        let packages = LocalPackageTests.resolve(
            packagePaths: [Self.projectPath.appending("Sources")],
            configuration: Configuration(),
            shell: Self.shell,
            logger: Self.logger
        )

        XCTAssertEqual(packages, [])
    }

    func testStoreWithModules_readsOnlyTheUnitsOfThoseModules() throws {
        let store = try XCTUnwrap(Self.plan.indexStorePaths.first)
        let collector = SourceFileCollector(
            indexStorePaths: [store],
            excludedModules: [],
            testModules: ["KitTests"],
            buildDirectories: [Self.projectPath.appending(".build")],
            storeModules: [store: ["KitTests"]],
            scanInputs: ScanInputs(sourceFiles: nil, resources: []),
            logger: Self.logger.contextualized(with: "index"),
            configuration: Configuration()
        )

        let sourceFiles = try collector.collect().sourceFiles.keys

        XCTAssertEqual(sourceFiles.map { $0.path.lastComponent?.string }, ["FormatterTests.swift"])
        XCTAssertEqual(sourceFiles.map(\.isTestFile), [true])
    }
}
