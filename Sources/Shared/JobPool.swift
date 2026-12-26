import Foundation
import Synchronization

public struct JobPool<Job: Sendable>: Sendable {
    let jobs: [Job]

    public init(jobs: [Job]) {
        self.jobs = jobs
    }

    public func forEach(_ block: @escaping @Sendable (Job) throws -> Void) throws {
        try runThrowing(block)
    }

    /// Throwing variant
    public func flatMap<Result: Sendable>(_ block: @escaping @Sendable (Job) throws -> [Result]) throws -> [Result] {
        let results = JobPoolResults<Result>()

        try runThrowing { job in
            let result = try block(job)
            results.append(result)
        }

        return results.all
    }

    /// Non-throwing variant
    public func flatMap<Result: Sendable>(_ block: @escaping @Sendable (Job) -> [Result]) -> [Result] {
        let results = JobPoolResults<Result>()

        _ = run { job in
            let result = block(job)
            results.append(result)
            return nil
        }

        return results.all
    }

    // MARK: - Private

    private func runThrowing(_ block: @escaping @Sendable (Job) throws -> Void) throws {
        let firstError = run { job in
            do {
                try block(job)
                return nil
            } catch {
                return error
            }
        }

        if let firstError {
            throw firstError
        }
    }

    /// Runs every job and waits for all of them. No new job starts once one has returned an error, and the first error
    /// is returned.
    private func run(_ block: @escaping @Sendable (Job) -> (any Error)?) -> (any Error)? {
        guard !jobs.isEmpty else { return nil }

        let state = Mutex(JobPoolState())

        // A nested pool already runs on a large stack: running its jobs in place keeps the number of threads bounded.
        if JobPoolThread.isCurrent {
            runJobs(state: state, block)
        } else {
            let group = DispatchGroup()
            let qualityOfService = Thread.current.qualityOfService

            for _ in 0 ..< min(jobs.count, ProcessInfo.processInfo.activeProcessorCount) {
                group.enter()

                let thread = Thread {
                    defer { group.leave() }
                    JobPoolThread.markCurrent()
                    runJobs(state: state, block)
                }
                thread.stackSize = JobPoolThread.stackSize
                thread.qualityOfService = qualityOfService
                thread.start()
            }

            group.wait()
        }

        return state.withLock { $0.firstError }
    }

    private func runJobs(state: borrowing Mutex<JobPoolState>, _ block: (Job) -> (any Error)?) {
        while let index = state.withLock({ $0.takeIndex(below: jobs.count) }) {
            withAutoreleasePool {
                if let error = block(jobs[index]) {
                    state.withLock { $0.record(error) }
                }
            }
        }
    }
}

private enum JobPoolThread {
    /// SwiftParser and the syntax visitors recurse once per nesting level, so deeply nested source code overflows the
    /// 512 KB stack of a Dispatch worker thread. The size is only reserved: untouched pages use no memory.
    static let stackSize = 64 * 1024 * 1024

    private static let markerKey = "JobPoolThread"

    static var isCurrent: Bool {
        Thread.current.threadDictionary[markerKey] != nil
    }

    static func markCurrent() {
        Thread.current.threadDictionary[markerKey] = true
    }
}

/// A class: the Swift 6.1 compiler crashes on an escaping closure that captures a `Mutex` of a generic type.
private final class JobPoolResults<Result: Sendable>: Sendable {
    private let results = Mutex<[Result]>([])

    var all: [Result] {
        results.withLock { $0 }
    }

    func append(_ newResults: [Result]) {
        results.withLock { $0.append(contentsOf: newResults) }
    }
}

private struct JobPoolState {
    private var nextIndex = 0
    private(set) var firstError: (any Error)?

    mutating func takeIndex(below count: Int) -> Int? {
        guard firstError == nil, nextIndex < count else { return nil }

        defer { nextIndex += 1 }
        return nextIndex
    }

    mutating func record(_ error: any Error) {
        if firstError == nil {
            firstError = error
        }
    }
}

private func withAutoreleasePool(_ body: () -> Void) {
    #if canImport(ObjectiveC)
        autoreleasepool(invoking: body)
    #else
        body()
    #endif
}
