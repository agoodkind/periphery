import Configuration
import ProjectDrivers
import Shared

/// What `scan --print-commands` prints: the build commands the scan would run and the index stores it would read.
enum BuildPlanReport {
    /// The plan of `driver`, with the build skipped as the scan skips it when index stores or DerivedData folders are
    /// given.
    static func plan(of driver: ProjectDriver, configuration: Configuration) throws -> BuildPlan {
        let skipBuild = configuration.skipBuild
        if !configuration.indexStorePath.isEmpty || !configuration.derivedDataPath.isEmpty {
            configuration.skipBuild = true
        }
        defer { configuration.skipBuild = skipBuild }

        var plan = try driver.buildPlan()
        if !configuration.derivedDataPath.isEmpty {
            plan.indexStores = configuration.indexStorePath.map(\.string) + configuration.derivedDataPath.map { "\($0.string) (DerivedData)" }
        }
        return plan
    }

    static func render(_ plan: BuildPlan, configuration: Configuration) -> String {
        var lines = ["# Build"]
        if plan.commands.isEmpty {
            lines.append("# No build would run: \(noBuildReason(configuration)).")
        } else {
            lines += plan.commands.map(\.shellQuoted)
        }
        lines.append("# Index stores")
        lines += plan.indexStores.isEmpty ? ["# Those of the generic project configuration."] : plan.indexStores
        return lines.joined(separator: "\n")
    }

    private static func noBuildReason(_ configuration: Configuration) -> String {
        if !configuration.derivedDataPath.isEmpty {
            "'--derived-data-path' skips the build"
        } else if !configuration.indexStorePath.isEmpty {
            "'--index-store-path' skips the build"
        } else if configuration.skipBuild {
            "'--skip-build' is set"
        } else {
            "periphery does not build this project"
        }
    }
}
