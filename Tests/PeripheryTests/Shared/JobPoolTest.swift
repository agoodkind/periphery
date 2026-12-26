import Foundation
@testable import Shared
import Synchronization
import XCTest

final class JobPoolTest: XCTestCase {
    private struct JobError: Error, Equatable {
        let job: Int
    }

    private let jobs = Array(0 ..< 2000)

    func testForEachThrowsOneOfTheConcurrentErrors() {
        let pool = JobPool(jobs: jobs)

        XCTAssertThrowsError(try pool.forEach { job in throw JobError(job: job) }) { error in
            XCTAssertTrue(isJobError(error))
        }
    }

    func testThrowingFlatMapThrowsOneOfTheConcurrentErrors() {
        let pool = JobPool(jobs: jobs)

        XCTAssertThrowsError(try pool.flatMap { (job: Int) throws -> [Int] in throw JobError(job: job) }) { error in
            XCTAssertTrue(isJobError(error))
        }
    }

    func testForEachPropagatesTheErrorOfASingleFailingJob() {
        let pool = JobPool(jobs: jobs)
        let failingJob = 1234

        XCTAssertThrowsError(try pool.forEach { job in
            if job == failingJob {
                throw JobError(job: job)
            }
        }) { error in
            XCTAssertEqual(error as? JobError, JobError(job: failingJob))
        }
    }

    func testThrowingFlatMapPropagatesTheErrorOfASingleFailingJob() {
        let pool = JobPool(jobs: jobs)
        let failingJob = 1234

        XCTAssertThrowsError(try pool.flatMap { (job: Int) throws -> [Int] in
            if job == failingJob {
                throw JobError(job: job)
            }
            return [job]
        }) { error in
            XCTAssertEqual(error as? JobError, JobError(job: failingJob))
        }
    }

    func testThrowingFlatMapReturnsEveryResultWithoutErrors() throws {
        let pool = JobPool(jobs: jobs)

        let results = try pool.flatMap { (job: Int) throws -> [Int] in [job] }

        XCTAssertEqual(results.sorted(), jobs)
    }

    func testEmptyPoolRunsNothing() throws {
        let pool = JobPool<Int>(jobs: [])

        try pool.forEach { _ in throw JobError(job: 0) }
        let throwingResults = try pool.flatMap { (job: Int) throws -> [Int] in throw JobError(job: job) }
        let results = pool.flatMap { [$0] }

        XCTAssertTrue(throwingResults.isEmpty)
        XCTAssertTrue(results.isEmpty)
    }

    func testEveryJobRunsExactlyOnce() throws {
        let pool = JobPool(jobs: jobs)
        let forEachJobs = Mutex<[Int]>([])

        try pool.forEach { job in forEachJobs.withLock { $0.append(job) } }

        XCTAssertEqual(forEachJobs.withLock { $0 }.sorted(), jobs)
        XCTAssertEqual(pool.flatMap { [$0] }.sorted(), jobs)
    }

    func testNoJobStartsAfterAnError() {
        let pool = JobPool(jobs: jobs)
        let startedJobs = Mutex(0)

        XCTAssertThrowsError(try pool.forEach { job in
            startedJobs.withLock { $0 += 1 }
            throw JobError(job: job)
        })

        // Every worker stops at its own error at the latest.
        XCTAssertLessThanOrEqual(startedJobs.withLock { $0 }, ProcessInfo.processInfo.activeProcessorCount)
    }

    func testNestedPoolsRunEveryJobWithoutMoreThreads() {
        let outerJobs = Array(0 ..< 50)
        // Keeps the threads alive, so that their identities stay distinct.
        let threads = Mutex<[Thread]>([])

        let results = JobPool(jobs: outerJobs).flatMap { outer in
            JobPool(jobs: outerJobs).flatMap { inner in
                threads.withLock { $0.append(Thread.current) }
                return [outer * 50 + inner]
            }
        }

        XCTAssertEqual(results.sorted(), Array(0 ..< 2500))
        XCTAssertLessThanOrEqual(
            Set(threads.withLock { $0 }.map(ObjectIdentifier.init)).count,
            ProcessInfo.processInfo.activeProcessorCount
        )
    }

    func testErrorOfANestedPoolIsRethrownByBothPools() {
        let innerErrors = Mutex<[JobError]>([])

        XCTAssertThrowsError(try JobPool(jobs: [1]).forEach { _ in
            do {
                try JobPool(jobs: [1, 2, 3]).forEach { job in
                    if job == 2 {
                        throw JobError(job: job)
                    }
                }
            } catch let error as JobError {
                innerErrors.withLock { $0.append(error) }
                throw error
            }
        }) { error in
            XCTAssertEqual(error as? JobError, JobError(job: 2))
        }
        XCTAssertEqual(innerErrors.withLock { $0 }, [JobError(job: 2)])
    }

    func testJobsRunAtTheQualityOfServiceOfTheCaller() {
        let finished = expectation(description: "The caller thread finished")
        let jobs = Array(0 ..< 50)

        let caller = Thread {
            let qualities = JobPool(jobs: jobs).flatMap { _ in [Thread.current.qualityOfService] }

            XCTAssertEqual(qualities.count, jobs.count)
            // corelibs Foundation does not guarantee the quality of service of a thread.
            #if canImport(ObjectiveC)
                XCTAssertEqual(Set(qualities), [.utility])
            #endif
            finished.fulfill()
        }
        caller.qualityOfService = .utility
        caller.start()

        wait(for: [finished], timeout: 30)
    }

    func testDeepRecursionInJobs() {
        // At least 4 MB of stack per job, more than the 512 KB of a Dispatch worker thread.
        let depths = Array(repeating: 4096, count: 64)

        let results = JobPool(jobs: depths).flatMap { [Self.recurse(depth: $0)] }

        XCTAssertEqual(results, depths)
    }

    // MARK: - Private

    /// Uses at least 1 KB of stack per level.
    private static func recurse(depth: Int) -> Int {
        guard depth > 0 else { return 0 }

        return withUnsafeTemporaryAllocation(byteCount: 1024, alignment: 8) { buffer in
            buffer.initializeMemory(as: UInt8.self, repeating: 1)
            return recurse(depth: depth - 1) + Int(buffer[0])
        }
    }

    private func isJobError(_ error: Error) -> Bool {
        guard let jobError = error as? JobError else { return false }

        return jobs.contains(jobError.job)
    }
}
