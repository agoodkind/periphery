#if os(macOS)
    import Configuration
    import Foundation
    import Logger
    @testable import ProjectDrivers
    import Shared
    import SystemPackage
    import TestShared
    @testable import XcodeSupport
    import XCTest

    /// `--print-commands` on an Xcode project: the plan names the `xcodebuild` commands the driver's build runs, one
    /// per scheme and variant, and runs none of them.
    final class XcodeBuildPlanTest: XCTestCase {
        private final class RecordingShell: Shell, @unchecked Sendable {
            private(set) var commands: [[String]] = []

            var buildCommands: [[String]] {
                commands.filter { $0.contains("build-for-testing") }
            }

            func exec(_ args: [String]) throws -> String {
                commands.append(args)
                return args.contains("-showBuildSettings") ? "[]" : "Xcode 0.0"
            }
        }

        private final class ProjectStub: XcodeProjectlike {
            let path = FilePath("/tmp/Sample/Sample.xcodeproj")
            let targets: Set<XcodeTarget> = []
            let type = "project"
            let sourceRoot = FilePath("/tmp/Sample")

            func schemes(additionalArguments _: [String]) throws -> Set<String> {
                []
            }
        }

        private let logger = Logger(quiet: true, verbose: false, colorMode: .never)

        private func driver(_ configuration: Configuration, shell: RecordingShell) -> XcodeProjectDriver {
            XcodeProjectDriver(
                logger: logger,
                configuration: configuration,
                xcodebuild: Xcodebuild(shell: shell, logger: logger, cacheDirectory: TestCacheDirectory.path),
                project: ProjectStub(),
                schemes: ["SchemeA", "SchemeB"]
            )
        }

        private func planAndBuild(_ configuration: Configuration) throws -> (plan: BuildPlan, planShell: RecordingShell, built: [[String]]) {
            let planShell = RecordingShell()
            let plan = try driver(configuration, shell: planShell).buildPlan()
            let buildShell = RecordingShell()
            try driver(configuration, shell: buildShell).build()
            return (plan, planShell, buildShell.buildCommands)
        }

        func testBuildCommand_isTheCommandBuildRuns() throws {
            let shell = RecordingShell()
            let xcodebuild = Xcodebuild(shell: shell, logger: logger, cacheDirectory: TestCacheDirectory.path)

            let command = try xcodebuild.buildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: ["-quiet"])
            XCTAssertEqual(shell.buildCommands, [])
            try xcodebuild.build(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: ["-quiet"])

            XCTAssertEqual(shell.buildCommands, [command])
            XCTAssertEqual(Array(command.prefix(5)), ["xcodebuild", "-project", "/tmp/Sample/Sample.xcodeproj", "-scheme", "SchemeA"])
        }

        func testVerificationBuildCommand_buildsWithoutTestsNorIndex() throws {
            let xcodebuild = Xcodebuild(shell: RecordingShell(), logger: logger, cacheDirectory: TestCacheDirectory.path)
            let arguments = ["-destination", "generic/platform=iOS"]

            let build = try xcodebuild.buildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments)
            let verification = try xcodebuild.verificationBuildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments, buildTests: false)

            XCTAssertEqual(verification.count, build.count - 1, "a build setting takes the place of the option and its value")
            XCTAssertFalse(verification.contains("-enableCodeCoverage"))
            XCTAssertFalse(verification.contains("NO"))
            XCTAssertEqual(verification[verification.count - 3], "CLANG_COVERAGE_MAPPING=NO")
            XCTAssertEqual(Array(verification.suffix(2)), arguments)
            XCTAssertTrue(verification.contains("build"))
            XCTAssertFalse(verification.contains("build-for-testing"))
            XCTAssertTrue(verification.contains("COMPILER_INDEX_STORE_ENABLE=NO"))
            XCTAssertTrue(verification.contains("INDEX_ENABLE_DATA_STORE=NO"))
            XCTAssertEqual(verification[verification.firstIndex(of: "-derivedDataPath")! + 1], build[build.firstIndex(of: "-derivedDataPath")! + 1])
        }

        func testVerificationBuildCommand_withoutTests_leavesOutTheCodeCoverageOptionOfTheUser() throws {
            let xcodebuild = Xcodebuild(shell: RecordingShell(), logger: logger, cacheDirectory: TestCacheDirectory.path)
            // The setting has the text of one of periphery' own arguments, which the verification replaces.
            let arguments = ["COMPILER_INDEX_STORE_ENABLE=YES", "-enableCodeCoverage", "YES", "-destination", "generic/platform=iOS"]

            let command = try xcodebuild.verificationBuildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments, buildTests: false)

            XCTAssertEqual(Array(command.suffix(4)), ["INDEX_ENABLE_DATA_STORE=NO", "COMPILER_INDEX_STORE_ENABLE=YES", "-destination", "generic/platform=iOS"])
            XCTAssertFalse(command.contains("-enableCodeCoverage"))
            XCTAssertFalse(command.contains("YES"))
            XCTAssertFalse(command.contains("CLANG_COVERAGE_MAPPING=NO"))
        }

        func testVerificationBuildCommand_withTests_keepsTheCodeCoverageOptionOfTheUser() throws {
            let xcodebuild = Xcodebuild(shell: RecordingShell(), logger: logger, cacheDirectory: TestCacheDirectory.path)
            let arguments = ["-enableCodeCoverage", "YES"]

            let command = try xcodebuild.verificationBuildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments, buildTests: true)

            XCTAssertEqual(command.filter { $0 == "-enableCodeCoverage" }.count, 1)
            XCTAssertEqual(Array(command.suffix(2)), arguments)
        }

        func testVerificationBuildCommand_withTests_isTheBuildCommandWithoutIndex() throws {
            let xcodebuild = Xcodebuild(shell: RecordingShell(), logger: logger, cacheDirectory: TestCacheDirectory.path)
            let arguments = ["-destination", "generic/platform=iOS"]

            let build = try xcodebuild.buildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments)
            let verification = try xcodebuild.verificationBuildCommand(project: ProjectStub(), scheme: "SchemeA", allSchemes: ["SchemeA"], additionalArguments: arguments, buildTests: true)

            XCTAssertEqual(verification, build.map { $0.hasSuffix("_STORE_ENABLE=YES") || $0.hasSuffix("_DATA_STORE=YES") ? $0.replacingOccurrences(of: "=YES", with: "=NO") : $0 })
            XCTAssertTrue(verification.contains("build-for-testing"))
        }

        func testPlan_hasOneCommandPerScheme_andRunsNoBuild() throws {
            let configuration = Configuration()
            configuration.buildArguments = ["SWIFT_TREAT_WARNINGS_AS_ERRORS=NO"]

            let (plan, planShell, built) = try planAndBuild(configuration)

            XCTAssertEqual(plan.commands.count, 2)
            for command in plan.commands {
                let index = try XCTUnwrap(command.firstIndex(of: "-enableCodeCoverage"))
                XCTAssertEqual(Array(command[index ... index + 2]), ["-enableCodeCoverage", "NO", "-quiet"])
            }
            XCTAssertEqual(plan.commands, built)
            XCTAssertEqual(planShell.buildCommands, [])
            XCTAssertEqual(plan.indexStores.count, 1)
            XCTAssertTrue(plan.indexStores[0].hasSuffix("/Index.noindex/DataStore"))
        }

        func testPlan_everyVariant_hasOneCommandPerSchemeAndVariant() throws {
            let configuration = Configuration()
            configuration.everyVariant = true
            configuration.variantPlatforms = ["macOS", "iOS"]
            configuration.variantConfigurations = ["Debug"]

            let (plan, planShell, built) = try planAndBuild(configuration)

            XCTAssertEqual(plan.commands, built)
            XCTAssertEqual(planShell.buildCommands, [])
            XCTAssertEqual(plan.indexStores.count, Set(plan.indexStores).count)
            XCTAssertGreaterThan(plan.indexStores.count, 1)
        }

        func testPlan_codeCoverageOptionOfTheConfigurationFile_isKeptOnce() throws {
            let files = [
                "build_arguments:\n  - -enableCodeCoverage\n  - \"YES\"\n",
                "version: 2\nbuild:\n  arguments:\n    - -enableCodeCoverage\n    - \"YES\"\n",
            ]
            for yaml in files {
                let file = FilePath(NSTemporaryDirectory()).appending("periphery-coverage-\(UUID().uuidString).yml")
                try yaml.write(toFile: file.string, atomically: true, encoding: .utf8)
                defer { XCTAssertNoThrow(try FileManager.default.removeItem(atPath: file.string)) }
                let configuration = Configuration()
                try configuration.load(from: file) { XCTFail("unexpected warning: \($0)") }

                let commands = try driver(configuration, shell: RecordingShell()).buildPlan().commands

                XCTAssertEqual(commands.count, 2)
                for command in commands {
                    XCTAssertEqual(command.filter { $0 == "-enableCodeCoverage" }.count, 1, yaml)
                    XCTAssertEqual(Array(command.suffix(2)), ["-enableCodeCoverage", "YES"], yaml)
                }
            }
        }

        func testPlan_skipBuild_hasNoCommand() throws {
            let configuration = Configuration()
            configuration.skipBuild = true

            let (plan, planShell, built) = try planAndBuild(configuration)

            XCTAssertEqual(plan.commands, [])
            XCTAssertEqual(built, [])
            XCTAssertEqual(planShell.buildCommands, [])
        }
    }
#endif
