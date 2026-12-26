import Foundation
@testable import Shared
import TestShared
import XCTest

final class CacheManagerTest: XCTestCase {
    func testSizeLimitInBytesSaturatesInsteadOfWrapping() {
        XCTAssertEqual(CacheManager.bytes(gigabytes: 2), 2 << 30)
        XCTAssertEqual(CacheManager.bytes(gigabytes: 1 << 34), Int64.max)
        XCTAssertEqual(CacheManager.bytes(gigabytes: Int.max), Int64.max)
    }

    private var root: URL!
    private var cache: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        root = uniqueTemporaryURL("periphery-cache-test")
        cache = root.appendingPathComponent("cache")
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // Restore permissions so the fake root can always be removed.
        if let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let url as URL in enumerator {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
        }
        try fm.removeItem(at: root)
    }

    private func makeDerivedData(_ name: String, ageDays: Int) throws -> URL {
        let dir = cache.appendingPathComponent(name)
        let nested = dir.appendingPathComponent("Index/DataStore")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: nested.appendingPathComponent("record"))
        let date = Date().addingTimeInterval(-Double(ageDays) * 86400)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: dir.path)
        return dir
    }

    func testClearCache_removesNestedEntriesAndDirectory() throws {
        _ = try makeDerivedData("DerivedData-a", ageDays: 1)
        _ = try makeDerivedData("DerivedData-b", ageDays: 1)
        let outside = root.appendingPathComponent("outside")
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data([1]).write(to: outside.appendingPathComponent("keep"))
        try fm.createSymbolicLink(at: cache.appendingPathComponent("link"), withDestinationURL: outside)

        try CacheManager.clear(cacheDirectory: cache)

        XCTAssertFalse(fm.fileExists(atPath: cache.path))
        XCTAssertTrue(fm.fileExists(atPath: outside.appendingPathComponent("keep").path))
    }

    func testClearCache_missingDirectoryIsNotAnError() throws {
        try fm.removeItem(at: cache)
        XCTAssertNoThrow(try CacheManager.clear(cacheDirectory: cache))
    }

    func testClearCache_listsEntryThatCannotBeRemoved() throws {
        try XCTSkipIf(getuid() == 0, "root can remove a directory without write permission")
        let locked = try makeDerivedData("DerivedData-locked", ageDays: 1)
        let removable = try makeDerivedData("DerivedData-ok", ageDays: 1)
        // A directory without write permission prevents removing its children.
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.appendingPathComponent("Index").path)

        XCTAssertThrowsError(try CacheManager.clear(cacheDirectory: cache)) { error in
            guard let clearError = error as? CacheClearError else { return XCTFail("unexpected error \(error)") }

            XCTAssertEqual(clearError.failures.map { URL(fileURLWithPath: $0.path).lastPathComponent }, ["DerivedData-locked"])
            XCTAssertTrue(clearError.localizedDescription.contains("DerivedData-locked"))
        }
        XCTAssertFalse(fm.fileExists(atPath: removable.path))
        XCTAssertTrue(fm.fileExists(atPath: locked.path))
    }

    func testEvict_removesStaleKeepsRecentAndCurrent() throws {
        let stale = try makeDerivedData("DerivedData-stale", ageDays: 30)
        let recent = try makeDerivedData("DerivedData-recent", ageDays: 2)
        let current = try makeDerivedData("DerivedData-current", ageDays: 60)
        let unrelated = cache.appendingPathComponent("other")
        try fm.createDirectory(at: unrelated, withIntermediateDirectories: true)
        try fm.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: unrelated.path)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: current)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-stale"])
        XCTAssertGreaterThan(evicted[0].size, 0)
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
        XCTAssertTrue(fm.fileExists(atPath: recent.path))
        XCTAssertTrue(fm.fileExists(atPath: current.path))
        XCTAssertTrue(fm.fileExists(atPath: unrelated.path))
    }

    func testEvict_keepsEveryFolderOfTheKeptSet() throws {
        let iOS = try makeDerivedData("DerivedData-ios", ageDays: 60)
        let macOS = try makeDerivedData("DerivedData-macos", ageDays: 60)
        let stale = try makeDerivedData("DerivedData-stale", ageDays: 60)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: [iOS, macOS])

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-stale"])
        XCTAssertTrue(fm.fileExists(atPath: iOS.path))
        XCTAssertTrue(fm.fileExists(atPath: macOS.path))
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
    }

    func testEvict_sizeCapNeverEvictsAKeptFolderAndCountsThemAll() throws {
        let first = try makeBigDerivedData("DerivedData-first", ageDays: 10, kilobytes: 400)
        let second = try makeBigDerivedData("DerivedData-second", ageDays: 9, kilobytes: 400)
        let other = try makeBigDerivedData("DerivedData-other", ageDays: 1, kilobytes: 400)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, maxSizeBytes: 1000 << 10, keeping: [first, second])

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-other"])
        XCTAssertTrue(fm.fileExists(atPath: first.path))
        XCTAssertTrue(fm.fileExists(atPath: second.path))
        XCTAssertFalse(fm.fileExists(atPath: other.path))
    }

    func testEvict_singleFolderSignatureKeepsTheSameFolderAsItsSet() throws {
        let current = try makeDerivedData("DerivedData-current", ageDays: 60)
        let stale = try makeDerivedData("DerivedData-stale", ageDays: 60)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, maxSizeGB: 0, keeping: current)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-stale"])
        XCTAssertTrue(fm.fileExists(atPath: current.path))
        XCTAssertFalse(fm.fileExists(atPath: stale.path))
        XCTAssertEqual(try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil).map(\.name), ["DerivedData-current"])
    }

    func testEviction_renamesTheFolderOutOfReachBeforeRemovingIt() throws {
        let stale = try makeDerivedData("DerivedData-stale", ageDays: 30)
        let fileManager = RemovalObservingFileManager()
        fileManager.onRemove = { [fm] _ in
            // A scan starting while the removal runs gets a fresh folder, never the one being removed.
            fileManager.originalExistedDuringRemoval = fm.fileExists(atPath: stale.path)
            if !fileManager.originalExistedDuringRemoval {
                try? fm.createDirectory(at: stale, withIntermediateDirectories: false)
            }
        }

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil, fileManager: fileManager)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-stale"])
        XCTAssertFalse(fileManager.originalExistedDuringRemoval)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: stale.path), [])
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: cache.path).filter { $0.hasPrefix(".evicting-") }, [])
    }

    func testEvict_removesLeftoversOfInterruptedRemovals() throws {
        let leftover = try makeDerivedData(".evicting-\(UUID().uuidString)", ageDays: 0)

        XCTAssertNoThrow(try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil))

        XCTAssertFalse(fm.fileExists(atPath: leftover.path))
    }

    func testClearCache_symlinkedDirectory_doesNotFail() throws {
        let target = root.appendingPathComponent("target")
        try write("a", in: target.appendingPathComponent("DerivedData-a"))
        let sibling = root.appendingPathComponent("sibling")
        try write("s", in: sibling)
        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertNoThrow(try CacheManager.clear(cacheDirectory: link))

        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: link.path), target.path)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: target.path), [])
        XCTAssertEqual(try marker(in: sibling), "s")
    }

    func testEviction_concurrentEvictingResidue_noWarning() throws {
        let leftover = try makeDerivedData(".evicting-\(UUID().uuidString)", ageDays: 0)
        let fileManager = ConcurrentRemovalFileManager()
        fileManager.leftover = leftover

        XCTAssertNoThrow(try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil, fileManager: fileManager))

        XCTAssertFalse(fm.fileExists(atPath: leftover.path))
    }

    func testClearCache_keepsFolderCreatedDuringTheClear() throws {
        let old = try makeDerivedData("DerivedData-old", ageDays: 1)
        let created = cache.appendingPathComponent("DerivedData-created")
        let fileManager = RemovalObservingFileManager()
        fileManager.onRemove = { [fm] _ in try? fm.createDirectory(at: created, withIntermediateDirectories: false) }

        XCTAssertNoThrow(try CacheManager.clear(cacheDirectory: cache, fileManager: fileManager))

        XCTAssertFalse(fm.fileExists(atPath: old.path))
        XCTAssertTrue(fm.fileExists(atPath: created.path))
    }

    func testEvict_zeroDisablesEviction() throws {
        let stale = try makeDerivedData("DerivedData-stale", ageDays: 365)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 0, keeping: nil)

        XCTAssertTrue(evicted.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: stale.path))
    }

    func testEvict_removesFolderWhoseProjectIsGone() throws {
        let existing = root.appendingPathComponent("App.xcodeproj")
        try fm.createDirectory(at: existing, withIntermediateDirectories: true)
        let orphan = try makeDerivedData("DerivedData-orphan", ageDays: 1)
        let live = try makeDerivedData("DerivedData-live", ageDays: 1)
        try CacheManager.recordProject(root.appendingPathComponent("Gone.xcodeproj").path, in: orphan)
        try CacheManager.recordProject(existing.path, in: live)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-orphan"])
        XCTAssertFalse(fm.fileExists(atPath: orphan.path))
        XCTAssertTrue(fm.fileExists(atPath: live.path))
    }

    func testEvict_folderWithoutSidecarFollowsAgeRule() throws {
        let recent = try makeDerivedData("DerivedData-recent", ageDays: 1)
        let old = try makeDerivedData("DerivedData-old", ageDays: 30)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: nil)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-old"])
        XCTAssertTrue(fm.fileExists(atPath: recent.path))
        XCTAssertFalse(fm.fileExists(atPath: old.path))
    }

    func testEvict_currentFolderIsKeptEvenWhenItsProjectIsGone() throws {
        let current = try makeDerivedData("DerivedData-current", ageDays: 1)
        try CacheManager.recordProject(root.appendingPathComponent("Gone.xcodeproj").path, in: current)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, keeping: current)

        XCTAssertTrue(evicted.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: current.path))
    }

    func testEvict_orphanEvictionDoesNotDependOnAge() throws {
        let orphan = try makeDerivedData("DerivedData-orphan", ageDays: 1)
        try CacheManager.recordProject(root.appendingPathComponent("Gone.xcodeproj").path, in: orphan)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 0, keeping: nil)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-orphan"])
        XCTAssertFalse(fm.fileExists(atPath: orphan.path))
    }

    private func makeBigDerivedData(_ name: String, ageDays: Int, kilobytes: Int) throws -> URL {
        let dir = cache.appendingPathComponent(name)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(repeating: 1, count: kilobytes << 10).write(to: dir.appendingPathComponent("blob"))
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-Double(ageDays) * 86400)], ofItemAtPath: dir.path)
        return dir
    }

    func testEvict_sizeCapEvictsLeastRecentlyUsedFirst() throws {
        // 3 folders of 400 KB under a 1000 KB cap: the oldest goes, the two others fit.
        let oldest = try makeBigDerivedData("DerivedData-oldest", ageDays: 3, kilobytes: 400)
        let middle = try makeBigDerivedData("DerivedData-middle", ageDays: 2, kilobytes: 400)
        let newest = try makeBigDerivedData("DerivedData-newest", ageDays: 1, kilobytes: 400)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, maxSizeBytes: 1000 << 10, keeping: nil)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-oldest"])
        XCTAssertFalse(fm.fileExists(atPath: oldest.path))
        XCTAssertTrue(fm.fileExists(atPath: middle.path))
        XCTAssertTrue(fm.fileExists(atPath: newest.path))
    }

    func testEvict_sizeCapNeverEvictsCurrentFolder() throws {
        let current = try makeBigDerivedData("DerivedData-current", ageDays: 10, kilobytes: 600)
        let other = try makeBigDerivedData("DerivedData-other", ageDays: 1, kilobytes: 600)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, maxSizeBytes: 1000 << 10, keeping: current)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-other"])
        XCTAssertTrue(fm.fileExists(atPath: current.path))
        XCTAssertFalse(fm.fileExists(atPath: other.path))
    }

    func testEvict_sizeCapAppliesEvenWhenAgeEvictionIsDisabled() throws {
        let oldest = try makeBigDerivedData("DerivedData-oldest", ageDays: 300, kilobytes: 600)
        let newest = try makeBigDerivedData("DerivedData-newest", ageDays: 200, kilobytes: 600)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 0, maxSizeBytes: 1000 << 10, keeping: nil)

        XCTAssertEqual(evicted.map(\.name), ["DerivedData-oldest"])
        XCTAssertFalse(fm.fileExists(atPath: oldest.path))
        XCTAssertTrue(fm.fileExists(atPath: newest.path))
    }

    func testEvict_zeroSizeCapDisablesLimit() throws {
        let first = try makeBigDerivedData("DerivedData-first", ageDays: 2, kilobytes: 600)
        let second = try makeBigDerivedData("DerivedData-second", ageDays: 1, kilobytes: 600)

        let evicted = try CacheManager.evictStale(cacheDirectory: cache, maxAgeDays: 14, maxSizeBytes: 0, keeping: nil)

        XCTAssertTrue(evicted.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: first.path))
        XCTAssertTrue(fm.fileExists(atPath: second.path))
    }
}

