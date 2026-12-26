import Foundation
import Shared
import Synchronization

/// Writes the changes of a plan, each file atomically and only if it still holds the bytes the change was planned on.
public enum FixWriter {
    /// Writes every change or none: each file is checked before the first write, and when a write fails, the files
    /// already written get their original bytes back.
    public static func apply(_ plan: FixPlan) throws {
        try apply(plan, setPermissions: setPermissions)
    }

    /// Writes every change or none, then runs `verify`, such as a build of the project: when it throws, every file
    /// written gets its original bytes back. Until `verify` returns, a signal that stops the program first restores
    /// every written file too; files that cannot be restored are listed on stderr and the program exits with
    /// `ExitCodes.fixLeftFilesModifiedStatus` instead of the status of the signal.
    public static func apply(_ plan: FixPlan, verify: () throws -> Void) throws {
        try apply(plan, setPermissions: setPermissions, interruption: .shared, verify: verify)
    }

    /// `interruption` is the cleanup that the signal handlers run; `awaitExit` waits for the handler that took it to
    /// exit the program, which tests replace.
    static func apply(
        _ plan: FixPlan,
        setPermissions: @escaping PermissionSetter,
        interruption: InterruptionCleanup,
        report: @escaping @Sendable (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) },
        awaitExit: () throws -> Void = { while true {
            pause()
        } },
        verify: () throws -> Void
    ) throws {
        // Installed before the first write: a signal at any point restores the files written so far.
        let restorer = Restorer(setPermissions: setPermissions)
        interruption.install { _ in
            let notRestored = restorer.restore()
            guard notRestored.isEmpty else {
                report(PeripheryError.fixLeftFilesModified(reason: "Interrupted while writing or verifying the fixes.", paths: notRestored).description)
                return ExitCodes.selected.fixLeftFilesModifiedStatus
            }

            if restorer.wroteAny {
                report("Interrupted: every file was restored to its original bytes.")
            }
            return nil
        }

        do {
            try apply(plan, setPermissions: setPermissions, didWrite: restorer.record) {
                guard interruption.remove() else { try awaitExit(); return }
            }
        } catch {
            interruption.remove()
            throw error
        }
        let verification = Result { try verify() }
        guard interruption.remove() else {
            try awaitExit()
            return
        }
        guard case let .failure(error) = verification else { return }

        let notRestored = restorer.restore()
        guard notRestored.isEmpty else {
            throw PeripheryError.fixLeftFilesModified(reason: "Verifying the fixes failed: \(error)", paths: notRestored)
        }

        throw PeripheryError.underlyingError(FixWriterError.verificationFailed(error))
    }

    /// Records the files written so far and gives them their original bytes back, from the signal handler as well as
    /// from the program.
    private final class Restorer: @unchecked Sendable {
        private let setPermissions: PermissionSetter
        private let written = Mutex<[FixPlan.Change]>([])

        init(setPermissions: @escaping PermissionSetter) {
            self.setPermissions = setPermissions
        }

        func record(_ change: FixPlan.Change) {
            written.withLock { $0.append(change) }
        }

        var wroteAny: Bool {
            written.withLock { !$0.isEmpty }
        }

        func restore() -> [String] {
            FixWriter.restore(written.withLock { $0 }, setPermissions: setPermissions).map(\.path.string)
        }
    }

    /// Gives the temporary file the permissions of the file it replaces; tests inject a failure there.
    typealias PermissionSetter = (_ permissions: Any, _ path: String) throws -> Void

    /// `didWrite` is told of each file written; `willRollBack` runs before the written files are restored after a
    /// failed write.
    static func apply(
        _ plan: FixPlan,
        setPermissions: PermissionSetter,
        didWrite: (FixPlan.Change) -> Void = { _ in },
        willRollBack: () throws -> Void = {}
    ) throws {
        for change in plan.changes where try !holds(change.original, change) {
            throw PeripheryError.underlyingError(FixWriterError.fileChanged(change.path.string))
        }

        var written: [FixPlan.Change] = []
        do {
            for change in plan.changes {
                guard try write(change.fixed, to: change, ifHolding: change.original, setPermissions: setPermissions) else {
                    throw PeripheryError.underlyingError(FixWriterError.fileChanged(change.path.string))
                }

                written.append(change)
                didWrite(change)
            }
        } catch {
            try willRollBack()
            let notRestored = restore(written, setPermissions: setPermissions)
            guard notRestored.isEmpty else {
                throw PeripheryError.fixLeftFilesModified(reason: "Writing the fixes failed: \(error)", paths: notRestored.map(\.path.string))
            }

            throw error
        }
    }

    /// Gives each file of the plan that holds its fixed bytes its original bytes back, after a failed verification or,
    /// later, an interruption; returns the changes that could not be restored. A file already holding its original
    /// bytes is left as is.
    static func restore(_ plan: FixPlan, setPermissions: PermissionSetter = setPermissions(_:of:)) -> [FixPlan.Change] {
        let written = plan.changes.filter { change in
            do {
                return try !holds(change.original, change)
            } catch {
                return true
            }
        }
        return restore(written, setPermissions: setPermissions)
    }

    // MARK: - Private

    /// Gives each written file its original bytes back; returns those that changed since and keep their fixes.
    private static func restore(_ written: [FixPlan.Change], setPermissions: PermissionSetter) -> [FixPlan.Change] {
        written.filter { change in
            do {
                return try !write(change.original, to: change, ifHolding: change.fixed, setPermissions: setPermissions)
            } catch {
                return true
            }
        }
    }

    /// The real path of the file, which must still be the one the planner checked: a link created since, on one of
    /// its directories, could lead outside the project.
    private static func realPath(of change: FixPlan.Change) throws -> String {
        let path = RealPath.resolve(change.path.string)
        guard path == change.realPath else {
            throw PeripheryError.underlyingError(FixWriterError.pathChanged(change.path.string))
        }

        return path
    }

    private static func holds(_ expected: [UInt8], _ change: FixPlan.Change) throws -> Bool {
        let url = try URL(fileURLWithPath: realPath(of: change))
        return try [UInt8](Data(contentsOf: url)) == expected
    }

    private static func setPermissions(_ permissions: Any, of path: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
    }

    /// Writes the bytes to a temporary file next to the file, gives it the permissions of the file, then renames it
    /// over the file: the file holds its previous bytes or the new ones, never a mix.
    private static func write(_ bytes: [UInt8], to change: FixPlan.Change, ifHolding expected: [UInt8], setPermissions: PermissionSetter) throws -> Bool {
        let path = try realPath(of: change)
        guard try holds(expected, change) else { return false }

        let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions]
        let url = URL(fileURLWithPath: path)
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).periphery-\(UUID().uuidString)")
        do {
            try Data(bytes).write(to: temporary, options: .withoutOverwriting)
            if let permissions {
                try setPermissions(permissions, temporary.path)
            }
            if rename(temporary.path, path) != 0 {
                let code = errno
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
            }
        } catch {
            try removeTemporaryFile(temporary, after: error)
            throw error
        }
        return true
    }

    private static func removeTemporaryFile(_ temporary: URL, after error: Error) throws {
        guard FileManager.default.fileExists(atPath: temporary.path) else { return }

        do {
            try FileManager.default.removeItem(at: temporary)
        } catch let removal {
            throw PeripheryError.underlyingError(FixWriterError.temporaryFileLeft(temporary.path, error, removal))
        }
    }
}

enum FixWriterError: Error, CustomStringConvertible {
    case fileChanged(String)
    case pathChanged(String)
    case temporaryFileLeft(String, Error, Error)
    case verificationFailed(Error)

    var description: String {
        switch self {
        case let .fileChanged(path):
            "\(path) changed since the fixes were planned, no file was written."
        case let .pathChanged(path):
            "\(path) now leads to another file through a symbolic link, no file was written."
        case let .temporaryFileLeft(path, error, removal):
            "Writing the fixes failed (\(error)), and the temporary file \(path) could not be removed (\(removal))."
        case let .verificationFailed(error):
            "Verifying the fixes failed, every file was restored to its original bytes: \(error)"
        }
    }
}
