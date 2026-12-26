import Configuration
import Foundation
@testable import Frontend
import ProjectDrivers
import Shared
import SystemPackage
@testable import TestShared
import XCTest

/// `scan --print-commands`: what it prints, and that the configuration is still checked first.
final class PrintCommandsTest: XCTestCase {
    private struct DriverStub: ProjectDriver {
        let buildPlanResult: BuildPlan

        func build() throws {
            XCTFail("--print-commands must not build")
        }

        func buildPlan() throws -> BuildPlan {
            buildPlanResult
        }
    }

    func testRender_printsOneQuotedCommandPerLine_thenTheIndexStores() {
        let plan = BuildPlan(
            commands: [["swift", "build", "--build-tests", "-c", "debug"], ["swift", "build", "--build-tests", "-Xswiftc", "-DMY FLAG"]],
            indexStores: ["/p/.build/debug/index/store"]
        )

        XCTAssertEqual(BuildPlanReport.render(plan, configuration: Configuration()), """
        # Build
        swift build --build-tests -c debug
        swift build --build-tests -Xswiftc '-DMY FLAG'
        # Index stores
        /p/.build/debug/index/store
        """)
    }

    func testRender_skipBuild_saysNoBuildWouldRun() {
        let configuration = Configuration()
        configuration.skipBuild = true

        let output = BuildPlanReport.render(BuildPlan(indexStores: ["/s"]), configuration: configuration)

        XCTAssertTrue(output.contains("# No build would run: '--skip-build' is set."), output)
    }

    func testPlan_derivedDataPath_skipsTheBuildAndNamesTheFolders() throws {
        let configuration = Configuration()
        configuration.derivedDataPath = ["/dd"]

        let plan = try BuildPlanReport.plan(of: DriverStub(buildPlanResult: BuildPlan()), configuration: configuration)

        XCTAssertEqual(plan.indexStores, ["/dd (DerivedData)"])
        XCTAssertFalse(configuration.skipBuild, "the configuration is left as it was")
        XCTAssertTrue(BuildPlanReport.render(plan, configuration: configuration).contains("'--derived-data-path' skips the build"))
    }

    func testOption_isParsed() throws {
        XCTAssertTrue(try ScanCommand.parse(["--print-commands"]).buildOptions.printCommands)
        XCTAssertFalse(try ScanCommand.parse([]).buildOptions.printCommands)
    }

    func testPreflightError_stillEndsWithTheConfigurationExitCode() throws {
        let directory = try makeTemporaryDirectory("periphery-print-commands")
        let previous = FileManager.default.currentDirectoryPath
        defer {
            FileManager.default.changeCurrentDirectoryPath(previous)
            try? FileManager.default.removeItem(at: directory)
        }
        let command = try ScanCommand.parse(["--print-commands", "--skip-build", "--strict-baseline", "--project-root", directory.path])

        XCTAssertThrowsError(try command.run()) { error in
            XCTAssertEqual(PeripheryCommand.exitStatus(for: error, mode: .v2, duringParsing: false), 2, "\(error)")
        }
    }
}