extension CacheManagerTest {
    private func write(_ name: String, in dir: URL) throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(name.utf8).write(to: dir.appendingPathComponent("marker"))
    }

    private func marker(in dir: URL) throws -> String {
        try String(contentsOf: dir.appendingPathComponent("marker"), encoding: .utf8)
    }

    func testCachePath_movesLegacyDirectoryToPeripheryName() throws {
        let legacy = cache.appendingPathComponent("com.github.tiny-earth-moon.periphery")
        let current = cache.appendingPathComponent("com.github.agoodkind.periphery")
        try write("legacy", in: legacy)

        let path = try Constants.cachePath(cachesDirectory: cache)

        XCTAssertEqual(path.string, current.path)
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertEqual(try marker(in: current), "legacy")
    }

    func testCachePath_deletesLegacyDirectoryWhenPeripheryDirectoryExists() throws {
        let legacy = cache.appendingPathComponent("com.github.tiny-earth-moon.periphery")
        let current = cache.appendingPathComponent("com.github.agoodkind.periphery")
        try write("legacy", in: legacy)
        try write("current", in: current)

        _ = try Constants.cachePath(cachesDirectory: cache)

        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertEqual(try marker(in: current), "current")
    }

    func testCachePath_returnsPeripheryPathWithoutCreatingAnythingWhenNoCacheExists() throws {
        let path = try Constants.cachePath(cachesDirectory: cache)

        XCTAssertEqual(path.string, cache.appendingPathComponent("com.github.agoodkind.periphery").path)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: cache.path), [])
    }

    func testClearCache_removesLeftoverLegacyDirectoryToo() throws {
        let legacy = cache.appendingPathComponent("com.github.tiny-earth-moon.periphery")
        let current = cache.appendingPathComponent("com.github.agoodkind.periphery")
        try write("current", in: current)
        // Created after the first cachePath() call of the process, as a stale copy from an older release would be.
        _ = try Constants.cachePath(cachesDirectory: cache)
        try write("legacy", in: legacy)

        try CacheManager.clearIncludingLegacy(cachesDirectory: cache)

        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertFalse(fm.fileExists(atPath: current.path))
    }
}

/// Calls `onRemove` before each removal.
private final class RemovalObservingFileManager: FileManager, @unchecked Sendable {
    var onRemove: (URL) -> Void = { _ in }
    var originalExistedDuringRemoval = true

    override func removeItem(at url: URL) throws {
        onRemove(url)
        try super.removeItem(at: url)
    }
}

/// Simulates another eviction that removes the leftover first, the removal then failing with an error other than "no such file".
private final class ConcurrentRemovalFileManager: FileManager, @unchecked Sendable {
    var leftover: URL?

    override func removeItem(at url: URL) throws {
        guard url.lastPathComponent == leftover?.lastPathComponent else { return try super.removeItem(at: url) }

        try super.removeItem(at: url)
        throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOENT)])
    }
}
