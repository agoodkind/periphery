import Foundation
import Synchronization

/// The exit status contract: `v1` keeps the historical statuses, `v2` tells findings from failures.
public enum ExitCodes: String, CaseIterable, Equatable, Sendable {
    case v1
    case v2

    public static let `default` = ExitCodes.v1

    /// The contract in effect for the process: the `--exit-codes` option as soon as it is parsed, then the resolved
    /// configuration once the configuration file is loaded.
    public static var selected: ExitCodes {
        get { selection.withLock { $0 } }
        set { selection.withLock { $0 = newValue } }
    }

    private static let selection = Mutex<ExitCodes>(.default)

    /// The status of a `fix --apply` that leaves files holding their fixes, because they could not be restored after a
    /// failed write, a failed verification or an interruption: 1 with `v1`, like any failure; with `v2`, 4, distinct
    /// from every failure class.
    public var fixLeftFilesModifiedStatus: Int32 {
        switch self {
        case .v1: EXIT_FAILURE
        case .v2: 4
        }
    }
}

/// The class of a failure, which gives its exit status under each contract.
public enum FailureClass: CaseIterable, Equatable, Sendable {
    /// Results with `--strict`, or stale baseline entries with `--strict-baseline`.
    case findings
    /// An invalid configuration: the file, a value, options that cannot be combined, a refused path.
    case configuration
    /// The project, its build, its index store, git or another external tool.
    case project

    public func exitStatus(for mode: ExitCodes) -> Int32 {
        switch mode {
        case .v1:
            EXIT_FAILURE
        case .v2:
            switch self {
            case .findings: 1
            case .configuration: 2
            case .project: 3
            }
        }
    }
}
