import Synchronization

/// A cleanup that the signal handlers of the shell run once the running commands are stopped and before the program
/// exits, such as restoring the files that `fix --apply` wrote while it verifies them. At most one is installed, and it
/// runs at most once: either the signal handler takes it, or its owner removes it.
public final class InterruptionCleanup: Sendable {
    /// The cleanup that the signal handlers of the shell run.
    public static let shared = InterruptionCleanup()

    /// Takes the number of the signal; returns the exit status to use instead of the conventional one, or nil.
    public typealias Cleanup = @Sendable (_ signal: Int32) -> Int32?

    private enum State {
        case idle
        case installed(Cleanup)
        case running
    }

    private let state = Mutex(State.idle)

    public init() {}

    public var isInstalled: Bool {
        state.withLock { state in
            if case .installed = state {
                return true
            }
            return false
        }
    }

    public func install(_ cleanup: @escaping Cleanup) {
        state.withLock { $0 = .installed(cleanup) }
    }

    /// Removes the cleanup; returns false when a signal handler has already taken it, in which case the program is
    /// about to exit once it has run.
    @discardableResult
    public func remove() -> Bool {
        state.withLock { state in
            if case .running = state {
                return false
            }
            state = .idle
            return true
        }
    }

    /// Runs the installed cleanup, if any, and keeps any other from running; returns its exit status.
    public func run(signal: Int32) -> Int32? {
        let cleanup: Cleanup? = state.withLock { state in
            guard case let .installed(cleanup) = state else { return nil }

            state = .running
            return cleanup
        }
        return cleanup?(signal)
    }
}
