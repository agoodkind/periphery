import Foundation
import Synchronization
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import CStdio
    import Glibc
#endif

/// Runs the commands of the shell and of git, each in a session of its own, so that a signal stops every process a
/// command started, not only the one launched here.
final class ShellProcessStore: Sendable {
    /// The store of the shell and of git, which the signal handlers of the shell stop.
    static let shared = ShellProcessStore()

    private struct State {
        /// The running commands, whose process ID is also the ID of their session and process group.
        var groups: Set<pid_t> = []
        var stopping = false
    }

    private let state = Mutex(State())
    private let gracePeriod: Duration

    /// How long the outputs are still read once the command has exited, while a process it left running holds them.
    private static let drainPeriod = Duration.seconds(1)

    /// `gracePeriod` is how long the processes have to exit after the signal before they are killed. Restores the
    /// default action of `SIGCHLD`: ignored, as a parent may leave it, the commands would be reaped by the system and
    /// waiting for them would fail.
    init(gracePeriod: Duration = .seconds(5)) {
        self.gracePeriod = gracePeriod
        signal(SIGCHLD, SIG_DFL)
    }

    /// Whether the running processes have been told to stop, in which case the program is about to exit.
    var isStopping: Bool {
        state.withLock(\.stopping)
    }

    /// The number of running commands.
    var count: Int {
        state.withLock(\.groups.count)
    }

    /// Interrupts (`SIGINT`) or terminates (`SIGTERM`) every process of the running commands and waits for them to
    /// exit, killing those left once the grace period has passed. No command is launched afterwards.
    func stopRunning(signal: Int32) {
        let groups = state.withLock { state in
            state.stopping = true
            return state.groups
        }
        for group in groups {
            kill(-group, signal)
        }
        guard !Self.waitUntilGone(groups, timeout: gracePeriod) else { return }

        for group in groups {
            kill(-group, SIGKILL)
        }
        _ = Self.waitUntilGone(groups, timeout: .seconds(1))
    }

    /// Runs the executable with both outputs captured. Once the store is stopping, the command is not launched, or its
    /// result not returned: the call never returns, as the signal handler is about to exit with the status of the signal.
    func run(_ executable: String, _ arguments: [String], environment: [String: String]) throws -> ShellOutput {
        // Launched and recorded at once, so that a signal either finds the command or keeps it from being launched,
        // and so that no other command is launched while the ends of the pipes are not marked close-on-exec yet.
        let launched = try state.withLock { state -> Launch? in
            guard !state.stopping else { return nil }

            let launch = try Self.launch(executable, arguments, environment: environment)
            state.groups.insert(launch.pid)
            return launch
        }
        guard let launched else {
            ShellImpl.parkUntilExit()
        }

        let pid = launched.pid
        var termination: (Int32, Process.TerminationReason)?
        let outputs = Result { try Self.collect([launched.output, launched.error], of: pid, termination: &termination) }
        let exited = Result { try termination ?? Self.waitForExit(of: pid) }
        state.withLock { _ = $0.groups.remove(pid) }
        if isStopping {
            ShellImpl.parkUntilExit()
        }

        let (status, reason) = try exited.get()
        let output = try outputs.get()
        return ShellOutput(status: status, reason: reason, standardOutput: output[0], standardError: output[1])
    }

    /// Runs the executable with the standard output and error of this program. As with `run`, the call never returns
    /// once the store is stopping.
    func runInheritingOutput(_ executable: String, _ arguments: [String], environment: [String: String]) throws -> (Int32, Process.TerminationReason) {
        let launched = try state.withLock { state -> pid_t? in
            guard !state.stopping else { return nil }

            let pid = try Self.spawn(executable, arguments, environment: environment, output: STDOUT_FILENO, error: STDERR_FILENO)
            state.groups.insert(pid)
            return pid
        }
        guard let pid = launched else {
            ShellImpl.parkUntilExit()
        }

        let exited = Result { try Self.waitForExit(of: pid) }
        state.withLock { _ = $0.groups.remove(pid) }
        if isStopping {
            ShellImpl.parkUntilExit()
        }
        return try exited.get()
    }

    // MARK: - Private

    #if canImport(Darwin)
        private static let spawnFlags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
    #else
        /// `POSIX_SPAWN_SETSID` of glibc 2.26 and later is a GNU extension, written out as Swift may not import it.
        private static let spawnFlags = 0x80 | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
    #endif

    /// The signals that the command gets back to their default action, which ignoring them here would otherwise pass on.
    private static let defaultSignals = [SIGHUP, SIGINT, SIGQUIT, SIGPIPE, SIGTERM, SIGCHLD]

