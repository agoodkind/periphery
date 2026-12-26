import Foundation
import Logger
import Synchronization
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// How a command ended and what it printed.
struct ShellOutput {
    /// The exit status, or the signal that killed the command.
    let status: Int32
    let reason: Process.TerminationReason
    let standardOutput: Data
    let standardError: Data
}

public protocol Shell: Sendable {
    @discardableResult
    func exec(_ args: [String]) throws -> String
    /// Runs a command that writes directly to the standard output and error of this program. Returns the exit status.
    func execStatus(_ args: [String]) throws -> Int32
}

public final class ShellImpl: Shell {
    private let logger: ContextualLogger
    private let store: ShellProcessStore
    // periphery:ignore - assign-only on purpose: holding the sources keeps the signal handlers installed
    /// Only kept alive here, never read; the `Mutex` makes the class `Sendable` on Linux, where
    /// `DispatchSourceSignal` is not.
    private let signalSources: Mutex<[DispatchSourceSignal]>

    /// The signals among `SIGHUP` and `SIGQUIT` that were ignored when the program started, as under `nohup`: read
    /// once, before the first shell ignores them to handle them itself.
    private static let ignoredAtLaunch = Set([SIGHUP, SIGQUIT].filter { signalNumber in
        let previous = signal(signalNumber, SIG_IGN)
        signal(signalNumber, previous)
        return unsafeBitCast(previous, to: Int.self) == unsafeBitCast(SIG_IGN, to: Int.self)
    })

    /// `sigintHandler` runs when `SIGINT`, `SIGTERM`, `SIGHUP` or `SIGQUIT` is received, before the running processes
    /// are stopped with the same signal: they run in sessions of their own, out of reach of the terminal. The program
    /// then exits with the conventional status of the signal, 128 plus its number: 130 for `SIGINT`, 143 for `SIGTERM`,
    /// 129 for `SIGHUP`, 131 for `SIGQUIT`, unless the installed `InterruptionCleanup` gives another. A `SIGHUP` or `SIGQUIT` ignored at launch, as under `nohup`, stays ignored.
    public required init(logger: Logger, sigintHandler: @escaping @Sendable () -> Void = {}) {
        self.logger = logger.contextualized(with: "shell")
        store = .shared

        let sources = [SIGINT, SIGTERM, SIGHUP, SIGQUIT].compactMap { [store] signalNumber -> DispatchSourceSignal? in
            guard !Self.ignoredAtLaunch.contains(signalNumber) else { return nil }

            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
            source.setEventHandler {
                sigintHandler()
                store.stopRunning(signal: signalNumber)
                exit(InterruptionCleanup.shared.run(signal: signalNumber) ?? 128 + signalNumber)
            }
            source.resume()
            return source
        }
        signalSources = Mutex(sources)
    }

    @discardableResult
    public func exec(_ args: [String]) throws -> String {
        let (status, reason, stdout, stderr) = try exec(args)

        if reason == .exit, status == 0 {
            return stdout
        }

        let output = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n").trimmed
        if reason == .uncaughtSignal {
            throw PeripheryError.shellCommandKilled(cmd: args, signal: status, output: output)
        }
        throw PeripheryError.shellCommandFailed(cmd: args, status: status, output: output)
    }

    public func execStatus(_ args: [String]) throws -> Int32 {
        guard let executable = args.first else {
            throw PeripheryError.executableNotFound(name: "", searchPath: [])
        }

        let environment = ProcessInfo.processInfo.environment
        let executableURL = try Self.executableURL(for: executable, environment: environment)
        logger.debug(args.shellQuoted)

        let (status, reason) = try store.runInheritingOutput(executableURL.path, Array(args.dropFirst()), environment: environment)
        return reason == .uncaughtSignal ? 128 + status : status
    }

    // MARK: - Private

