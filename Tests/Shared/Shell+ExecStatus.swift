import Shared

/// Only the Bazel project driver runs commands with `execStatus`. The shells of the other tests refuse them.
public extension Shell {
    func execStatus(_ args: [String]) throws -> Int32 {
        throw PeripheryError.shellCommandFailed(cmd: args, status: 1, output: "unexpected command")
    }
}
