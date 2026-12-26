import Configuration
import Foundation
import Logger
@testable import ProjectDrivers
import Shared
import SystemPackage
import TestShared
import XCTest

/// `--print-commands` on a Swift package: the plan names the commands the driver's build runs, and runs none of them.
final class SPMBuildPlanTest: XCTestCase {
    /// Records the commands it runs; `swift build --show-bin-path` answers the products directory of the scratch path.
    private final class RecordingShell: Shell, @unchecked Sendable {
        private(set) var commands: [[String]] = []

        var buildCommands: [[String]] {
            commands.filter { $0.starts(with: ["swift", "build", "--build-tests"]) || $0.starts(with: ["swift", "package", "clean"]) }
        }

        func exec(_ args: [String]) throws -> String {
            commands.append(args)
            if args.contains("--show-bin-path") {
                let scratch = args.firstIndex(of: "--scratch-path").map { args[$0 + 1] } ?? ".build"
                return "\(scratch)/out/Products/Debug\n"
            }
            return ""
        }
    }

    private let scratch = "/tmp/periphery-build-plan/scratch"

    private func configuration(_ configure: (Configuration) -> Void = { _ in }) -> Configuration {
        let configuration = Configuration()
        configuration.buildArguments = ["--scratch-path", scratch, "-Xswiftc", "-warnings-as-errors"]
        configure(configuration)
        return configuration
    }

    private func driver(_ configuration: Configuration, shell: RecordingShell) -> SPMProjectDriver {
        let logger = Logger(quiet: true, verbose: false, colorMode: .never)
        return SPMProjectDriver(pkg: SPM.Package(configuration: configuration, shell: shell, logger: logger), configuration: configuration, logger: logger)
    }

    /// The commands the plan prints and those the build runs, each from a driver of its own.
    private func planAndBuild(_ configuration: Configuration) throws -> (plan: BuildPlan, planShell: RecordingShell, built: [[String]]) {
        let planShell = RecordingShell()
        let plan = try driver(configuration, shell: planShell).buildPlan()
        let buildShell = RecordingShell()
        try driver(configuration, shell: buildShell).build()
        return (plan, planShell, buildShell.buildCommands)
    }

    func testPlan_isTheSwiftBuildCommandOfTheBuild_andRunsNoBuild() throws {
        let (plan, planShell, built) = try planAndBuild(configuration { $0.cleanBuild = true })

        XCTAssertEqual(plan.commands, [
            ["swift", "package", "clean", "--scratch-path", scratch],
            ["swift", "build", "--build-tests", "--scratch-path", scratch, "-Xswiftc", "-warnings-as-errors"],
        ])
        XCTAssertEqual(plan.commands, built)
        XCTAssertEqual(planShell.buildCommands, [])
        XCTAssertEqual(plan.indexStores, ["\(scratch)/out/Products/Debug/index/store"])
    }

    func testPlan_swiftBuildDebug_printsTheSharedStore() throws {
        let root = try makeTemporaryDirectory("periphery-build-plan")
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let scratch = root.appendingPathComponent("scratch").path
        try FileManager.default.createDirectory(atPath: "\(scratch)/out/v5/units", withIntermediateDirectories: true)

        let configuration = Configuration()
        configuration.buildArguments = ["--scratch-path", scratch]
        let plan = try driver(configuration, shell: RecordingShell()).buildPlan()

        XCTAssertEqual(plan.indexStores, [FilePath("\(scratch)/out").lexicallyNormalized().string])
    }

    func testPlan_everyVariant_hasOneBuildCommandPerVariant() throws {
        let (plan, planShell, built) = try planAndBuild(configuration {
            $0.everyVariant = true
            $0.variantConfigurations = ["all"]
            $0.variantConditions = ["FOO"]
        })

        XCTAssertEqual(plan.commands.count, 3)
        XCTAssertEqual(plan.commands, built)
        XCTAssertEqual(planShell.buildCommands, [])
        XCTAssertEqual(plan.indexStores.count, 3)
    }

    func testPlan_skipBuild_hasNoCommand() throws {
        let (plan, planShell, built) = try planAndBuild(configuration { $0.skipBuild = true })

        XCTAssertEqual(plan.commands, [])
        XCTAssertEqual(built, [])
        XCTAssertEqual(planShell.buildCommands, [])
    }

    func testPlan_configuredIndexStore_isPrintedAsGiven() throws {
        let (plan, planShell, _) = try planAndBuild(configuration {
            $0.skipBuild = true
            $0.indexStorePath = ["/stores/a"]
        })

        XCTAssertEqual(plan.indexStores, ["/stores/a"])
        XCTAssertEqual(planShell.commands, [])
    }
}