    /// Launches the command in a new session, whose process group a signal reaches as a whole, with the default action
    /// of the signals and no blocked signal, whatever the thread that launches it ignores or blocks. A session rather
    /// than a process group alone: without a controlling terminal, a tool that would prompt on it fails instead of
    /// being stopped for reading the terminal from the background.
    private static func spawn(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String],
        output: Int32,
        error: Int32
    ) throws -> pid_t {
        #if canImport(Darwin)
            var actions: posix_spawn_file_actions_t?
            var attributes: posix_spawnattr_t?
        #else
            var actions = posix_spawn_file_actions_t()
            var attributes = posix_spawnattr_t()
        #endif
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        try check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))
        try check(posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO))
        try check(posix_spawn_file_actions_adddup2(&actions, error, STDERR_FILENO))

        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        var defaults = sigset_t()
        sigemptyset(&defaults)
        for signal in defaultSignals {
            sigaddset(&defaults, signal)
        }
        var mask = sigset_t()
        sigemptyset(&mask)
        try check(posix_spawnattr_setsigdefault(&attributes, &defaults))
        try check(posix_spawnattr_setsigmask(&attributes, &mask))
        try check(posix_spawnattr_setflags(&attributes, Int16(spawnFlags)))

        let argv = ([executable] + arguments).map { strdup($0) } + [nil]
        let envp = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            for pointer in argv + envp {
                free(pointer)
            }
        }

        var pid: pid_t = 0
        try check(posix_spawn(&pid, executable, &actions, &attributes, argv, envp))
        return pid
    }

    /// A launched command and the read ends of the pipes of its standard output and error.
    private struct Launch {
        let pid: pid_t
        let output: Int32
        let error: Int32
    }

    /// Launches the command with its outputs on new pipes, whose write ends are closed here once it has them.
    private static func launch(_ executable: String, _ arguments: [String], environment: [String: String]) throws -> Launch {
        let outputPipe = try makePipe()
        defer { close(outputPipe.write) }
        let errorPipe: (read: Int32, write: Int32)
        do {
            errorPipe = try makePipe()
        } catch {
            close(outputPipe.read)
            throw error
        }
        defer { close(errorPipe.write) }

        do {
            let pid = try spawn(executable, arguments, environment: environment, output: outputPipe.write, error: errorPipe.write)
            return Launch(pid: pid, output: outputPipe.read, error: errorPipe.read)
        } catch {
            close(outputPipe.read)
            close(errorPipe.read)
            throw error
        }
    }

    /// A pipe whose ends are closed in every launched command but the one they are given to.
    private static func makePipe() throws -> (read: Int32, write: Int32) {
        var fds: [Int32] = [-1, -1]
        #if os(Linux)
            // Atomic, where `pipe` then `fcntl` would leave the ends inheritable for a moment.
            let result = periphery_pipe_cloexec(&fds)
        #else
            let result = pipe(&fds)
        #endif
        guard result == 0 else { throw posixError(errno) }

        #if !os(Linux)
            for fd in fds where fcntl(fd, F_SETFD, FD_CLOEXEC) == -1 {
                let error = posixError(errno)
                for fd in fds {
                    close(fd)
                }
                throw error
            }
        #endif
        return (fds[0], fds[1])
    }

    /// Reads both outputs at once, so that neither fills up while the command waits to write to the other, until they
    /// close or, once the command has exited, until the drain period has passed: a process the command left running
    /// may hold them open for as long as it lives. Reaps the command if it exits meanwhile.
    private static func collect(
        _ fds: [Int32],
        of pid: pid_t,
        termination: inout (Int32, Process.TerminationReason)?
    ) throws -> [Data] {
        defer {
            for fd in fds {
                close(fd)
            }
        }

        var outputs = fds.map { _ in Data() }
        var open = fds.map { _ in true }
        var drainDeadline: ContinuousClock.Instant?
        var buffer = [UInt8](repeating: 0, count: 65536)

        while open.contains(true) {
            if termination == nil, let exited = try exitIfExited(of: pid) {
                termination = exited
                drainDeadline = .now + drainPeriod
            }
            if let drainDeadline, ContinuousClock.now >= drainDeadline {
                break
            }

            let indices = fds.indices.filter { open[$0] }
            var polled = indices.map { pollfd(fd: fds[$0], events: Int16(POLLIN), revents: 0) }
            guard poll(&polled, nfds_t(polled.count), 100) != -1 else {
                guard errno == EINTR else { throw posixError(errno) }

                continue
            }

            for (index, entry) in zip(indices, polled) where entry.revents != 0 {
                let count = read(entry.fd, &buffer, buffer.count)
                if count > 0 {
                    outputs[index].append(contentsOf: buffer[..<count])
                } else if count == 0 {
                    open[index] = false
                } else if errno != EINTR, errno != EAGAIN {
                    throw posixError(errno)
                }
            }
        }

        return outputs
    }

    /// Reaps the command: its exit status, or the signal that killed it.
    private static func waitForExit(of pid: pid_t) throws -> (Int32, Process.TerminationReason) {
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 {
            guard errno == EINTR else { throw posixError(errno) }
        }
        return termination(from: status)
    }

    /// Reaps the command if it has exited, without waiting.
    private static func exitIfExited(of pid: pid_t) throws -> (Int32, Process.TerminationReason)? {
        var status: Int32 = 0
        while true {
            switch waitpid(pid, &status, WNOHANG) {
            case pid:
                return termination(from: status)
            case 0:
                return nil
            default:
                guard errno == EINTR else { throw posixError(errno) }
            }
        }
    }

    private static func termination(from status: Int32) -> (Int32, Process.TerminationReason) {
        let signal = status & 0x7F
        return signal == 0 ? ((status >> 8) & 0xFF, .exit) : (signal, .uncaughtSignal)
    }

    /// Whether every process of the groups exited within the timeout.
    private static func waitUntilGone(_ groups: Set<pid_t>, timeout: Duration) -> Bool {
        let deadline = ContinuousClock.now + timeout
        while true {
            if groups.allSatisfy(ProcessLiveness.isGroupGone) {
                return true
            }
            if ContinuousClock.now >= deadline {
                return false
            }
            usleep(10000)
        }
    }

    private static func check(_ result: Int32) throws {
        guard result == 0 else { throw posixError(result) }
    }

    private static func posixError(_ code: Int32) -> Error {
        POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
    }
}