    private func exec(_ cmd: [String]) throws -> (Int32, Process.TerminationReason, String, String) {
        guard let executable = cmd.first else {
            throw PeripheryError.executableNotFound(name: "", searchPath: [])
        }

        let environment = ProcessInfo.processInfo.environment
        let executableURL = try Self.executableURL(for: executable, environment: environment)

        logger.debug(cmd.shellQuoted)

        let result = try store.run(executableURL.path, Array(cmd.dropFirst()), environment: environment)

        // Decoded leniently: a stray non UTF-8 byte, such as a Latin-1 path in a compiler warning, must neither
        // fail a successful command nor hide the output of a failed one.
        // swiftlint:disable optional_data_string_conversion
        let standardOutput = String(decoding: result.standardOutput, as: UTF8.self)
        let standardError = String(decoding: result.standardError, as: UTF8.self)
        // swiftlint:enable optional_data_string_conversion

        return (result.status, result.reason, standardOutput, standardError)
    }

    static func parkUntilExit() -> Never {
        while true {
            sleep(60)
        }
    }

    /// Resolves the executable of a command without a shell: a name containing a slash is used as a path,
    /// any other name is looked up in the `PATH` of the given environment.
    static func executableURL(for name: String, environment: [String: String]) throws -> URL {
        if name.contains("/") {
            return URL(fileURLWithPath: name)
        }

        let searchPath = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { !$0.isEmpty }

        for directory in searchPath {
            let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
               !isDirectory.boolValue,
               FileManager.default.isExecutableFile(atPath: candidate.path)
            {
                return candidate
            }
        }

        throw PeripheryError.executableNotFound(name: name, searchPath: searchPath)
    }
}

public extension [String] {
    /// A human-readable, shell-quoted rendering of a command, for display only. Commands are never run through a shell.
    var shellQuoted: String {
        map(\.shellQuotedArgument).joined(separator: " ")
    }
}

public extension String {
    /// The string as a single shell word: unchanged if it only contains safe characters, single-quoted otherwise.
    var shellQuotedArgument: String {
        let safeCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@%+=:,./_-")
        if !isEmpty, unicodeScalars.allSatisfy({ safeCharacters.contains($0) }) {
            return self
        }
        return "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Whether processes are gone. A zombie counts as gone: in a container whose PID 1 does not reap orphans, the
/// orphaned children of a stopped command stay zombies forever, yet `kill(pid, 0)` still succeeds on them.
enum ProcessLiveness {
    /// The state and process group of a `/proc/<pid>/stat` line, read after the last `)` since the command name may
    /// hold spaces and parentheses.
    static func statFields(_ line: String) -> (state: Character, group: pid_t)? {
        guard let close = line.lastIndex(of: ")") else { return nil }

        let fields = line[line.index(after: close)...].split(separator: " ")
        guard fields.count >= 3, let state = fields[0].first, let group = pid_t(fields[2]) else { return nil }

        return (state, group)
    }

    static func isGone(_ pid: pid_t) -> Bool {
        if kill(pid, 0) == -1, errno == ESRCH {
            return true
        }

        #if os(Linux)
            return stat(of: pid).map { $0.state == "Z" } ?? true
        #else
            return false
        #endif
    }

    static func isGroupGone(_ group: pid_t) -> Bool {
        if kill(-group, 0) == -1, errno == ESRCH {
            return true
        }

        #if os(Linux)
            let entries: [String]
            do {
                entries = try FileManager.default.contentsOfDirectory(atPath: "/proc")
            } catch {
                return false
            }
            return entries.compactMap { pid_t($0) }.allSatisfy { pid in
                guard let fields = stat(of: pid) else { return true }

                return fields.group != group || fields.state == "Z"
            }
        #else
            return false
        #endif
    }

    #if os(Linux)
        /// `nil` when the entry cannot be read: the process exited in between, so it is gone.
        private static func stat(of pid: pid_t) -> (state: Character, group: pid_t)? {
            do {
                return try statFields(String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8))
            } catch {
                return nil
            }
        }
    #endif
}
