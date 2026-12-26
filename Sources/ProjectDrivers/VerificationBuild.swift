import Shared

/// Runs the commands of a verification build in order, through the shell of the driver.
enum VerificationBuild {
    /// The number of last lines of the build log a failure carries.
    static let logTailLineCount = 40

    static func run(_ commands: [[String]], shell: Shell) throws {
        for command in commands {
            do {
                try shell.exec(command)
            } catch let PeripheryError.shellCommandFailed(cmd, _, output) {
                throw PeripheryError.verificationBuildFailed(cmd: cmd, logTail: logTail(output))
            } catch let PeripheryError.shellCommandKilled(cmd, _, output) {
                throw PeripheryError.verificationBuildFailed(cmd: cmd, logTail: logTail(output))
            }
        }
    }

    static func logTail(_ output: String) -> String {
        output.withoutANSIEscapes.split(separator: "\n", omittingEmptySubsequences: false).suffix(logTailLineCount).joined(separator: "\n")
    }
}
